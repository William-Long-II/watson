#include "key_watch.h"

#include <flutter/standard_method_codec.h>
#include <oleacc.h>
#include <uiautomation.h>

#include <deque>
#include <future>
#include <mutex>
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
// Posted to the watch's window when a replacement is done: wparam is
// whether it was typed, lparam the Replacement to answer and delete.
constexpr UINT kReplaced = WM_APP + 173;

// Posted to the focus thread's window: look at the field with the
// keyboard again; start (wparam 1) or stop (0) watching; a replacement
// to make, in lparam; and end the thread.
constexpr UINT kLook = WM_APP + 174;
constexpr UINT kWatch = WM_APP + 175;
constexpr UINT kReplace = WM_APP + 176;
constexpr UINT kEnd = WM_APP + 177;

// After a click or a key that may move the keyboard to another field,
// a field is not taken to be open for this long, as a browser may still
// be telling of the field the user left.
constexpr ULONGLONG kSettle = 250;
// While the field with the keyboard is not known, it is asked about
// this often, for this long after the last key, click or focus change.
constexpr UINT kAgainEvery = 100;
constexpr ULONGLONG kAgainFor = 5000;
// While a field is open it is looked at again after a key, at most this
// often, as a page may make a text box a password box as it is typed in.
constexpr ULONGLONG kRecheckEvery = 100;

// Marks the user's keys sent again after a replacement, which are
// theirs and so watched as if typed.
constexpr ULONG_PTR kHeldBack = 0x57A75172;

struct Typed {
  std::wstring text;
  int64_t number;
};

struct Replacement {
  int64_t after;
  int erase;
  std::wstring text;
  std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result;
};

// Shared by the threads. Keys are passed on only while this is false:
// the field with the keyboard is known to be a plain text box.
std::atomic<bool> g_secure{true};
// Counts the keys and clicks the user made, and the changes of field,
// so a replacement can be refused when another came after the key it
// answers.
std::atomic<int64_t> g_number{0};
// Until this tick, the field with the keyboard is not taken to be open.
std::atomic<ULONGLONG> g_settle_until{0};
// Changes with each start and stop, so a look begun before one does not
// open the field after it.
std::atomic<int> g_generation{0};
std::atomic<HWND> g_window{nullptr};
// The window in front when the field was found open. Windows does not
// always tell when another comes to the front, so a key with another
// in front is not passed on.
std::atomic<HWND> g_open_front{nullptr};
// The focus thread's own window, where it is told things. A window and
// not the thread itself, so nothing told is lost while the thread waits
// on an app and Windows hands it messages meanwhile.
std::atomic<HWND> g_focus_window{nullptr};
std::atomic<bool> g_look_asked{false};
DWORD g_own_process = 0;

// While a replacement is typed, the user's keys are held back and sent
// after it, so none lands in the middle of the snippet.
std::mutex g_holding_lock;
bool g_holding = false;
std::vector<INPUT> g_held;

// The hooks' thread alone uses these.
bool g_dropping = false;
bool g_after_dead = false;
ULONGLONG g_rechecked = 0;

// The focus thread alone uses these.
IUIAutomation* g_automation = nullptr;
HWINEVENTHOOK g_focus_hook = nullptr;
HWINEVENTHOOK g_front_hook = nullptr;
bool g_watching = false;
bool g_checking = false;
int g_asked = 0;
bool g_timer = false;
// What the focus thread was told while it was looking, done after.
std::deque<MSG> g_later;
ULONGLONG g_asking_until = 0;
// The latest focus change Windows told of.
HWND g_event_window = nullptr;
LONG g_event_object = 0;
LONG g_event_child = 0;

// What tells one field from another: the window in front, the window
// with the keyboard, and the element's id as its app gives it.
struct Field {
  HWND front = nullptr;
  HWND focus = nullptr;
  std::vector<int> id;
  bool operator==(const Field& other) const {
    return front == other.front && focus == other.focus && id == other.id;
  }
};
// The field last looked at, when it was open; empty when it was not.
Field g_field;

