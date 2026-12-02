#include "flutter_window.h"

#include <dwmapi.h>
#include <flutter/standard_method_codec.h>
#include <shellapi.h>
#include <windowsx.h>

#include <optional>
#include <string>
#include <vector>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

namespace {

constexpr int kHotkeyId = 1;
constexpr UINT kTrayId = 1;
constexpr UINT kTrayMessage = WM_APP + 1;
constexpr UINT kMenuShow = 1;
constexpr UINT kMenuQuit = 2;
constexpr UINT kMenuSettings = 3;

// Windows runs every command under this key when the user signs in.
constexpr wchar_t kRunKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t kRunValue[] = L"Watson";

// This executable's path in quotes, as the Run key wants it.
std::wstring RunCommand() {
  std::vector<wchar_t> path(32768);
  GetModuleFileName(nullptr, path.data(), static_cast<DWORD>(path.size()));
  return L"\"" + std::wstring(path.data()) + L"\"";
}

// True only when the entry starts this copy of Watson, so a stale entry
// left by a copy that has moved shows as off and is fixed by ticking it.
bool StartsAtSignIn() {
  std::vector<wchar_t> value(32768);
  DWORD size = static_cast<DWORD>(value.size() * sizeof(wchar_t));
  if (RegGetValue(HKEY_CURRENT_USER, kRunKey, kRunValue, RRF_RT_REG_SZ,
                  nullptr, value.data(), &size) != ERROR_SUCCESS) {
    return false;
  }
  return _wcsicmp(value.data(), RunCommand().c_str()) == 0;
}

void SetStartsAtSignIn(bool on) {
  if (on) {
    const std::wstring command = RunCommand();
    RegSetKeyValue(
        HKEY_CURRENT_USER, kRunKey, kRunValue, REG_SZ, command.c_str(),
        static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t)));
  } else {
    RegDeleteKeyValue(HKEY_CURRENT_USER, kRunKey, kRunValue);
  }
}

int64_t Ticks() {
  LARGE_INTEGER now;
  QueryPerformanceCounter(&now);
  return now.QuadPart;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  HWND hwnd = GetHandle();

  // Windows 11 rounds the corners; older versions ignore the call and
  // keep a square window.
  const DWORD corner = 2;  // DWMWCP_ROUND
  DwmSetWindowAttribute(hwnd, 33 /* DWMWA_WINDOW_CORNER_PREFERENCE */, &corner,
                        sizeof(corner));

  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "watson/window",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "hide") {
          HideBar();
          result->Success();
        } else if (call.method_name() == "setHotkey") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (!args) {
            result->Error("bad-args", "setHotkey takes modifiers and key");
            return;
          }
          const auto modifiers = args->find(flutter::EncodableValue("modifiers"));
          const auto key = args->find(flutter::EncodableValue("key"));
          if (modifiers == args->end() || key == args->end()) {
            result->Error("bad-args", "setHotkey takes modifiers and key");
            return;
          }
          result->Success(flutter::EncodableValue(
              SetHotkey(static_cast<UINT>(modifiers->second.LongValue()),
                        static_cast<UINT>(key->second.LongValue()))));
        } else if (call.method_name() == "setBorderColor") {
          const auto* rgb = call.arguments();
          if (!rgb || rgb->IsNull()) {
            result->Error("bad-args", "setBorderColor takes 0xRRGGBB");
            return;
          }
          SetBorderColor(static_cast<UINT>(rgb->LongValue()));
          result->Success();
        } else if (call.method_name() == "getStartAtSignIn") {
          result->Success(flutter::EncodableValue(StartsAtSignIn()));
        } else if (call.method_name() == "setStartAtSignIn") {
          const auto* on = std::get_if<bool>(call.arguments());
          if (!on) {
            result->Error("bad-args", "setStartAtSignIn takes a bool");
            return;
          }
          SetStartsAtSignIn(*on);
          result->Success();
        } else if (call.method_name() == "startDrag") {
          // Hands the press in progress to Windows as a title-bar drag.
          ReleaseCapture();
          SendMessage(GetHandle(), WM_NCLBUTTONDOWN, HTCAPTION, 0);
          result->Success();
        } else if (call.method_name() == "quit") {
          result->Success();
          DestroyWindow(GetHandle());
        } else {
          result->NotImplemented();
        }
      });

  // Explorer announces this when it restarts and has lost every icon.
  taskbar_created_ = RegisterWindowMessage(L"TaskbarCreated");
  AddTrayIcon();

  // The window stays hidden until the hotkey; this makes Flutter draw its
  // first frame anyway, so the first show has something to present.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (HWND hwnd = GetHandle()) {
    UnregisterHotKey(hwnd, kHotkeyId);
    RemoveTrayIcon();
  }
  channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

