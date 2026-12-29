#include "flutter_window.h"

#include <dwmapi.h>
#include <flutter/standard_method_codec.h>
#include <setupapi.h>
#include <shellapi.h>
#include <shlwapi.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <softpub.h>
#include <uiautomation.h>
#include <wincrypt.h>
#include <windowsx.h>
#include <wintrust.h>
#include <wtsapi32.h>

#include <algorithm>
#include <cstring>
#include <functional>
#include <map>
#include <optional>
#include <string>
#include <thread>
#include <vector>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"
#include "system_settings.h"

namespace {

constexpr int kHotkeyId = 1;
constexpr UINT kTrayId = 1;
constexpr UINT kTrayMessage = WM_APP + 1;
constexpr UINT kReplyMessage = WM_APP + 2;
// Posted to close Watson once the call that asked for it is over.
constexpr UINT kQuitMessage = WM_APP + 3;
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

// A larger picture than this is not worth holding three copies of.
constexpr SIZE_T kLargestImage = 64 * 1024 * 1024;

std::string Utf8(const wchar_t* text, int length) {
  const int size = WideCharToMultiByte(CP_UTF8, 0, text, length, nullptr, 0,
                                       nullptr, nullptr);
  std::string utf8(size, '\0');
  WideCharToMultiByte(CP_UTF8, 0, text, length, utf8.data(), size, nullptr,
                      nullptr);
  return utf8;
}

std::wstring Wide(const std::string& utf8) {
  const int length = static_cast<int>(utf8.size());
  const int size =
      MultiByteToWideChar(CP_UTF8, 0, utf8.data(), length, nullptr, 0);
  std::wstring wide(size, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.data(), length, wide.data(), size);
  return wide;
}

// The raw EDID of the monitor at [device_path], as Windows keeps it in
// the monitor's registry key; empty when it cannot be read.
std::vector<uint8_t> MonitorEdid(const wchar_t* device_path) {
  std::vector<uint8_t> edid;
  HDEVINFO set = SetupDiCreateDeviceInfoList(nullptr, nullptr);
  if (set == INVALID_HANDLE_VALUE) return edid;
  SP_DEVICE_INTERFACE_DATA face = {sizeof(face)};
  SP_DEVINFO_DATA device = {sizeof(device)};
  if (SetupDiOpenDeviceInterfaceW(set, device_path, 0, &face) &&
      (SetupDiGetDeviceInterfaceDetailW(set, &face, nullptr, 0, nullptr,
                                        &device) ||
       GetLastError() == ERROR_INSUFFICIENT_BUFFER)) {
    HKEY key = SetupDiOpenDevRegKey(set, &device, DICS_FLAG_GLOBAL, 0,
                                    DIREG_DEV, KEY_READ);
    if (key != INVALID_HANDLE_VALUE) {
      DWORD size = 0;
      if (RegQueryValueExW(key, L"EDID", nullptr, nullptr, nullptr, &size) ==
              ERROR_SUCCESS &&
          size >= 128) {
        edid.resize(size);
        if (RegQueryValueExW(key, L"EDID", nullptr, nullptr, edid.data(),
                             &size) == ERROR_SUCCESS) {
          edid.resize(size);
        } else {
          edid.clear();
        }
      }
      RegCloseKey(key);
    }
  }
  SetupDiDestroyDeviceInfoList(set);
  return edid;
}

// The screens in use, each with its name, whether it is the laptop's
// own, and its EDID; or, where that cannot be read, the maker and
// product codes Windows passes on. Dart puts the id together. Empty
// when they cannot be read, as in a Remote Desktop session or with
// another desktop in front: taken as no screens, every monitor would
// seem to come when they can be read again.
std::optional<flutter::EncodableList> Screens() {
  flutter::EncodableList found;
  std::vector<DISPLAYCONFIG_PATH_INFO> paths;
  std::vector<DISPLAYCONFIG_MODE_INFO> modes;
  LONG status = ERROR_SUCCESS;
  do {
    UINT32 path_count = 0;
    UINT32 mode_count = 0;
    if (GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS, &path_count,
                                    &mode_count) != ERROR_SUCCESS) {
      return std::nullopt;
    }
    paths.resize(path_count);
    modes.resize(mode_count);
    status = QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS, &path_count,
                                paths.data(), &mode_count, modes.data(),
                                nullptr);
    paths.resize(path_count);
  } while (status == ERROR_INSUFFICIENT_BUFFER);
  if (status != ERROR_SUCCESS) return std::nullopt;
  std::vector<std::wstring> seen;
  for (const auto& path : paths) {
    DISPLAYCONFIG_TARGET_DEVICE_NAME target = {};
    target.header.type = DISPLAYCONFIG_DEVICE_INFO_GET_TARGET_NAME;
    target.header.size = sizeof(target);
    target.header.adapterId = path.targetInfo.adapterId;
    target.header.id = path.targetInfo.id;
    // One left out would seem to come at the next look.
    if (DisplayConfigGetDeviceInfo(&target.header) != ERROR_SUCCESS) {
      return std::nullopt;
    }
    // A monitor showing the same as another is still one monitor.
    const std::wstring device = target.monitorDevicePath;
    if (std::find(seen.begin(), seen.end(), device) != seen.end()) continue;
    seen.push_back(device);
    const auto technology = target.outputTechnology;
    const bool built_in =
        technology == DISPLAYCONFIG_OUTPUT_TECHNOLOGY_INTERNAL ||
        technology == DISPLAYCONFIG_OUTPUT_TECHNOLOGY_DISPLAYPORT_EMBEDDED ||
        technology == DISPLAYCONFIG_OUTPUT_TECHNOLOGY_UDI_EMBEDDED;
    flutter::EncodableMap screen;
    screen[flutter::EncodableValue("name")] = flutter::EncodableValue(
        Utf8(target.monitorFriendlyDeviceName,
             static_cast<int>(wcslen(target.monitorFriendlyDeviceName))));
    screen[flutter::EncodableValue("builtIn")] =
        flutter::EncodableValue(built_in);
    std::vector<uint8_t> edid = MonitorEdid(target.monitorDevicePath);
    if (!edid.empty()) {
      screen[flutter::EncodableValue("edid")] = flutter::EncodableValue(edid);
    } else if (target.flags.edidIdsValid) {
      // Windows gives the maker's code with its two bytes swapped.
      const UINT16 maker = target.edidManufactureId;
      screen[flutter::EncodableValue("vendor")] = flutter::EncodableValue(
          static_cast<int>(((maker & 0xFF) << 8) | (maker >> 8)));
      screen[flutter::EncodableValue("product")] =
          flutter::EncodableValue(static_cast<int>(target.edidProductCodeId));
    }
    found.push_back(flutter::EncodableValue(screen));
  }
  return found;
}

// The app that last used the clipboard may still hold it for a moment:
// a fifth of a second is waited for it, and no longer.
bool OpenClipboardSoon(HWND owner) {
  for (int attempt = 0; attempt < 20; attempt++) {
    if (OpenClipboard(owner)) {
      return true;
    }
    Sleep(10);
  }
  return false;
}

// What a clipboard handle holds, or nothing when it is empty or huge.
std::vector<uint8_t> Bytes(HANDLE data) {
  std::vector<uint8_t> bytes;
  if (!data) {
    return bytes;
  }
  const SIZE_T size = GlobalSize(data);
  if (size == 0 || size > kLargestImage) {
    return bytes;
  }
  if (const auto* from = static_cast<const uint8_t*>(GlobalLock(data))) {
    bytes.assign(from, from + size);
    GlobalUnlock(data);
  }
  return bytes;
}