void Post(WPARAM kind, Typed* typed = nullptr) {
  HWND window = g_window.load();
  if (!window || !PostMessage(window, kKeyMessage, kind,
                              reinterpret_cast<LPARAM>(typed))) {
    delete typed;
  }
}

// Asks the focus thread to look at the field again, once however many
// times this is called before it does.
void AskForLook() {
  const HWND focus = g_focus_window.load();
  if (focus && !g_look_asked.exchange(true)) {
    if (!PostMessage(focus, kLook, 0, 0)) g_look_asked = false;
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

// A click, or a key that may take the keyboard to another field: the
// field is closed until it has been looked at again, after a moment
// for the app to tell of the new one.
void Moved() {
  // In this order, so that a look ending meanwhile sees the one or
  // leaves the other.
  g_settle_until = GetTickCount64() + kSettle;
  g_secure = true;
  AskForLook();
}

void OnKeyDown(const KBDLLHOOKSTRUCT& key) {
  const DWORD vk = key.vkCode;
  if (IsModifier(vk)) return;
  const int64_t number = ++g_number;
  if (vk == VK_TAB || vk == VK_ESCAPE || vk == VK_F6) Moved();

  DWORD process = 0;
  const HWND front = GetForegroundWindow();
  const DWORD thread = GetWindowThreadProcessId(front, &process);
  if (!front || process == g_own_process) return Drop();
  if (g_secure.load() || front != g_open_front.load()) {
    // Not known yet, perhaps: the answer may have come by now.
    AskForLook();
    return Drop();
  }
  const ULONGLONG now = GetTickCount64();
  if (now - g_rechecked >= kRecheckEvery) {
    g_rechecked = now;
    AskForLook();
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
  // Caps Lock is asked of Windows each time, not followed press by press:
  // the hook's thread sees it as Windows has it, however long the key was
  // held and whoever sent it.
  if (GetKeyState(VK_CAPITAL) & 1) state[VK_CAPITAL] = 0x01;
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

// Holds back a key the user pressed while a replacement is typed; false
// when none is being typed.
bool HoldBack(const KBDLLHOOKSTRUCT& key, bool down) {
  std::lock_guard<std::mutex> lock(g_holding_lock);
  if (!g_holding) return false;
  INPUT held = {};
  held.type = INPUT_KEYBOARD;
  held.ki.wVk = static_cast<WORD>(key.vkCode);
  held.ki.wScan = static_cast<WORD>(key.scanCode);
  held.ki.dwFlags = (down ? 0 : KEYEVENTF_KEYUP) |
                    ((key.flags & LLKHF_EXTENDED) ? KEYEVENTF_EXTENDEDKEY : 0);
  held.ki.dwExtraInfo = kHeldBack;
  g_held.push_back(held);
  return true;
}

LRESULT CALLBACK OnKey(int code, WPARAM wparam, LPARAM lparam) {
  if (code == HC_ACTION) {
    const auto& key = *reinterpret_cast<KBDLLHOOKSTRUCT*>(lparam);
    const bool down = wparam == WM_KEYDOWN || wparam == WM_SYSKEYDOWN;
    const bool users = !(key.flags & LLKHF_INJECTED) ||
                       key.dwExtraInfo == kHeldBack;
    if (users && key.dwExtraInfo != kHeldBack && HoldBack(key, down)) {
      return 1;
    }
    // Keys another program sent, Watson's own included, are not the
    // user's typing.
    if (down && users) OnKeyDown(key);
  }
  return CallNextHookEx(nullptr, code, wparam, lparam);
}

LRESULT CALLBACK OnMouse(int code, WPARAM wparam, LPARAM lparam) {
  if (code == HC_ACTION) {
    const auto& mouse = *reinterpret_cast<MSLLHOOKSTRUCT*>(lparam);
    const bool press = wparam == WM_LBUTTONDOWN || wparam == WM_RBUTTONDOWN ||
                       wparam == WM_MBUTTONDOWN || wparam == WM_XBUTTONDOWN;
    // A click may move the caret, or the keyboard to another field.
    if (press && !(mouse.flags & LLMHF_INJECTED)) {
      ++g_number;
      Moved();
      Pass(kReset);
    }
  }
  return CallNextHookEx(nullptr, code, wparam, lparam);
}

enum class Answer { kOpen, kSecure, kUnknown };

DWORD ProcessOf(HWND window) {
  DWORD process = 0;
  GetWindowThreadProcessId(window, &process);
  return process;
}

// What the field with the keyboard is, as its app tells assistive
// technology. Open only when it is known to be a text box that is not
// a password box, in the app in front; anything else, a failed or slow
// answer included, is not open.
Answer Ask(Field& field) {
  const HWND front = GetForegroundWindow();
  if (!front) return Answer::kUnknown;
  const DWORD process = ProcessOf(front);
  // Watson's own windows are never asked: their thread may be waiting
  // on this one.
  if (process == g_own_process) return Answer::kSecure;
  if (IsHungAppWindow(front)) return Answer::kUnknown;
  field.front = front;

  GUITHREADINFO info = {sizeof(info)};
  if (GetGUIThreadInfo(GetWindowThreadProcessId(front, nullptr), &info)) {
    field.focus = info.hwndFocus;
  }
  // No window has the keyboard yet, as just after a window comes to
  // the front: asked again soon.
  if (!field.focus) return Answer::kUnknown;
  {
    // The class an edit box is made from, also when an app made its
    // own kind of it, as Windows Forms does. Its style says for sure.
    wchar_t name[16] = {};
    RealGetWindowClass(field.focus, name, 16);
    if (_wcsicmp(name, L"Edit") == 0) {
      return (GetWindowLongPtr(field.focus, GWL_STYLE) & ES_PASSWORD)
                 ? Answer::kSecure
                 : Answer::kOpen;
    }
  }

  if (g_event_window && ProcessOf(g_event_window) == process) {
    IAccessible* accessible = nullptr;
    VARIANT element;
    VariantInit(&element);
    if (SUCCEEDED(AccessibleObjectFromEvent(g_event_window, g_event_object,
                                            g_event_child, &accessible,
                                            &element)) &&
        accessible) {
      VARIANT state;
      VariantInit(&state);
      const bool known = SUCCEEDED(accessible->get_accState(element, &state));
      const bool secure = known && state.vt == VT_I4 &&
                          (state.lVal & STATE_SYSTEM_PROTECTED);
      VariantClear(&state);
      VariantClear(&element);
      accessible->Release();
      if (secure) return Answer::kSecure;
    }
  }

  if (!g_automation) return Answer::kUnknown;
  IUIAutomationElement* element = nullptr;
  if (FAILED(g_automation->GetFocusedElement(&element)) || !element) {
    return Answer::kUnknown;
  }
  Answer answer = Answer::kUnknown;
  int owner = 0;
  BOOL password = TRUE;
  BOOL focused = FALSE;
  CONTROLTYPEID type = 0;
  SAFEARRAY* id = nullptr;
  // An element of another app is an old answer: the one in front has
  // not told of its field yet.
  if (SUCCEEDED(element->get_CurrentProcessId(&owner)) &&
      static_cast<DWORD>(owner) == process &&
      SUCCEEDED(element->get_CurrentIsPassword(&password))) {
    if (password) {
      answer = Answer::kSecure;
    } else if (SUCCEEDED(element->get_CurrentControlType(&type)) &&
               (type == UIA_EditControlTypeId ||
                type == UIA_DocumentControlTypeId) &&
               SUCCEEDED(element->get_CurrentHasKeyboardFocus(&focused)) &&
               focused && SUCCEEDED(element->GetRuntimeId(&id)) && id) {
      LONG low = 0;
      LONG high = -1;
      SafeArrayGetLBound(id, 1, &low);
      SafeArrayGetUBound(id, 1, &high);
      for (LONG i = low; i <= high; i++) {
        int part = 0;
        SafeArrayGetElement(id, &i, &part);
        field.id.push_back(part);
      }
      answer = Answer::kOpen;
    }
  }
  if (id) SafeArrayDestroy(id);
  element->Release();
  return answer;
}

// Looks at the field with the keyboard and opens or closes it. A field
// other than the last open one forgets what was typed.
void Look() {
  const int generation = g_generation.load();
  Field field;
  const Answer answer = Ask(field);
  if (!g_watching || generation != g_generation.load()) return;
  const ULONGLONG now = GetTickCount64();
  const bool settled = now >= g_settle_until.load();
  if (answer != Answer::kOpen) field = Field{};
  if (!(field == g_field)) {
    g_field = field;
    ++g_number;
    Post(kReset);
  }
  g_open_front = field.front;
  g_secure = answer != Answer::kOpen || !settled;
  // A click or key may have come while the app was being asked.
  if (GetTickCount64() < g_settle_until.load()) g_secure = true;
  // Asked again while the answer may yet change.
  const bool again = (answer == Answer::kOpen && !settled) ||
                     (answer == Answer::kUnknown && now < g_asking_until);
  if (again && !g_timer) {
    g_timer = SetTimer(g_focus_window.load(), 1, kAgainEvery, nullptr) != 0;
  } else if (!again && g_timer) {
    KillTimer(g_focus_window.load(), 1);
    g_timer = false;
  }
}

// Asking an app lets other focus changes in, so the newest is always
// looked at last.
void LookNow() {
  ++g_asked;
  if (g_checking) return;
  g_checking = true;
  int asked = 0;
  do {
    asked = g_asked;
    Look();
  } while (asked != g_asked);
  g_checking = false;
}

void CALLBACK OnFocus(HWINEVENTHOOK, DWORD, HWND window, LONG object,
                      LONG child, DWORD, DWORD) {
  if (!g_watching) return;
  g_secure = true;
  g_event_window = window;
  g_event_object = object;
  g_event_child = child;
  g_asking_until = GetTickCount64() + kAgainFor;
  LookNow();
}

void Watch(bool on) {
  if (on == g_watching) return;
  g_watching = on;
  if (on) {
    CoCreateInstance(CLSID_CUIAutomation, nullptr, CLSCTX_INPROC_SERVER,
                     IID_PPV_ARGS(&g_automation));
    IUIAutomation2* timed = nullptr;
    if (g_automation &&
        SUCCEEDED(g_automation->QueryInterface(IID_PPV_ARGS(&timed)))) {
      // An app that is slow to answer is not open; it is asked again.
      timed->put_ConnectionTimeout(1000);
      timed->put_TransactionTimeout(1000);
      timed->Release();
    }
    const DWORD flags = WINEVENT_OUTOFCONTEXT | WINEVENT_SKIPOWNPROCESS;
    g_focus_hook = SetWinEventHook(EVENT_OBJECT_FOCUS, EVENT_OBJECT_FOCUS,
                                   nullptr, OnFocus, 0, 0, flags);
    g_front_hook = SetWinEventHook(EVENT_SYSTEM_FOREGROUND,
                                   EVENT_SYSTEM_FOREGROUND, nullptr, OnFocus,
                                   0, 0, flags);
    g_event_window = nullptr;
    g_field = Field{};
    g_asking_until = GetTickCount64() + kAgainFor;
    // The field that already has the keyboard.
    LookNow();
  } else {
    if (g_focus_hook) UnhookWinEvent(g_focus_hook);
    if (g_front_hook) UnhookWinEvent(g_front_hook);
    g_focus_hook = g_front_hook = nullptr;
    if (g_timer) KillTimer(g_focus_window.load(), 1);
    g_timer = false;
    if (g_automation) g_automation->Release();
    g_automation = nullptr;
    g_field = Field{};
    g_secure = true;
  }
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

// Runs on the focus thread, so the window's thread never waits on it.
bool Type(const Replacement& replacement) {
  if (!g_watching || g_number.load() != replacement.after) return false;
  // The field is asked about once more, just before.
  LookNow();
  if (g_secure.load() || g_number.load() != replacement.after ||
      GetForegroundWindow() != g_open_front.load()) {
    return false;
  }
  // Backspace with Ctrl takes a word, and with Alt or Win does
  // something else again.
  if (Held(VK_CONTROL) || Held(VK_MENU) || Held(VK_LWIN) || Held(VK_RWIN)) {
    return false;
  }
  std::vector<INPUT> keys;
  for (int i = 0; i < replacement.erase; i++) AddKey(keys, VK_BACK);
  const std::wstring& text = replacement.text;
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
  {
    std::lock_guard<std::mutex> lock(g_holding_lock);
    g_holding = true;
  }
  const bool sent = SendInput(static_cast<UINT>(keys.size()), keys.data(),
                              sizeof(INPUT)) == keys.size();
  // The held keys are sent while still holding, so a key pressed
  // meanwhile goes after them and not among them, until none is left.
  while (true) {
    std::vector<INPUT> held;
    {
      std::lock_guard<std::mutex> lock(g_holding_lock);
      held.swap(g_held);
      if (held.empty()) {
        g_holding = false;
        break;
      }
    }
    SendInput(static_cast<UINT>(held.size()), held.data(), sizeof(INPUT));
  }
  return sent;
}

void Do(const MSG& message) {
  switch (message.message) {
    case kLook:
      g_look_asked = false;
      g_asking_until = GetTickCount64() + kAgainFor;
      LookNow();
      break;
    case WM_TIMER:
      LookNow();
      break;
    case kWatch:
      Watch(message.wParam != 0);
      break;
    case kReplace: {
      auto* replacement = reinterpret_cast<Replacement*>(message.lParam);
      const bool typed = Type(*replacement);
      HWND window = g_window.load();
      if (!window || !PostMessage(window, kReplaced, typed,
                                  reinterpret_cast<LPARAM>(replacement))) {
        delete replacement;
      }
      break;
    }
    case kEnd:
      Watch(false);
      PostQuitMessage(0);
      break;
  }
}

LRESULT CALLBACK FocusProc(HWND hwnd, UINT message, WPARAM wparam,
                           LPARAM lparam) {
  switch (message) {
    case kLook: case kWatch: case kReplace: case kEnd: case WM_TIMER: {
      const MSG told = {hwnd, message, wparam, lparam};
      // Told while an app is being asked: done once the look is over,
      // in the order told.
      if (g_checking) {
        g_later.push_back(told);
      } else {
        Do(told);
      }
      return 0;
    }
    default:
      return DefWindowProc(hwnd, message, wparam, lparam);
  }
}

// The focus thread: looks at each field as it gets the keyboard, which
// asks other apps and so may be slow, and types replacements. It lasts
// as long as Watson, so turning the watch off never waits on it.
void RunFocus(std::promise<void>* ready) {
  const bool com = SUCCEEDED(CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED));
  WNDCLASS kind = {};
  kind.lpfnWndProc = FocusProc;
  kind.hInstance = GetModuleHandle(nullptr);
  kind.lpszClassName = L"WatsonKeyFocus";
  RegisterClass(&kind);
  g_focus_window = CreateWindow(kind.lpszClassName, L"", 0, 0, 0, 0, 0,
                                HWND_MESSAGE, nullptr, kind.hInstance, nullptr);
  ready->set_value();
  MSG message;
  while (GetMessage(&message, nullptr, 0, 0) > 0) {
    DispatchMessage(&message);
    while (!g_checking && !g_later.empty()) {
      const MSG later = g_later.front();
      g_later.pop_front();
      Do(later);
    }
  }
  if (const HWND focus = g_focus_window.exchange(nullptr)) {
    DestroyWindow(focus);
  }
  if (com) CoUninitialize();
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
             std::unique_ptr<Result> result) {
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
          Replace(*after, static_cast<int>(*erase), Wide(*text),
                  std::move(result));
        } else {
          result->NotImplemented();
        }
      });
}

KeyWatch::~KeyWatch() {
  Stop();
  g_window = nullptr;
  // The focus thread may be waiting on an app that does not answer, so
  // it is told to end and not waited for.
  if (const HWND focus = g_focus_window.load()) {
    PostMessage(focus, kEnd, 0, 0);
  }
  channel_ = nullptr;
  if (window_) DestroyWindow(window_);
}

bool KeyWatch::Start() {
  if (hooks_.joinable()) return true;
  if (!g_focus_window.load()) {
    std::promise<void> ready;
    auto started = ready.get_future();
    std::thread(RunFocus, &ready).detach();
    started.wait();
  }
  ++g_generation;
  g_window = window_;
  g_secure = true;
  g_dropping = false;
  g_after_dead = false;

  std::promise<bool> hooked;
  auto started = hooked.get_future();
  hooks_ = std::thread([&hooked] {
    MSG message;
    // Makes the thread's message queue, so it can be told to stop.
    PeekMessage(&message, nullptr, 0, 0, PM_NOREMOVE);
    HINSTANCE self = GetModuleHandle(nullptr);
    HHOOK keys = SetWindowsHookEx(WH_KEYBOARD_LL, OnKey, self, 0);
    HHOOK mouse = SetWindowsHookEx(WH_MOUSE_LL, OnMouse, self, 0);
    hooked.set_value(keys && mouse);
    if (keys && mouse) {
      while (GetMessage(&message, nullptr, 0, 0) > 0) DispatchMessage(&message);
    }
    if (keys) UnhookWindowsHookEx(keys);
    if (mouse) UnhookWindowsHookEx(mouse);
  });
  hooks_id_ = GetThreadId(hooks_.native_handle());
  if (!started.get()) {
    hooks_.join();
    hooks_id_ = 0;
    return false;
  }
  PostMessage(g_focus_window.load(), kWatch, 1, 0);
  return true;
}

void KeyWatch::Stop() {
  if (hooks_.joinable()) {
    // The hooks' thread does nothing slow, so this is soon over. Its
    // queue was made before the hooks, which were made before it was
    // started.
    PostThreadMessage(hooks_id_.load(), WM_QUIT, 0, 0);
    hooks_.join();
    hooks_id_ = 0;
  }
  ++g_generation;
  g_secure = true;
  if (const HWND focus = g_focus_window.load()) {
    PostMessage(focus, kWatch, 0, 0);
  }
}

void KeyWatch::Replace(int64_t after, int erase, const std::wstring& text,
                       std::unique_ptr<Result> result) {
  const HWND focus = g_focus_window.load();
  if (!hooks_.joinable() || !focus) {
    return result->Success(flutter::EncodableValue(false));
  }
  auto* replacement = new Replacement{after, erase, text, std::move(result)};
  if (!PostMessage(focus, kReplace, 0,
                         reinterpret_cast<LPARAM>(replacement))) {
    replacement->result->Success(flutter::EncodableValue(false));
    delete replacement;
  }
}

LRESULT CALLBACK KeyWatch::WindowProc(HWND hwnd, UINT message, WPARAM wparam,
                                      LPARAM lparam) {
  if (message == kReplaced) {
    std::unique_ptr<Replacement> replacement(
        reinterpret_cast<Replacement*>(lparam));
    replacement->result->Success(flutter::EncodableValue(wparam != 0));
    return 0;
  }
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