bool FlutterWindow::SetHotkey(UINT modifiers, UINT key) {
  HWND hwnd = GetHandle();
  UnregisterHotKey(hwnd, kHotkeyId);
  if (key == 0) {
    return true;
  }
  return RegisterHotKey(hwnd, kHotkeyId, modifiers | MOD_NOREPEAT, key);
}

void FlutterWindow::SetBorderColor(UINT rgb) {
  // COLORREF is 0x00BBGGRR. Windows 10 has no outline to colour.
  const COLORREF color =
      RGB((rgb >> 16) & 0xFF, (rgb >> 8) & 0xFF, rgb & 0xFF);
  DwmSetWindowAttribute(GetHandle(), 34 /* DWMWA_BORDER_COLOR */, &color,
                        sizeof(color));
}

void FlutterWindow::AddTrayIcon() {
  if (!tray_icon_) {
    tray_icon_ = static_cast<HICON>(
        LoadImage(GetModuleHandle(nullptr), MAKEINTRESOURCE(IDI_APP_ICON),
                  IMAGE_ICON, GetSystemMetrics(SM_CXSMICON),
                  GetSystemMetrics(SM_CYSMICON), LR_DEFAULTCOLOR));
  }
  NOTIFYICONDATA data = {sizeof(data)};
  data.hWnd = GetHandle();
  data.uID = kTrayId;
  data.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP | NIF_SHOWTIP;
  data.uCallbackMessage = kTrayMessage;
  data.hIcon = tray_icon_;
  wcscpy_s(data.szTip, L"Watson");
  Shell_NotifyIcon(NIM_ADD, &data);
  data.uVersion = NOTIFYICON_VERSION_4;
  Shell_NotifyIcon(NIM_SETVERSION, &data);
}

void FlutterWindow::RemoveTrayIcon() {
  NOTIFYICONDATA data = {sizeof(data)};
  data.hWnd = GetHandle();
  data.uID = kTrayId;
  Shell_NotifyIcon(NIM_DELETE, &data);
  if (tray_icon_) {
    DestroyIcon(tray_icon_);
    tray_icon_ = nullptr;
  }
}

