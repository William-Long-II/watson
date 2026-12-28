#include "key_watch.h"

#include <flutter/standard_method_codec.h>
#include <oleacc.h>
#include <uiautomation.h>

#include <future>
#include <optional>
#include <string>
#include <variant>
#include <vector>

namespace {

// Posted to the watch's window with what to tell Dart: wparam is one of
// the kinds below and, for kTyped, lparam a Typed to delete.
constexpr UINT kKeyMessage = WM_APP + 172;
constexpr WPARAM kTyped = 0;
constexpr WPARAM kBack = 1;
constexpr WPARAM kReset = 2;

struct Typed {
  std::wstring text;
  int64_t number;
};

// Shared by the threads. Until the field with the keyboard is known
// not to be secure, it is taken to be.
std::atomic<bool> g_secure{true};
// Counts the keys and clicks the user made, so a replacement can be
// refused when another came after the key it answers.
std::atomic<int64_t> g_number{0};
std::atomic<HWND> g_window{nullptr};
DWORD g_own_process = 0;

// The hooks' thread alone uses these.
bool g_dropping = false;
bool g_caps = false;
bool g_after_dead = false;

// The focus thread alone uses these.
IUIAutomation* g_automation = nullptr;
bool g_checking = false;
int g_focus_change = 0;
HWND g_focus_window = nullptr;
LONG g_focus_object = 0;
LONG g_focus_child = 0;

void Post(WPARAM kind, Typed* typed = nullptr) {
  HWND window = g_window.load();
  if (!window || !PostMessage(window, kKeyMessage, kind,
                              reinterpret_cast<LPARAM>(typed))) {
    delete typed;
  }
}

bool Held(int vk) { return (GetAsyncKeyState(vk) & 0x8000) != 0; }

bool IsModifier(DWORD vk) {
  switch (vk) {
    case VK_SHIFT: case VK_LSHIFT: case VK_RSHIFT:
    case VK_CONTROL: case VK_LCONTROL: case VK_RCONTROL:
    case VK_MENU: case VK_LMENU: case VK_RMENU:
    case VK_LWIN: case VK_RWIN:
    case VK_CAPITAL: case VK_NUMLOCK: case VK_SCROLL:
      return true;
    default:
      return false;
  }
}

// A key that is not passed on: what was typed before is forgotten,
// once, however many such keys follow.
void Drop() {
  if (!g_dropping) {
    g_dropping = true;
    Post(kReset);
  }
}

void Pass(WPARAM kind, Typed* typed = nullptr) {
  g_dropping = false;
  Post(kind, typed);
}

void OnKeyDown(const KBDLLHOOKSTRUCT& key) {
  const DWORD vk = key.vkCode;
  if (vk == VK_CAPITAL) g_caps = !g_caps;
  if (IsModifier(vk)) return;
  const int64_t number = ++g_number;

  DWORD process = 0;
  const HWND front = GetForegroundWindow();
  const DWORD thread = GetWindowThreadProcessId(front, &process);
  if (!front || process == g_own_process || g_secure.load()) {
    return Drop();
  }
  const bool ctrl = Held(VK_CONTROL);
  const bool alt = Held(VK_MENU);
  // Ctrl with Alt is AltGr, which types; either alone is a shortcut.
  if (ctrl != alt || Held(VK_LWIN) || Held(VK_RWIN)) return Pass(kReset);
  if (vk == VK_BACK) return Pass(kBack);

  BYTE state[256] = {};
  if (Held(VK_SHIFT)) state[VK_SHIFT] = state[VK_LSHIFT] = 0x80;
  if (ctrl && alt) {
    state[VK_CONTROL] = state[VK_LCONTROL] = 0x80;
    state[VK_MENU] = state[VK_RMENU] = 0x80;
  }
  if (g_caps) state[VK_CAPITAL] = 0x01;
  wchar_t text[8] = {};
  // Flag 4 leaves the keyboard's state alone, so a dead key the user
  // pressed still makes its accent in their app.
  const int length = ToUnicodeEx(vk, key.scanCode, state, text, 8, 4,
                                 GetKeyboardLayout(thread));
  const bool after_dead = g_after_dead;
  g_after_dead = length < 0;
  // A dead key's accent goes on the next letter, which is then not
  // the letter the key would type alone.
  if (length <= 0 || after_dead) return Pass(kReset);
  for (int i = 0; i < length; i++) {
    if (text[i] < 0x20 || text[i] == 0x7f) return Pass(kReset);
  }
  Pass(kTyped, new Typed{std::wstring(text, length), number});
}

LRESULT CALLBACK OnKey(int code, WPARAM wparam, LPARAM lparam) {
  if (code == HC_ACTION &&
      (wparam == WM_KEYDOWN || wparam == WM_SYSKEYDOWN)) {
    const auto& key = *reinterpret_cast<KBDLLHOOKSTRUCT*>(lparam);
    // Keys another program sent, Watson's own included, are not the
    // user's typing.
    if (!(key.flags & LLKHF_INJECTED)) OnKeyDown(key);
  }
  return CallNextHookEx(nullptr, code, wparam, lparam);
}

LRESULT CALLBACK OnMouse(int code, WPARAM wparam, LPARAM lparam) {
  if (code == HC_ACTION) {
    const auto& mouse = *reinterpret_cast<MSLLHOOKSTRUCT*>(lparam);
    const bool press = wparam == WM_LBUTTONDOWN || wparam == WM_RBUTTONDOWN ||
                       wparam == WM_MBUTTONDOWN || wparam == WM_XBUTTONDOWN;
    // A click may move the caret.
    if (press && !(mouse.flags & LLMHF_INJECTED)) {
      ++g_number;
      Pass(kReset);
    }
  }
  return CallNextHookEx(nullptr, code, wparam, lparam);
}

// Whether the field with the keyboard is a password box or another
// secure field, as its app tells assistive technology.
bool IsSecure(HWND window, LONG object, LONG child) {
  HWND focus = window;
  if (!focus) {
    GUITHREADINFO info = {sizeof(info)};
    if (GetGUIThreadInfo(0, &info)) focus = info.hwndFocus;
  }
  if (focus) {
    // The class an edit box is made from, also when an app made its
    // own kind of it, as Windows Forms does.
    wchar_t name[16] = {};
    RealGetWindowClass(focus, name, 16);
    if (_wcsicmp(name, L"Edit") == 0 &&
        (GetWindowLongPtr(focus, GWL_STYLE) & ES_PASSWORD)) {
      return true;
    }
  }
  if (window) {
    IAccessible* accessible = nullptr;
    VARIANT element;
    VariantInit(&element);
    if (SUCCEEDED(AccessibleObjectFromEvent(window, object, child,
                                            &accessible, &element)) &&
        accessible) {
      VARIANT state;
      VariantInit(&state);
      const bool known = SUCCEEDED(accessible->get_accState(element, &state));
      const bool secure = known && state.vt == VT_I4 &&
                          (state.lVal & STATE_SYSTEM_PROTECTED);
      VariantClear(&state);
      VariantClear(&element);
      accessible->Release();
      if (secure) return true;
    }
  }
  if (g_automation) {
    IUIAutomationElement* element = nullptr;
    if (SUCCEEDED(g_automation->GetFocusedElement(&element)) && element) {
      BOOL password = FALSE;
      element->get_CurrentIsPassword(&password);
      element->Release();
      if (password) return true;
    }
  }
  return false;
}

// Looks at the field that has just got the keyboard. Asking its app
// lets other focus changes in, so the newest is always looked at last.
void CALLBACK OnFocus(HWINEVENTHOOK, DWORD, HWND window, LONG object,
                      LONG child, DWORD, DWORD) {
  g_secure = true;
  ++g_number;
  Post(kReset);
  g_focus_window = window;
  g_focus_object = object;
  g_focus_child = child;
  ++g_focus_change;
  if (g_checking) return;
  g_checking = true;
  bool secure = true;
  int change = 0;
  do {
    change = g_focus_change;
    secure = IsSecure(g_focus_window, g_focus_object, g_focus_child);
  } while (change != g_focus_change);
  g_secure = secure;
  g_checking = false;
}

std::string Utf8(const std::wstring& text) {
  const int size = WideCharToMultiByte(CP_UTF8, 0, text.data(),
                                       static_cast<int>(text.size()), nullptr,
                                       0, nullptr, nullptr);
  std::string out(size, '\0');
  WideCharToMultiByte(CP_UTF8, 0, text.data(), static_cast<int>(text.size()),
                      out.data(), size, nullptr, nullptr);
  return out;
}

std::wstring Wide(const std::string& text) {
  const int size = MultiByteToWideChar(CP_UTF8, 0, text.data(),
                                       static_cast<int>(text.size()), nullptr,
                                       0);
  std::wstring out(size, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()),
                      out.data(), size);
  return out;
}