// A copy of some bytes that the clipboard can own.
HGLOBAL Global(const void* bytes, size_t size) {
  HGLOBAL global = GlobalAlloc(GMEM_MOVEABLE, size);
  if (!global) {
    return nullptr;
  }
  if (void* to = GlobalLock(global)) {
    memcpy(to, bytes, size);
    GlobalUnlock(global);
  }
  return global;
}

// Replaces what is on the clipboard with every form given. False when
// another app held the clipboard throughout, and it is as it was.
bool SetClipboard(HWND owner,
                  const std::vector<std::pair<UINT, HGLOBAL>>& forms) {
  const bool open = OpenClipboardSoon(owner);
  if (open) {
    EmptyClipboard();
  }
  for (const auto& [format, global] : forms) {
    // The clipboard owns what it accepts; the rest is still ours.
    if (global && (!open || !SetClipboardData(format, global))) {
      GlobalFree(global);
    }
  }
  if (open) {
    CloseClipboard();
  }
  return open;
}

// Answers a copy: an error when the clipboard could not be had, so
// that nothing goes on to paste what was there before.
void AnswerCopy(flutter::MethodResult<flutter::EncodableValue>& result,
                bool copied) {
  if (copied) {
    result.Success();
  } else {
    result.Error("clipboard-busy", "Another app is holding the clipboard");
  }
}

template <typename T>
const T* Arg(const flutter::EncodableMap& map, const char* key) {
  const auto found = map.find(flutter::EncodableValue(key));
  return found == map.end() ? nullptr : std::get_if<T>(&found->second);
}

// The folder the user chooses in the system's own dialog, if any; or
// the file, when `folders` is false.
std::optional<std::wstring> PickFolder(HWND owner, bool folders = true) {
  IFileOpenDialog* dialog = nullptr;
  if (FAILED(CoCreateInstance(CLSID_FileOpenDialog, nullptr,
                              CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&dialog)))) {
    return std::nullopt;
  }
  std::optional<std::wstring> picked;
  DWORD options = 0;
  dialog->GetOptions(&options);
  dialog->SetOptions(options | (folders ? FOS_PICKFOLDERS : 0) |
                     FOS_FORCEFILESYSTEM);
  IShellItem* item = nullptr;
  if (SUCCEEDED(dialog->Show(owner)) && SUCCEEDED(dialog->GetResult(&item))) {
    PWSTR path = nullptr;
    if (SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH, &path))) {
      picked = path;
      CoTaskMemFree(path);
    }
    item->Release();
  }
  dialog->Release();
  return picked;
}

using MethodResult = flutter::MethodResult<flutter::EncodableValue>;

// An answer worked out on another thread, on its way back to this one.
struct Reply {
  std::unique_ptr<MethodResult> result;
  flutter::EncodableValue value;
};

// Runs `work` away from the window's thread and answers `result` with
// what it returns, back on that thread, where Flutter needs it.
void AnswerOffThread(HWND window, std::unique_ptr<MethodResult> result,
                     std::function<flutter::EncodableValue()> work) {
  auto* reply = new Reply{std::move(result), flutter::EncodableValue()};
  std::thread([window, reply, work = std::move(work)] {
    const bool com = SUCCEEDED(CoInitializeEx(nullptr, COINIT_MULTITHREADED));
    reply->value = work();
    if (com) {
      CoUninitialize();
    }
    // If the window has gone the reply is left alone: it may only be
    // destroyed on the thread that made it.
    PostMessage(window, kReplyMessage, 0, reinterpret_cast<LPARAM>(reply));
  }).detach();
}

// Who signed the file at `path`, as the subject of their certificate,
// when Windows trusts the signature; empty when it is unsigned, has
// been changed since, or is signed by someone Windows does not trust.
// Nothing is fetched to find out, so it does not wait on the network.
std::wstring SignerOf(const std::wstring& path) {
  WINTRUST_FILE_INFO file = {};
  file.cbStruct = sizeof(file);
  file.pcwszFilePath = path.c_str();
  WINTRUST_DATA data = {};
  data.cbStruct = sizeof(data);
  data.dwUIChoice = WTD_UI_NONE;
  data.fdwRevocationChecks = WTD_REVOKE_NONE;
  data.dwUnionChoice = WTD_CHOICE_FILE;
  data.pFile = &file;
  data.dwStateAction = WTD_STATEACTION_VERIFY;
  data.dwProvFlags = WTD_CACHE_ONLY_URL_RETRIEVAL;
  GUID action = WINTRUST_ACTION_GENERIC_VERIFY_V2;
  const HWND nobody = static_cast<HWND>(INVALID_HANDLE_VALUE);
  std::wstring subject;
  if (WinVerifyTrust(nobody, &action, &data) == ERROR_SUCCESS) {
    CRYPT_PROVIDER_DATA* provider =
        WTHelperProvDataFromStateData(data.hWVTStateData);
    CRYPT_PROVIDER_SGNR* signer =
        provider ? WTHelperGetProvSignerFromChain(provider, 0, FALSE, 0)
                 : nullptr;
    CRYPT_PROVIDER_CERT* certificate =
        signer ? WTHelperGetProvCertFromChain(signer, 0) : nullptr;
    if (certificate && certificate->pCert) {
      DWORD as = CERT_X500_NAME_STR;
      const DWORD size = CertGetNameStringW(
          certificate->pCert, CERT_NAME_RDN_TYPE, 0, &as, nullptr, 0);
      std::vector<wchar_t> name(size);
      CertGetNameStringW(certificate->pCert, CERT_NAME_RDN_TYPE, 0, &as,
                         name.data(), size);
      subject = name.data();
    }
  }
  data.dwStateAction = WTD_STATEACTION_CLOSE;
  WinVerifyTrust(nobody, &action, &data);
  return subject;
}

std::wstring ProcessPath(DWORD pid) {
  std::wstring path;
  HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  if (process) {
    wchar_t buffer[1024];
    DWORD size = ARRAYSIZE(buffer);
    if (QueryFullProcessImageNameW(process, 0, buffer, &size)) {
      path.assign(buffer, size);
    }
    CloseHandle(process);
  }
  return path;
}

// What a program calls itself, such as "Google Chrome"; failing that,
// its file name without ".exe".
std::wstring ProgramName(const std::wstring& path) {
  static std::map<std::wstring, std::wstring> known;
  const auto found = known.find(path);
  if (found != known.end()) {
    return found->second;
  }
  struct Translation {
    WORD language;
    WORD codepage;
  };
  std::wstring name;
  DWORD ignored = 0;
  const DWORD size = GetFileVersionInfoSizeW(path.c_str(), &ignored);
  if (size) {
    std::vector<uint8_t> info(size);
    Translation* translation = nullptr;
    UINT length = 0;
    if (GetFileVersionInfoW(path.c_str(), 0, size, info.data()) &&
        VerQueryValueW(info.data(), L"\\VarFileInfo\\Translation",
                       reinterpret_cast<void**>(&translation), &length) &&
        length >= sizeof(Translation)) {
      wchar_t key[64];
      swprintf_s(key, L"\\StringFileInfo\\%04x%04x\\FileDescription",
                 translation->language, translation->codepage);
      wchar_t* text = nullptr;
      UINT chars = 0;
      if (VerQueryValueW(info.data(), key, reinterpret_cast<void**>(&text),
                         &chars) &&
          chars > 1) {
        name.assign(text, chars - 1);
      }
    }
  }
  if (name.empty()) {
    const size_t slash = path.find_last_of(L'\\');
    name = slash == std::wstring::npos ? path : path.substr(slash + 1);
    const size_t dot = name.find_last_of(L'.');
    if (dot != std::wstring::npos && dot > 0) {
      name.resize(dot);
    }
  }
  known[path] = name;
  return name;
}