void FlutterWindow::ShowTrayMenu(int x, int y) {
  HWND hwnd = GetHandle();
  HMENU menu = CreatePopupMenu();
  AppendMenu(menu, MF_STRING, kMenuShow, L"Show Watson");
  AppendMenu(menu, MF_STRING, kMenuSettings, L"Settings");
  AppendMenu(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenu(menu, MF_STRING, kMenuQuit, L"Quit Watson");
  SetMenuDefaultItem(menu, kMenuShow, FALSE);

  // A popup menu only closes on a click elsewhere when its owner is the
  // foreground window.
  SetForegroundWindow(hwnd);
  const UINT choice = TrackPopupMenu(
      menu, TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON | TPM_BOTTOMALIGN,
      x, y, 0, hwnd, nullptr);
  DestroyMenu(menu);
  PostMessage(hwnd, WM_NULL, 0, 0);

  if (choice == kMenuShow) {
    ShowBar();
  } else if (choice == kMenuSettings) {
    if (channel_) {
      channel_->InvokeMethod("settings", nullptr);
    }
    if (IsWindowVisible(hwnd)) {
      SetForegroundWindow(hwnd);
    } else {
      ShowBar();
    }
  } else if (choice == kMenuQuit) {
    DestroyWindow(hwnd);
  }
}

void FlutterWindow::ShowBar() {
  const int64_t pressed = Ticks();
  HWND hwnd = GetHandle();
  previous_ = GetForegroundWindow();

  // Centre on the monitor under the mouse pointer, a little above middle.
  POINT cursor;
  GetCursorPos(&cursor);
  HMONITOR monitor = MonitorFromPoint(cursor, MONITOR_DEFAULTTONEAREST);
  MONITORINFO info = {sizeof(info)};
  GetMonitorInfo(monitor, &info);
  const double scale = FlutterDesktopGetDpiForMonitor(monitor) / 96.0;
  const int width = static_cast<int>(kWidth * scale);
  const int height = static_cast<int>(kHeight * scale);
  const RECT& work = info.rcWork;
  const int x = work.left + (work.right - work.left - width) / 2;
  const int y = work.top + (work.bottom - work.top - height) / 3;

  SetWindowPos(hwnd, HWND_TOPMOST, x, y, width, height, SWP_SHOWWINDOW);
  SetForegroundWindow(hwnd);
  LARGE_INTEGER frequency;
  QueryPerformanceFrequency(&frequency);
  const double native_ms =
      (Ticks() - pressed) * 1000.0 / frequency.QuadPart;

  if (channel_) {
    channel_->InvokeMethod(
        "shown",
        std::make_unique<flutter::EncodableValue>(flutter::EncodableMap{
            {flutter::EncodableValue("nativeMs"),
             flutter::EncodableValue(native_ms)},
            {flutter::EncodableValue("foreground"),
             flutter::EncodableValue(GetForegroundWindow() == hwnd)},
        }));
  }
}

void FlutterWindow::HideBar() {
  hiding_ = true;
  // Left alone, Windows picks the next window in z-order, which is often
  // not the one the user came from. Skip this when the bar already lost
  // focus: the user chose that window.
  const bool had_focus = GetForegroundWindow() == GetHandle();
  ShowWindow(GetHandle(), SW_HIDE);
  if (had_focus && previous_ && IsWindow(previous_)) {
    SetForegroundWindow(previous_);
  }
  previous_ = nullptr;
  hiding_ = false;
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  if (message == taskbar_created_ && taskbar_created_ != 0) {
    AddTrayIcon();
    return 0;
  }

  switch (message) {
    case kTrayMessage:
      // Version 4 packs the event in lparam and the pointer in wparam.
      switch (LOWORD(lparam)) {
        case NIN_SELECT:
        case NIN_KEYSELECT:
          if (!IsWindowVisible(hwnd)) {
            ShowBar();
          }
          break;
        case WM_CONTEXTMENU:
          ShowTrayMenu(GET_X_LPARAM(wparam), GET_Y_LPARAM(wparam));
          break;
      }
      return 0;
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case WM_HOTKEY:
      if (wparam == kHotkeyId) {
        if (!IsWindowVisible(hwnd)) {
          ShowBar();
        } else if (channel_) {
          // Dart clears the bar before hiding it, as it does for Esc.
          channel_->InvokeMethod("hotkey", nullptr);
        } else {
          HideBar();
        }
        return 0;
      }
      break;
    case WM_SYSCOMMAND:
      // The hotkey's Alt is usually released over the bar. Left to
      // Windows, that enters menu mode and the bar stops taking keys.
      if ((wparam & 0xFFF0) == SC_KEYMENU) {
        return 0;
      }
      break;
    case WM_ACTIVATE:
      // Dart resets the bar and then asks to hide, so the next show does
      // not open on the previous query.
      if (LOWORD(wparam) == WA_INACTIVE && !hiding_ && IsWindowVisible(hwnd) &&
          channel_) {
        channel_->InvokeMethod("blur", nullptr);
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
