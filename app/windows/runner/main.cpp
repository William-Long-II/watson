#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

namespace {

// Ends the copy already running when it no longer answers, so that this
// one can take its place. False when that copy is well, or is not found.
bool EndStuckCopy() {
  HWND first = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"Watson");
  if (!first) {
    return false;
  }
  DWORD_PTR answer = 0;
  if (::SendMessageTimeoutW(first, WM_NULL, 0, 0, SMTO_ABORTIFHUNG, 3000,
                            &answer)) {
    return false;
  }
  DWORD pid = 0;
  ::GetWindowThreadProcessId(first, &pid);
  HANDLE process = ::OpenProcess(
      PROCESS_TERMINATE | SYNCHRONIZE | PROCESS_QUERY_LIMITED_INFORMATION,
      FALSE, pid);
  if (!process) {
    return false;
  }
  // Other apps made with Flutter have a window of the same class.
  wchar_t theirs[MAX_PATH] = L"";
  wchar_t ours[MAX_PATH] = L"";
  DWORD length = MAX_PATH;
  ::QueryFullProcessImageNameW(process, 0, theirs, &length);
  ::GetModuleFileNameW(nullptr, ours, MAX_PATH);
  const wchar_t* their_name = wcsrchr(theirs, L'\\');
  const wchar_t* our_name = wcsrchr(ours, L'\\');
  bool ended = false;
  if (their_name && our_name && _wcsicmp(their_name, our_name) == 0) {
    ::TerminateProcess(process, 1);
    ended = ::WaitForSingleObject(process, 3000) == WAIT_OBJECT_0;
  }
  ::CloseHandle(process);
  return ended;
}

// Has the copy already running show its bar. This copy was just started
// by the user, so it may hand on the right to come to the front.
void ShowFirstCopy() {
  HWND first = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"Watson");
  if (!first) {
    return;
  }
  DWORD pid = 0;
  ::GetWindowThreadProcessId(first, &pid);
  ::AllowSetForegroundWindow(pid);
  ::PostMessageW(first, ::RegisterWindowMessageW(FlutterWindow::kShowMessage),
                 0, 0);
}

// A copy that started this one in its own place said so with
// "--after=<its process>"; it is given a moment to be gone.
void WaitForCopyBefore(const wchar_t* command_line) {
  const wchar_t* after = wcsstr(command_line, L"--after=");
  if (!after) {
    return;
  }
  const DWORD pid = wcstoul(after + 8, nullptr, 10);
  if (HANDLE before = ::OpenProcess(SYNCHRONIZE, FALSE, pid)) {
    ::WaitForSingleObject(before, 5000);
    ::CloseHandle(before);
  }
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  WaitForCopyBefore(command_line);

  // A second copy would fight the first for the hotkey, so it has the
  // first show its bar and exits.
  HANDLE instance_lock =
      ::CreateMutexW(nullptr, TRUE, L"Local\\com.watson.launcher.instance");
  if (instance_lock && ::GetLastError() == ERROR_ALREADY_EXISTS &&
      !EndStuckCopy()) {
    ShowFirstCopy();
    ::CloseHandle(instance_lock);
    return EXIT_SUCCESS;
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(FlutterWindow::kWidth, FlutterWindow::kHeight);
  if (!window.Create(L"Watson", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