std::optional<int64_t> Integer(const flutter::EncodableValue* value) {
  if (!value) return std::nullopt;
  if (const auto* narrow = std::get_if<int32_t>(value)) return *narrow;
  if (const auto* wide = std::get_if<int64_t>(value)) return *wide;
  return std::nullopt;
}

void AddKey(std::vector<INPUT>& keys, WORD vk, WORD unit = 0) {
  for (const DWORD up : {DWORD{0}, DWORD{KEYEVENTF_KEYUP}}) {
    INPUT key = {};
    key.type = INPUT_KEYBOARD;
    key.ki.wVk = vk;
    key.ki.wScan = unit;
    key.ki.dwFlags = up | (vk == 0 ? KEYEVENTF_UNICODE : 0);
    keys.push_back(key);
  }
}

}  // namespace

KeyWatch::KeyWatch(flutter::BinaryMessenger* messenger) {
  g_own_process = GetCurrentProcessId();
  WNDCLASS kind = {};
  kind.lpfnWndProc = WindowProc;
  kind.hInstance = GetModuleHandle(nullptr);
  kind.lpszClassName = L"WatsonKeyWatch";
  RegisterClass(&kind);
  window_ = CreateWindow(kind.lpszClassName, L"", 0, 0, 0, 0, 0, HWND_MESSAGE,
                         nullptr, kind.hInstance, nullptr);
  SetWindowLongPtr(window_, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(this));

  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "watson/keys", &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "watch") {
          const auto* on = std::get_if<bool>(call.arguments());
          if (!on) return result->Error("bad-args", "watch takes a bool");
          if (*on) {
            result->Success(flutter::EncodableValue(Start()));
          } else {
            Stop();
            result->Success(flutter::EncodableValue(true));
          }
        } else if (call.method_name() == "replace") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          const auto at = [args](const char* key) {
            const auto found = args->find(flutter::EncodableValue(key));
            return found == args->end() ? nullptr : &found->second;
          };
          const auto after = args ? Integer(at("after")) : std::nullopt;
          const auto erase = args ? Integer(at("erase")) : std::nullopt;
          const auto* text =
              args ? std::get_if<std::string>(at("text")) : nullptr;
          if (!after || !erase || !text || *erase < 0) {
            return result->Error("bad-args",
                                 "replace takes after, erase and text");
          }
          result->Success(flutter::EncodableValue(
              Replace(*after, static_cast<int>(*erase), Wide(*text))));
        } else {
          result->NotImplemented();
        }
      });
}