flutter::EncodableValue Text(const std::wstring& text) {
  return flutter::EncodableValue(
      Utf8(text.c_str(), static_cast<int>(text.size())));
}

int64_t WindowId(HWND hwnd) {
  return static_cast<int64_t>(reinterpret_cast<intptr_t>(hwnd));
}

HWND WindowFromId(int64_t id) {
  return reinterpret_cast<HWND>(static_cast<intptr_t>(id));
}

BOOL CALLBACK AddMonitor(HMONITOR monitor, HDC, LPRECT, LPARAM param) {
  reinterpret_cast<std::vector<HMONITOR>*>(param)->push_back(monitor);
  return TRUE;
}

// Puts `target` at the same place on the next monitor, keeping its size
// where that fits. Placement, not position, so a maximised window comes
// back maximised there.
void MoveToNextMonitor(HWND target) {
  std::vector<HMONITOR> monitors;
  EnumDisplayMonitors(nullptr, nullptr, AddMonitor,
                      reinterpret_cast<LPARAM>(&monitors));
  if (monitors.size() < 2) {
    return;
  }
  const HMONITOR from = MonitorFromWindow(target, MONITOR_DEFAULTTONEAREST);
  size_t at = 0;
  while (at < monitors.size() && monitors[at] != from) {
    at++;
  }
  const HMONITOR to = monitors[(at + 1) % monitors.size()];
  MONITORINFO was{sizeof(was)};
  MONITORINFO now{sizeof(now)};
  MONITORINFO primary{sizeof(primary)};
  WINDOWPLACEMENT place{sizeof(place)};
  if (!GetMonitorInfo(from, &was) || !GetMonitorInfo(to, &now) ||
      !GetMonitorInfo(MonitorFromPoint({0, 0}, MONITOR_DEFAULTTOPRIMARY),
                      &primary) ||
      !GetWindowPlacement(target, &place)) {
    return;
  }
  // The placement counts from the main screen's work area, not the
  // screen's corner: they differ by a taskbar along the top or left.
  const LONG shift_x = primary.rcWork.left - primary.rcMonitor.left;
  const LONG shift_y = primary.rcWork.top - primary.rcMonitor.top;
  RECT& rect = place.rcNormalPosition;
  OffsetRect(&rect, shift_x, shift_y);
  const RECT& area = now.rcWork;
  const LONG width = (std::min)(rect.right - rect.left, area.right - area.left);
  const LONG height = (std::min)(rect.bottom - rect.top, area.bottom - area.top);
  // Same offset into the work area, pulled back in if it would hang off.
  LONG left = rect.left - was.rcWork.left + area.left;
  LONG top = rect.top - was.rcWork.top + area.top;
  left = (std::max)(area.left, (std::min)(left, area.right - width));
  top = (std::max)(area.top, (std::min)(top, area.bottom - height));
  rect = {left - shift_x, top - shift_y, left - shift_x + width,
          top - shift_y + height};
  // Placing a window shows it as showCmd says; one minimised stays so.
  if (place.showCmd == SW_SHOWMINIMIZED) {
    place.showCmd = SW_SHOWMINNOACTIVE;
  }
  SetWindowPlacement(target, &place);
}

// Whether `hwnd` is an app's own window, as a person would move it: not
// Watson's, not a tool or a child, not the desktop or the taskbar.
bool IsAppWindow(HWND hwnd) {
  DWORD pid = 0;
  GetWindowThreadProcessId(hwnd, &pid);
  wchar_t kind[64] = L"";
  GetClassNameW(hwnd, kind, ARRAYSIZE(kind));
  return IsWindowVisible(hwnd) && pid != GetCurrentProcessId() &&
         GetAncestor(hwnd, GA_ROOT) == hwnd &&
         !(GetWindowLongPtr(hwnd, GWL_EXSTYLE) & WS_EX_TOOLWINDOW) &&
         wcscmp(kind, L"Progman") != 0 && wcscmp(kind, L"WorkerW") != 0 &&
         wcscmp(kind, L"Shell_TrayWnd") != 0 &&
         wcscmp(kind, L"Shell_SecondaryTrayWnd") != 0;
}

// Fills the left or right half of `target`'s monitor, or puts it in the
// middle at its size (two thirds of the monitor if it fills it),
// restored first if it was maximised or minimised.
// Windows draws a window's frame inside an invisible border, which is
// added back so the frames meet the screen's edges.
void SnapWindow(HWND target, const std::string& to) {
  MONITORINFO screen{sizeof(screen)};
  if (!GetMonitorInfo(MonitorFromWindow(target, MONITOR_DEFAULTTONEAREST),
                      &screen)) {
    return;
  }
  WINDOWPLACEMENT place{sizeof(place)};
  if ((IsZoomed(target) || IsIconic(target)) &&
      GetWindowPlacement(target, &place)) {
    place.showCmd = SW_SHOWNORMAL;
    SetWindowPlacement(target, &place);
  }
  RECT outer;
  RECT frame;
  if (!GetWindowRect(target, &outer)) return;
  if (FAILED(DwmGetWindowAttribute(target, DWMWA_EXTENDED_FRAME_BOUNDS,
                                   &frame, sizeof(frame)))) {
    frame = outer;
  }
  const LONG left_in = frame.left - outer.left;
  const LONG top_in = frame.top - outer.top;
  const LONG across = left_in + (outer.right - frame.right);
  const LONG down = top_in + (outer.bottom - frame.bottom);
  const RECT& area = screen.rcWork;
  const LONG area_width = area.right - area.left;
  const LONG area_height = area.bottom - area.top;
  RECT want;
  if (to == "centre") {
    const bool fills = frame.right - frame.left >= area_width &&
                       frame.bottom - frame.top >= area_height;
    const LONG width = fills ? area_width * 2 / 3
                             : (std::min)(frame.right - frame.left, area_width);
    const LONG height = fills
                            ? area_height * 2 / 3
                            : (std::min)(frame.bottom - frame.top, area_height);
    want.left = area.left + (area_width - width) / 2;
    want.top = area.top + (area_height - height) / 2;
    want.right = want.left + width;
    want.bottom = want.top + height;
  } else {
    const LONG half = area_width / 2;
    want = to == "rightHalf"
               ? RECT{area.left + half, area.top, area.right, area.bottom}
               : RECT{area.left, area.top, area.left + half, area.bottom};
  }
  SetWindowPos(target, nullptr, want.left - left_in, want.top - top_in,
               want.right - want.left + across, want.bottom - want.top + down,
               SWP_NOZORDER | SWP_NOACTIVATE);
}