KeyWatch::~KeyWatch() {
  Stop();
  channel_ = nullptr;
  if (window_) DestroyWindow(window_);
}

bool KeyWatch::Start() {
  if (hooks_.joinable()) return true;
  g_window = window_;
  g_secure = true;
  g_dropping = false;
  g_after_dead = false;
  g_caps = (GetKeyState(VK_CAPITAL) & 1) != 0;

  std::promise<bool> hooked;
  auto started = hooked.get_future();
  hooks_ = std::thread([this, &hooked] {
    MSG message;
    // Makes the thread's message queue, so it can be told to stop.
    PeekMessage(&message, nullptr, 0, 0, PM_NOREMOVE);
    HINSTANCE self = GetModuleHandle(nullptr);
    HHOOK keys = SetWindowsHookEx(WH_KEYBOARD_LL, OnKey, self, 0);
    HHOOK mouse = SetWindowsHookEx(WH_MOUSE_LL, OnMouse, self, 0);
    hooks_id_ = GetCurrentThreadId();
    hooked.set_value(keys && mouse);
    if (keys && mouse) {
      while (GetMessage(&message, nullptr, 0, 0) > 0) DispatchMessage(&message);
    }
    if (keys) UnhookWindowsHookEx(keys);
    if (mouse) UnhookWindowsHookEx(mouse);
  });
  if (!started.get()) {
    hooks_.join();
    hooks_id_ = 0;
    return false;
  }
  focus_ = std::thread([this] { RunFocus(); });
  return true;
}