// The monitor a scene names: the main one for 0, otherwise the one of
// that number counted from 1 left to right (top to bottom where two
// share a column), and the main one again when there is no such one.
HMONITOR SceneMonitor(int screen) {
  const HMONITOR main = MonitorFromPoint({0, 0}, MONITOR_DEFAULTTOPRIMARY);
  std::vector<HMONITOR> monitors;
  EnumDisplayMonitors(nullptr, nullptr, AddMonitor,
                      reinterpret_cast<LPARAM>(&monitors));
  if (screen < 1 || screen > static_cast<int>(monitors.size())) return main;
  std::vector<std::pair<RECT, HMONITOR>> placed;
  for (const HMONITOR monitor : monitors) {
    MONITORINFO info{sizeof(info)};
    if (!GetMonitorInfo(monitor, &info)) return main;
    placed.push_back({info.rcMonitor, monitor});
  }
  std::sort(placed.begin(), placed.end(), [](const auto& a, const auto& b) {
    return a.first.left != b.first.left ? a.first.left < b.first.left
                                        : a.first.top < b.first.top;
  });
  return placed[screen - 1].second;
}

// Puts `target` in a part of the monitor a scene names: its left or
// right half, its middle, or filling it. A window on another monitor is
// moved there first, so that it takes that monitor's scale before it is
// sized.
void PlaceWindow(HWND target, const std::string& part, int screen) {
  const HMONITOR to = SceneMonitor(screen);
  // Already filling that monitor: restoring and maximising it again
  // would only make it flicker.
  if (part == "full" && IsZoomed(target) &&
      MonitorFromWindow(target, MONITOR_DEFAULTTONEAREST) == to) {
    return;
  }
  WINDOWPLACEMENT place{sizeof(place)};
  if ((IsZoomed(target) || IsIconic(target)) &&
      GetWindowPlacement(target, &place)) {
    place.showCmd = SW_SHOWNORMAL;
    SetWindowPlacement(target, &place);
    // The frame's bounds, which SnapWindow measures, are the maximised
    // ones until the desktop has drawn the window restored.
    DwmFlush();
  }
  MONITORINFO screen_info{sizeof(screen_info)};
  RECT now;
  if (!GetMonitorInfo(to, &screen_info) || !GetWindowRect(target, &now)) {
    return;
  }
  if (MonitorFromWindow(target, MONITOR_DEFAULTTONEAREST) != to) {
    const RECT& area = screen_info.rcWork;
    SetWindowPos(target, nullptr, area.left, area.top,
                 (std::min)(now.right - now.left, area.right - area.left),
                 (std::min)(now.bottom - now.top, area.bottom - area.top),
                 SWP_NOZORDER | SWP_NOACTIVATE);
    DwmFlush();
  }
  if (part == "full") {
    ShowWindowAsync(target, SW_MAXIMIZE);
  } else {
    SnapWindow(target, part == "left"    ? "leftHalf"
                       : part == "right" ? "rightHalf"
                                         : "centre");
  }
}

// The program file a scene's step opens in, as the open windows list
// names programs: a shortcut's target, a program itself, Explorer for a
// folder, and otherwise what Windows opens the file's ending or the
// link's scheme with. Empty when that is not known.
std::wstring WhatOpens(const std::wstring& target) {
  std::wstring path = target;
  const auto ends = [&path](const wchar_t* ending) {
    const size_t length = wcslen(ending);
    return path.size() > length &&
           _wcsicmp(path.c_str() + path.size() - length, ending) == 0;
  };
  if (ends(L".lnk")) {
    IShellLinkW* link = nullptr;
    IPersistFile* file = nullptr;
    wchar_t resolved[MAX_PATH] = L"";
    if (SUCCEEDED(CoCreateInstance(CLSID_ShellLink, nullptr,
                                   CLSCTX_INPROC_SERVER,
                                   IID_PPV_ARGS(&link)))) {
      if (SUCCEEDED(link->QueryInterface(IID_PPV_ARGS(&file)))) {
        if (SUCCEEDED(file->Load(path.c_str(), STGM_READ))) {
          link->GetPath(resolved, MAX_PATH, nullptr, SLGP_RAWPATH);
        }
        file->Release();
      }
      link->Release();
    }
    wchar_t expanded[MAX_PATH] = L"";
    if (!resolved[0] ||
        !ExpandEnvironmentStringsW(resolved, expanded, MAX_PATH)) {
      return L"";
    }
    path = expanded;
  }
  if (ends(L".exe")) return path;
  const DWORD attributes = GetFileAttributesW(path.c_str());
  if (attributes != INVALID_FILE_ATTRIBUTES &&
      (attributes & FILE_ATTRIBUTE_DIRECTORY)) {
    wchar_t windows[MAX_PATH] = L"";
    const UINT length = GetWindowsDirectoryW(windows, MAX_PATH);
    if (length == 0 || length >= MAX_PATH) return L"";
    return std::wstring(windows) + L"\\explorer.exe";
  }
  // A link's scheme, such as "https"; else the file's ending.
  std::wstring kind;
  const size_t colon = path.find(L':');
  const bool drive = colon == 1;
  if (colon != std::wstring::npos && colon > 1) {
    kind = path.substr(0, colon);
  } else if (drive || path.rfind(L"\\\\", 0) == 0) {
    const wchar_t* dot = PathFindExtensionW(path.c_str());
    if (!*dot) return L"";
    kind = dot;
  } else {
    return L"";
  }
  wchar_t program[MAX_PATH] = L"";
  DWORD size = MAX_PATH;
  if (FAILED(AssocQueryStringW(ASSOCF_NOTRUNCATE, ASSOCSTR_EXECUTABLE,
                               kind.c_str(), L"open", program, &size))) {
    return L"";
  }
  return program;
}

// Adds `hwnd` to the list in `param` if it is a window the taskbar
// would show: visible, titled, and not a tool or a hidden Store app.
BOOL CALLBACK AddOpenWindow(HWND hwnd, LPARAM param) {
  auto* found = reinterpret_cast<flutter::EncodableList*>(param);
  if (!IsWindowVisible(hwnd)) {
    return TRUE;
  }
  DWORD pid = 0;
  GetWindowThreadProcessId(hwnd, &pid);
  if (pid == GetCurrentProcessId()) {
    return TRUE;
  }
  const LONG_PTR style = GetWindowLongPtr(hwnd, GWL_EXSTYLE);
  if ((style & WS_EX_TOOLWINDOW) ||
      (GetWindow(hwnd, GW_OWNER) && !(style & WS_EX_APPWINDOW))) {
    return TRUE;
  }
  BOOL cloaked = FALSE;
  DwmGetWindowAttribute(hwnd, 14 /* DWMWA_CLOAKED */, &cloaked,
                        sizeof(cloaked));
  if (cloaked) {
    return TRUE;
  }
  wchar_t title[512];
  const int length = GetWindowTextW(hwnd, title, ARRAYSIZE(title));
  wchar_t kind[64] = L"";
  GetClassNameW(hwnd, kind, ARRAYSIZE(kind));
  if (length == 0 || wcscmp(kind, L"Progman") == 0 ||
      wcscmp(kind, L"WorkerW") == 0) {
    return TRUE;
  }
  std::wstring path = ProcessPath(pid);
  if (wcscmp(kind, L"ApplicationFrameWindow") == 0) {
    // A Store app's frame belongs to Windows; the app is inside it.
    HWND core = FindWindowExW(hwnd, nullptr, L"Windows.UI.Core.CoreWindow",
                              nullptr);
    DWORD inner = 0;
    if (core && GetWindowThreadProcessId(core, &inner) && inner != pid) {
      const std::wstring app = ProcessPath(inner);
      if (!app.empty()) {
        path = app;
      }
    }
  }
  found->push_back(flutter::EncodableValue(flutter::EncodableMap{
      {flutter::EncodableValue("id"), flutter::EncodableValue(WindowId(hwnd))},
      {flutter::EncodableValue("title"),
       flutter::EncodableValue(Utf8(title, length))},
      {flutter::EncodableValue("path"), Text(path)},
      {flutter::EncodableValue("program"),
       path.empty() ? flutter::EncodableValue("") : Text(ProgramName(path))},
  }));
  return TRUE;
}

// Gathers the tabs under `parent`, in order. Pages are not gone into:
// they are large, and reading one makes a browser do work it otherwise
// saves.
void CollectTabs(IUIAutomationTreeWalker* walker, IUIAutomationElement* parent,
                 int depth, int* budget,
                 std::vector<IUIAutomationElement*>* tabs) {
  if (depth > 16) {
    return;
  }
  IUIAutomationElement* child = nullptr;
  walker->GetFirstChildElement(parent, &child);
  while (child && (*budget)-- > 0) {
    CONTROLTYPEID type = 0;
    child->get_CurrentControlType(&type);
    if (type == UIA_TabItemControlTypeId) {
      child->AddRef();
      tabs->push_back(child);
    } else if (type != UIA_DocumentControlTypeId) {
      CollectTabs(walker, child, depth + 1, budget, tabs);
    }
    IUIAutomationElement* next = nullptr;
    walker->GetNextSiblingElement(child, &next);
    child->Release();
    child = next;
  }
  if (child) {
    child->Release();
  }
}

// The tabs of a browser window, as a screen reader finds them. The
// caller releases each.
std::vector<IUIAutomationElement*> TabsOf(IUIAutomation* automation,
                                          HWND window) {
  std::vector<IUIAutomationElement*> tabs;
  IUIAutomationElement* root = nullptr;
  IUIAutomationTreeWalker* walker = nullptr;
  if (SUCCEEDED(automation->ElementFromHandle(window, &root)) && root &&
      SUCCEEDED(automation->get_ControlViewWalker(&walker)) && walker) {
    int budget = 4000;
    CollectTabs(walker, root, 0, &budget, &tabs);
  }
  if (walker) {
    walker->Release();
  }
  if (root) {
    root->Release();
  }
  return tabs;
}

std::string TabTitle(IUIAutomationElement* tab) {
  BSTR name = nullptr;
  std::string title;
  if (SUCCEEDED(tab->get_CurrentName(&name)) && name) {
    title = Utf8(name, static_cast<int>(SysStringLen(name)));
    SysFreeString(name);
  }
  return title;
}

// Whether a tab called `name` is the one listed as `title`. A browser
// may say more after the title, such as how much memory the tab uses,
// and Dart leaves that off.
bool IsTab(const std::string& name, const std::string& title) {
  return name == title || name.rfind(title + " - ", 0) == 0;
}

IUIAutomation* Automation() {
  IUIAutomation* automation = nullptr;
  CoCreateInstance(CLSID_CUIAutomation, nullptr, CLSCTX_INPROC_SERVER,
                   IID_PPV_ARGS(&automation));
  return automation;
}

// For each window id, a map of the id and its tabs' titles in order.
flutter::EncodableValue ListTabs(const std::vector<int64_t>& windows) {
  flutter::EncodableList found;
  IUIAutomation* automation = Automation();
  if (!automation) {
    return flutter::EncodableValue(found);
  }
  for (const int64_t id : windows) {
    flutter::EncodableList titles;
    for (IUIAutomationElement* tab : TabsOf(automation, WindowFromId(id))) {
      titles.push_back(flutter::EncodableValue(TabTitle(tab)));
      tab->Release();
    }
    found.push_back(flutter::EncodableValue(flutter::EncodableMap{
        {flutter::EncodableValue("window"), flutter::EncodableValue(id)},
        {flutter::EncodableValue("titles"), flutter::EncodableValue(titles)},
    }));
  }
  automation->Release();
  return flutter::EncodableValue(found);
}