void KeyWatch::RunFocus() {
  MSG message;
  PeekMessage(&message, nullptr, 0, 0, PM_NOREMOVE);
  focus_id_ = GetCurrentThreadId();
  const bool com = SUCCEEDED(CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED));
  CoCreateInstance(CLSID_CUIAutomation, nullptr, CLSCTX_INPROC_SERVER,
                   IID_PPV_ARGS(&g_automation));
  const DWORD flags = WINEVENT_OUTOFCONTEXT | WINEVENT_SKIPOWNPROCESS;
  HWINEVENTHOOK focus = SetWinEventHook(EVENT_OBJECT_FOCUS, EVENT_OBJECT_FOCUS,
                                        nullptr, OnFocus, 0, 0, flags);
  HWINEVENTHOOK front = SetWinEventHook(
      EVENT_SYSTEM_FOREGROUND, EVENT_SYSTEM_FOREGROUND, nullptr, OnFocus, 0,
      0, flags);
  // The field that already has the keyboard.
  g_secure = IsSecure(nullptr, 0, 0);
  while (GetMessage(&message, nullptr, 0, 0) > 0) DispatchMessage(&message);
  if (focus) UnhookWinEvent(focus);
  if (front) UnhookWinEvent(front);
  if (g_automation) {
    g_automation->Release();
    g_automation = nullptr;
  }
  if (com) CoUninitialize();
}

void KeyWatch::Stop() {
  const auto end = [](std::thread& thread, std::atomic<DWORD>& id) {
    if (!thread.joinable()) return;
    // The thread may not have its id yet; it soon will.
    while (id.load() == 0) Sleep(1);
    PostThreadMessage(id.load(), WM_QUIT, 0, 0);
    thread.join();
    id.store(0);
  };
  end(hooks_, hooks_id_);
  end(focus_, focus_id_);
  g_window = nullptr;
  g_secure = true;
}

bool KeyWatch::Replace(int64_t after, int erase, const std::wstring& text) {
  if (!hooks_.joinable() || g_number.load() != after || g_secure.load()) {
    return false;
  }
  // Backspace with Ctrl takes a word, and with Alt or Win does
  // something else again.
  if (Held(VK_CONTROL) || Held(VK_MENU) || Held(VK_LWIN) || Held(VK_RWIN)) {
    return false;
  }
  std::vector<INPUT> keys;
  for (int i = 0; i < erase; i++) AddKey(keys, VK_BACK);
  for (size_t i = 0; i < text.size(); i++) {
    const wchar_t unit = text[i];
    if (unit == L'\r' && i + 1 < text.size() && text[i + 1] == L'\n') continue;
    if (unit == L'\r' || unit == L'\n') {
      AddKey(keys, VK_RETURN);
    } else {
      AddKey(keys, 0, unit);
    }
  }
  if (keys.empty()) return true;
  return SendInput(static_cast<UINT>(keys.size()), keys.data(),
                   sizeof(INPUT)) == keys.size();
}

LRESULT CALLBACK KeyWatch::WindowProc(HWND hwnd, UINT message, WPARAM wparam,
                                      LPARAM lparam) {
  if (message != kKeyMessage) {
    return DefWindowProc(hwnd, message, wparam, lparam);
  }
  auto* self =
      reinterpret_cast<KeyWatch*>(GetWindowLongPtr(hwnd, GWLP_USERDATA));
  std::unique_ptr<Typed> typed(reinterpret_cast<Typed*>(lparam));
  if (!self || !self->channel_ || !self->hooks_.joinable()) return 0;
  if (wparam == kTyped && typed) {
    self->channel_->InvokeMethod(
        "typed", std::make_unique<flutter::EncodableValue>(flutter::EncodableMap{
                     {flutter::EncodableValue("text"),
                      flutter::EncodableValue(Utf8(typed->text))},
                     {flutter::EncodableValue("number"),
                      flutter::EncodableValue(typed->number)},
                 }));
  } else if (wparam == kBack) {
    self->channel_->InvokeMethod("back", nullptr);
  } else if (wparam == kReset) {
    self->channel_->InvokeMethod("reset", nullptr);
  }
  return 0;
}