// Makes a tab the one its window shows. The tab at `index` if it still
// has `title`, else the first that has: tabs move and close.
flutter::EncodableValue SelectTab(int64_t window, int index,
                                  const std::string& title) {
  bool selected = false;
  IUIAutomation* automation = Automation();
  if (!automation) {
    return flutter::EncodableValue(false);
  }
  std::vector<IUIAutomationElement*> tabs =
      TabsOf(automation, WindowFromId(window));
  IUIAutomationElement* wanted = nullptr;
  if (index >= 0 && index < static_cast<int>(tabs.size()) &&
      IsTab(TabTitle(tabs[index]), title)) {
    wanted = tabs[index];
  } else {
    for (IUIAutomationElement* tab : tabs) {
      if (IsTab(TabTitle(tab), title)) {
        wanted = tab;
        break;
      }
    }
  }
  if (wanted) {
    IUIAutomationSelectionItemPattern* selection = nullptr;
    IUIAutomationInvokePattern* invoke = nullptr;
    IUIAutomationLegacyIAccessiblePattern* legacy = nullptr;
    if (SUCCEEDED(wanted->GetCurrentPatternAs(UIA_SelectionItemPatternId,
                                              IID_PPV_ARGS(&selection))) &&
        selection) {
      selected = SUCCEEDED(selection->Select());
      selection->Release();
    }
    if (!selected &&
        SUCCEEDED(wanted->GetCurrentPatternAs(UIA_InvokePatternId,
                                              IID_PPV_ARGS(&invoke))) &&
        invoke) {
      selected = SUCCEEDED(invoke->Invoke());
      invoke->Release();
    }
    if (!selected &&
        SUCCEEDED(wanted->GetCurrentPatternAs(UIA_LegacyIAccessiblePatternId,
                                              IID_PPV_ARGS(&legacy))) &&
        legacy) {
      selected = SUCCEEDED(legacy->DoDefaultAction());
      legacy->Release();
    }
  }
  for (IUIAutomationElement* tab : tabs) {
    tab->Release();
  }
  automation->Release();
  return flutter::EncodableValue(selected);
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

  key_watch_ =
      std::make_unique<KeyWatch>(flutter_controller_->engine()->messenger());
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "watson/window",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const OffThread off_thread =
            [this, &result](std::function<flutter::EncodableValue()> work) {
              AnswerOffThread(GetHandle(), std::move(result), std::move(work));
            };
        if (HandleSystemSetting(call, result, off_thread)) return;
        if (call.method_name() == "hide") {
          HideBar();
          result->Success();
        } else if (call.method_name() == "show") {
          ShowBar();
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
        } else if (call.method_name() == "setClipboardKinds") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          const bool* text = args ? Arg<bool>(*args, "text") : nullptr;
          const bool* images = args ? Arg<bool>(*args, "images") : nullptr;
          const bool* files = args ? Arg<bool>(*args, "files") : nullptr;
          if (!text || !images || !files) {
            result->Error("bad-args", "setClipboardKinds takes three bools");
            return;
          }
          watch_text_ = *text;
          watch_images_ = *images;
          watch_files_ = *files;
          result->Success();
        } else if (call.method_name() == "copyImage") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          const auto* dib =
              args ? Arg<std::vector<uint8_t>>(*args, "dib") : nullptr;
          const auto* png =
              args ? Arg<std::vector<uint8_t>>(*args, "png") : nullptr;
          if (!dib || !png) {
            result->Error("bad-args", "copyImage takes dib and png");
            return;
          }
          AnswerCopy(*result,
                     SetClipboard(GetHandle(),
                                  {{CF_DIB, Global(dib->data(), dib->size())},
                                   {RegisterClipboardFormat(L"PNG"),
                                    Global(png->data(), png->size())}}));
        } else if (call.method_name() == "copyConcealed") {
          const auto* text = std::get_if<std::string>(call.arguments());
          if (!text) {
            result->Error("bad-args", "copyConcealed takes the text");
            return;
          }
          std::wstring wide = Wide(*text);
          wide.push_back(L'\0');
          // The marks password managers use, so that Win+V, cloud
          // clipboard and history tools, Watson's own included (see
          // ReportClipboard), leave the copy out.
          const DWORD no = 0;
          AnswerCopy(
              *result,
              SetClipboard(
                  GetHandle(),
                  {{CF_UNICODETEXT,
                    Global(wide.data(), wide.size() * sizeof(wchar_t))},
                   {RegisterClipboardFormat(
                        L"ExcludeClipboardContentFromMonitorProcessing"),
                    Global(&no, sizeof(no))},
                   {RegisterClipboardFormat(L"CanIncludeInClipboardHistory"),
                    Global(&no, sizeof(no))},
                   {RegisterClipboardFormat(L"CanUploadToCloudClipboard"),
                    Global(&no, sizeof(no))}}));
        } else if (call.method_name() == "copyFiles") {
          const auto* paths =
              std::get_if<flutter::EncodableList>(call.arguments());
          if (!paths) {
            result->Error("bad-args", "copyFiles takes a list of paths");
            return;
          }
          // A DROPFILES header, then each path with its null, then one
          // more null.
          std::wstring names;
          for (const auto& path : *paths) {
            if (const auto* utf8 = std::get_if<std::string>(&path)) {
              names += Wide(*utf8);
              names.push_back(L'\0');
            }
          }
          names.push_back(L'\0');
          std::vector<uint8_t> drop(sizeof(DROPFILES) +
                                    names.size() * sizeof(wchar_t));
          DROPFILES header = {};
          header.pFiles = sizeof(DROPFILES);
          header.fWide = TRUE;
          memcpy(drop.data(), &header, sizeof(header));
          memcpy(drop.data() + sizeof(header), names.data(),
                 names.size() * sizeof(wchar_t));
          // Explorer moves rather than copies without this.
          const DWORD effect = 1;  // DROPEFFECT_COPY
          AnswerCopy(
              *result,
              SetClipboard(GetHandle(),
                           {{CF_HDROP, Global(drop.data(), drop.size())},
                            {RegisterClipboardFormat(L"Preferred DropEffect"),
                             Global(&effect, sizeof(effect))}}));
        } else if (call.method_name() == "paste") {
          PasteIntoForeground();
          result->Success();
        } else if (call.method_name() == "pickFolder" ||
                   call.method_name() == "pickFile") {
          const auto folder =
              PickFolder(GetHandle(), call.method_name() == "pickFolder");
          if (folder) {
            result->Success(flutter::EncodableValue(
                Utf8(folder->c_str(), static_cast<int>(folder->size()))));
          } else {
            result->Success();
          }
        } else if (call.method_name() == "listWindows") {
          flutter::EncodableList found;
          EnumWindows(AddOpenWindow, reinterpret_cast<LPARAM>(&found));
          result->Success(flutter::EncodableValue(found));
        } else if (call.method_name() == "focusWindow") {
          const auto* id = call.arguments();
          if (!id || id->IsNull()) {
            result->Error("bad-args", "focusWindow takes a window id");
            return;
          }
          FocusWindow(WindowFromId(id->LongValue()));
          result->Success();
        } else if (call.method_name() == "changeWindow") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          const auto window = args
                                  ? args->find(flutter::EncodableValue("window"))
                                  : flutter::EncodableMap::const_iterator();
          const std::string* name =
              args ? Arg<std::string>(*args, "change") : nullptr;
          if (!name) {
            result->Error("bad-args", "changeWindow takes a change");
            return;
          }
          // With no window named, the one with the keyboard: the one the
          // bar was opened over, once the bar has gone.
          const HWND target = window == args->end()
                                  ? GetForegroundWindow()
                                  : WindowFromId(window->second.LongValue());
          if (!target || !IsAppWindow(target)) {
            result->Success();
            return;
          }
          if (*name == "close") {
            PostMessage(target, WM_CLOSE, 0, 0);
          } else if (*name == "minimise") {
            ShowWindowAsync(target, SW_MINIMIZE);
          } else if (*name == "nextScreen") {
            MoveToNextMonitor(target);
          } else if (*name == "maximise") {
            ShowWindowAsync(target, SW_MAXIMIZE);
          } else if (*name == "leftHalf" || *name == "rightHalf" ||
                     *name == "centre") {
            SnapWindow(target, *name);
          }
          result->Success();
        } else if (call.method_name() == "placeWindow") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          const auto window =
              args ? args->find(flutter::EncodableValue("window"))
                   : flutter::EncodableMap::const_iterator();
          const std::string* part =
              args ? Arg<std::string>(*args, "part") : nullptr;
          const int32_t* screen = args ? Arg<int32_t>(*args, "screen") : nullptr;
          if (!part || !screen || window == args->end()) {
            result->Error("bad-args", "placeWindow takes window, part, screen");
            return;
          }
          const HWND target = WindowFromId(window->second.LongValue());
          const std::string to = *part;
          const int number = *screen;
          // Moving waits on the other app, which may be busy starting.
          AnswerOffThread(GetHandle(), std::move(result), [target, to, number] {
            if (target && IsAppWindow(target)) {
              PlaceWindow(target, to, number);
            }
            return flutter::EncodableValue();
          });
        } else if (call.method_name() == "whatOpens") {
          const auto* target = std::get_if<std::string>(call.arguments());
          if (!target) {
            result->Error("bad-args", "whatOpens takes a path or address");
            return;
          }
          // A folder on a server that is off can take many seconds.
          const std::wstring path = Wide(*target);
          AnswerOffThread(GetHandle(), std::move(result),
                          [path] { return Text(WhatOpens(path)); });
        } else if (call.method_name() == "listTabs") {
          const auto* ids = std::get_if<flutter::EncodableList>(call.arguments());
          if (!ids) {
            result->Error("bad-args", "listTabs takes window ids");
            return;
          }
          std::vector<int64_t> windows;
          for (const auto& id : *ids) {
            windows.push_back(id.LongValue());
          }
          AnswerOffThread(GetHandle(), std::move(result),
                          [windows] { return ListTabs(windows); });
        } else if (call.method_name() == "selectTab") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (!args) {
            result->Error("bad-args", "selectTab takes window, index and title");
            return;
          }
          const auto window = args->find(flutter::EncodableValue("window"));
          const int32_t* index = Arg<int32_t>(*args, "index");
          const std::string* title = Arg<std::string>(*args, "title");
          if (window == args->end() || !index || !title) {
            result->Error("bad-args", "selectTab takes window, index and title");
            return;
          }
          const int64_t id = window->second.LongValue();
          const int at = *index;
          const std::string name = *title;
          AnswerOffThread(GetHandle(), std::move(result), [id, at, name] {
            return SelectTab(id, at, name);
          });
        } else if (call.method_name() == "signerOf") {
          const auto* path = std::get_if<std::string>(call.arguments());
          if (!path) {
            result->Error("bad-args", "signerOf takes a path");
            return;
          }
          const std::wstring file = Wide(*path);
          AnswerOffThread(GetHandle(), std::move(result), [file] {
            const std::wstring signer = SignerOf(file);
            return signer.empty()
                       ? flutter::EncodableValue()
                       : flutter::EncodableValue(Utf8(
                             signer.data(), static_cast<int>(signer.size())));
          });
        } else if (call.method_name() == "screens") {
          auto screens = Screens();
          if (screens) {
            result->Success(flutter::EncodableValue(std::move(*screens)));
          } else {
            result->Error("unavailable", "The screens could not be read.");
          }
        } else if (call.method_name() == "isLocked") {
          result->Success(flutter::EncodableValue(IsSessionLocked()));
        } else if (call.method_name() == "notify") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          auto text = [args](const char* key) {
            if (!args) return std::string();
            const auto found = args->find(flutter::EncodableValue(key));
            if (found == args->end()) return std::string();
            const auto* value = std::get_if<std::string>(&found->second);
            return value ? *value : std::string();
          };
          Notify(text("title"), text("body"), text("tag"));
          result->Success();
        } else if (call.method_name() == "quit") {
          result->Success();
          // Once this call is over: closing ends the engine that is
          // in the middle of making it.
          PostMessage(GetHandle(), kQuitMessage, 0, 0);
        } else if (call.method_name() == "restart") {
          const bool* show = std::get_if<bool>(call.arguments());
          result->Success();
          Restart(show && *show);
        } else {
          result->NotImplemented();
        }
      });

  // Explorer announces this when it restarts and has lost every icon.
  taskbar_created_ = RegisterWindowMessage(L"TaskbarCreated");
  show_message_ = RegisterWindowMessage(kShowMessage);
  AddClipboardFormatListener(hwnd);
  // Told of the screen being locked and unlocked, for scenes that wait
  // for the user to be back before they start.
  WTSRegisterSessionNotification(hwnd, NOTIFY_FOR_THIS_SESSION);
  // Told when the displays turn off and on: a monitor may drop off as it
  // sleeps, and coming back is not being connected.
  display_state_ = RegisterPowerSettingNotification(
      hwnd, &GUID_CONSOLE_DISPLAY_STATE, DEVICE_NOTIFY_WINDOW_HANDLE);
  AddTrayIcon();

  // The window stays hidden until the hotkey; this makes Flutter draw its
  // first frame anyway, so the first show has something to present.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (HWND hwnd = GetHandle()) {
    UnregisterHotKey(hwnd, kHotkeyId);
    RemoveClipboardFormatListener(hwnd);
    WTSUnRegisterSessionNotification(hwnd);
    if (display_state_) {
      UnregisterPowerSettingNotification(display_state_);
      display_state_ = nullptr;
    }
    RemoveTrayIcon();
  }
  // Closing Flutter waits for its drawing thread, and a graphics driver
  // that has stopped answering never lets that thread finish. Watson
  // would then stay alive, unseen and deaf, so it is given a moment.
  // (This also runs before the window is first made, with no Flutter.)
  if (flutter_controller_) {
    std::thread([] {
      Sleep(3000);
      TerminateProcess(GetCurrentProcess(), 0);
    }).detach();
  }

  key_watch_ = nullptr;
  channel_ = nullptr;
  flutter_controller_ = nullptr;

  Win32Window::OnDestroy();
}

// The file name, without ".exe", of the program that put what is on
// the clipboard there; failing that, of the one with the keyboard.
std::string CopyingProgram() {
  HWND owner = GetClipboardOwner();
  if (!owner) {
    owner = GetForegroundWindow();
  }
  DWORD pid = 0;
  GetWindowThreadProcessId(owner, &pid);
  const std::wstring path = pid ? ProcessPath(pid) : L"";
  std::wstring name = path.substr(path.find_last_of(L"\\/") + 1);
  if (name.size() > 4 &&
      _wcsicmp(name.c_str() + name.size() - 4, L".exe") == 0) {
    name.resize(name.size() - 4);
  }
  return Utf8(name.data(), static_cast<int>(name.size()));
}

void FlutterWindow::ReportClipboard() {
  if (!channel_ || !(watch_text_ || watch_images_ || watch_files_)) {
    return;
  }
  // Password managers add these so that history tools skip the copy.
  static const UINT exclude =
      RegisterClipboardFormat(L"ExcludeClipboardContentFromMonitorProcessing");
  static const UINT history =
      RegisterClipboardFormat(L"CanIncludeInClipboardHistory");
  static const UINT png = RegisterClipboardFormat(L"PNG");
  if (IsClipboardFormatAvailable(exclude) || !OpenClipboardSoon(GetHandle())) {
    return;
  }
  bool allowed = true;
  if (HANDLE flag = GetClipboardData(history)) {
    if (const auto* value = static_cast<const DWORD*>(GlobalLock(flag))) {
      allowed = *value != 0;
      GlobalUnlock(flag);
    }
  }

  // One kind per copy. Files come first, as the text beside them is only
  // their names; text comes before a picture, as an app that offers both
  // (a spreadsheet, say) means the text.
  std::string method;
  flutter::EncodableMap value;
  if (!allowed) {
    // Marked as not for history.
  } else if (IsClipboardFormatAvailable(CF_HDROP)) {
    HDROP drop = watch_files_
                     ? static_cast<HDROP>(GetClipboardData(CF_HDROP))
                     : nullptr;
    if (drop) {
      flutter::EncodableList paths;
      const UINT count = DragQueryFile(drop, 0xFFFFFFFF, nullptr, 0);
      for (UINT i = 0; i < count; i++) {
        std::wstring path(DragQueryFile(drop, i, nullptr, 0) + 1, L'\0');
        const UINT length = DragQueryFile(drop, i, path.data(),
                                          static_cast<UINT>(path.size()));
        paths.emplace_back(Utf8(path.data(), static_cast<int>(length)));
      }
      if (!paths.empty()) {
        method = "clipboardFiles";
        value[flutter::EncodableValue("paths")] = std::move(paths);
      }
    }
  } else if (IsClipboardFormatAvailable(CF_UNICODETEXT)) {
    HANDLE data = watch_text_ ? GetClipboardData(CF_UNICODETEXT) : nullptr;
    if (data) {
      if (const auto* text = static_cast<const wchar_t*>(GlobalLock(data))) {
        std::string utf8 =
            Utf8(text, static_cast<int>(wcsnlen(text, 1 << 20)));
        GlobalUnlock(data);
        if (!utf8.empty()) {
          method = "clipboard";
          value[flutter::EncodableValue("text")] = std::move(utf8);
        }
      }
    }
  } else if (watch_images_) {
    // Browsers and screenshot tools offer the PNG itself. For anything
    // else Windows makes a DIB from whichever bitmap is there.
    const bool has_png = IsClipboardFormatAvailable(png);
    std::vector<uint8_t> bytes =
        Bytes(GetClipboardData(has_png ? png : CF_DIB));
    if (!bytes.empty()) {
      method = "clipboardImage";
      value[flutter::EncodableValue(has_png ? "png" : "dib")] =
          std::move(bytes);
    }
  }
  // Named while the clipboard is still ours, before anyone copies again.
  if (!method.empty()) {
    value[flutter::EncodableValue("app")] = CopyingProgram();
  }
  CloseClipboard();
  if (!method.empty()) {
    channel_->InvokeMethod(
        method, std::make_unique<flutter::EncodableValue>(std::move(value)));
  }
}

void FlutterWindow::FocusWindow(HWND target) {
  if (!IsWindow(target)) {
    return;
  }
  // Hiding the bar must not hand the keyboard back to where the user
  // came from: they asked for this window instead.
  previous_ = nullptr;
  if (IsIconic(target)) {
    ShowWindow(target, SW_RESTORE);
  }
  if (!SetForegroundWindow(target)) {
    // Windows refuses a process that did not get the last key press;
    // a press of Alt is one.
    keybd_event(VK_MENU, 0, 0, 0);
    keybd_event(VK_MENU, 0, KEYEVENTF_KEYUP, 0);
    SetForegroundWindow(target);
  }
}

void FlutterWindow::PasteIntoForeground() {
  INPUT keys[4] = {};
  for (INPUT& key : keys) {
    key.type = INPUT_KEYBOARD;
  }
  keys[0].ki.wVk = VK_CONTROL;
  keys[1].ki.wVk = 'V';
  keys[2].ki.wVk = 'V';
  keys[2].ki.dwFlags = KEYEVENTF_KEYUP;
  keys[3].ki.wVk = VK_CONTROL;
  keys[3].ki.dwFlags = KEYEVENTF_KEYUP;
  SendInput(4, keys, sizeof(INPUT));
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

void FlutterWindow::Notify(const std::string& title, const std::string& body,
                           const std::string& tag) {
  // A balloon from the notification-area icon, which Windows 10 and 11
  // show as a notification of Watson's.
  NOTIFYICONDATA data = {sizeof(data)};
  data.hWnd = GetHandle();
  data.uID = kTrayId;
  data.uFlags = NIF_INFO;
  data.dwInfoFlags = NIIF_INFO | NIIF_RESPECT_QUIET_TIME;
  wcsncpy_s(data.szInfoTitle, Wide(title).c_str(), _TRUNCATE);
  wcsncpy_s(data.szInfo, Wide(body).c_str(), _TRUNCATE);
  if (Shell_NotifyIcon(NIM_MODIFY, &data)) {
    notification_tag_ = tag;
  }
}

bool FlutterWindow::IsSessionLocked() {
  LPWSTR buffer = nullptr;
  DWORD size = 0;
  if (!WTSQuerySessionInformationW(WTS_CURRENT_SERVER_HANDLE,
                                   WTS_CURRENT_SESSION, WTSSessionInfoEx,
                                   &buffer, &size) ||
      buffer == nullptr) {
    return false;
  }
  bool locked = false;
  const auto* info = reinterpret_cast<const WTSINFOEXW*>(buffer);
  if (size >= sizeof(WTSINFOEXW) && info->Level == 1) {
    locked = info->Data.WTSInfoExLevel1.SessionFlags == WTS_SESSIONSTATE_LOCK;
  }
  WTSFreeMemory(buffer);
  return locked;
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
  // Moved to a screen of another scale, Windows resizes the window on
  // the way as it sees fit. Put again, it is there already and stays.
  RECT placed;
  if (GetWindowRect(hwnd, &placed) &&
      (placed.left != x || placed.top != y ||
       placed.right - placed.left != width ||
       placed.bottom - placed.top != height)) {
    SetWindowPos(hwnd, nullptr, x, y, width, height,
                 SWP_NOZORDER | SWP_NOACTIVATE);
  }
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

void FlutterWindow::Restart(bool show) {
  wchar_t path[MAX_PATH];
  if (!GetModuleFileNameW(nullptr, path, MAX_PATH)) {
    return;
  }
  // The new copy waits for this one to be gone, and shows its bar if
  // the user was looking at this one.
  std::wstring command = L"\"" + std::wstring(path) + L"\"" +
                         (show ? L" --show" : L"") + L" --after=" +
                         std::to_wstring(GetCurrentProcessId());
  STARTUPINFOW startup = {sizeof(startup)};
  PROCESS_INFORMATION started = {};
  if (!CreateProcessW(path, command.data(), nullptr, nullptr, FALSE, 0,
                      nullptr, nullptr, &startup, &started)) {
    return;
  }
  // This window has the keyboard; the new one may take it.
  AllowSetForegroundWindow(started.dwProcessId);
  CloseHandle(started.hThread);
  CloseHandle(started.hProcess);
  UnregisterHotKey(GetHandle(), kHotkeyId);
  RemoveTrayIcon();
  TerminateProcess(GetCurrentProcess(), 0);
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
  // Told before Flutter sees it, as Flutter may take it for itself: a
  // screen was connected or disconnected, or its size changed.
  if (message == WM_DISPLAYCHANGE && channel_) {
    channel_->InvokeMethod("screensChanged", nullptr);
  }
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
  if (message == show_message_ && show_message_ != 0) {
    if (!IsWindowVisible(hwnd)) {
      ShowBar();
    } else {
      SetForegroundWindow(hwnd);
    }
    return 0;
  }

  switch (message) {
    case kReplyMessage: {
      std::unique_ptr<Reply> reply(reinterpret_cast<Reply*>(lparam));
      reply->result->Success(reply->value);
      return 0;
    }
    case kQuitMessage:
      DestroyWindow(hwnd);
      return 0;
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
        case NIN_BALLOONUSERCLICK:
          if (channel_ && !notification_tag_.empty()) {
            channel_->InvokeMethod(
                "notificationClicked",
                std::make_unique<flutter::EncodableValue>(notification_tag_));
          }
          break;
      }
      return 0;
    case WM_POWERBROADCAST:
      if (channel_) {
        if (wparam == PBT_APMSUSPEND) {
          channel_->InvokeMethod("sleeping", nullptr);
        } else if (wparam == PBT_APMRESUMEAUTOMATIC) {
          channel_->InvokeMethod("woke", nullptr);
        } else if (wparam == PBT_POWERSETTINGCHANGE) {
          // The displays turned off or back on (or dimmed, which is on).
          const auto* setting =
              reinterpret_cast<const POWERBROADCAST_SETTING*>(lparam);
          if (setting && setting->PowerSetting == GUID_CONSOLE_DISPLAY_STATE &&
              setting->DataLength >= sizeof(DWORD)) {
            const DWORD state =
                *reinterpret_cast<const DWORD*>(setting->Data);
            channel_->InvokeMethod(state == 0 ? "screensAsleep"
                                              : "screensAwake",
                                   nullptr);
          }
        }
      }
      return TRUE;
    case WM_WTSSESSION_CHANGE:
      if (channel_) {
        if (wparam == WTS_SESSION_LOCK) {
          channel_->InvokeMethod("locked", nullptr);
        } else if (wparam == WTS_SESSION_UNLOCK) {
          channel_->InvokeMethod("unlocked", nullptr);
        }
      }
      return 0;
    case WM_TIMECHANGE:
      if (channel_) {
        channel_->InvokeMethod("clockChanged", nullptr);
      }
      return 0;
    case WM_CLIPBOARDUPDATE:
      ReportClipboard();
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
