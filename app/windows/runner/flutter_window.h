#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>
#include <string>

#include "key_watch.h"
#include "win32_window.h"

// The launcher bar: a hidden popup that a global hotkey shows and hides.
class FlutterWindow : public Win32Window {
 public:
  // Size in logical pixels. The bar never resizes.
  static constexpr int kWidth = 720;
  static constexpr int kHeight = 468;

  explicit FlutterWindow(const flutter::DartProject& project);

  // The message a second copy posts to the first, to have its bar shown.
  static constexpr wchar_t kShowMessage[] = L"com.watson.launcher.show";
  virtual ~FlutterWindow();

 protected:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void ShowBar();
  void HideBar();
  // Starts another copy in place of this one, without closing Flutter:
  // this is for when its drawing has stopped and closing would wait.
  void Restart(bool show);
  // Replaces the current hotkey. False when another app holds the keys.
  bool SetHotkey(UINT modifiers, UINT key);
  // Colours the outline Windows 11 draws round the window, from 0xRRGGBB.
  void SetBorderColor(UINT rgb);
  void AddTrayIcon();
  void RemoveTrayIcon();
  // Shows a notification; clicking it tells Dart of [tag].
  void Notify(const std::string& title, const std::string& body,
              const std::string& tag);
  // Whether the screen of this session is locked.
  bool IsSessionLocked();
  // Opens the notification-area menu at a screen position.
  void ShowTrayMenu(int x, int y);
  // Tells Dart what was just copied, if it is of a kind being watched
  // and its owner did not mark it as not for clipboard history.
  void ReportClipboard();
  // Sends Ctrl+V to whichever window has the keyboard.
  void PasteIntoForeground();
  // Brings another app's window to the front, in place of the one the
  // user came from.
  void FocusWindow(HWND target);

  flutter::DartProject project_;
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  // Watches typing for snippets' keywords while Dart asks it to.
  std::unique_ptr<KeyWatch> key_watch_;
  // True while HideBar runs, so its own deactivation is not reported as blur.
  bool hiding_ = false;
  // The window that had focus when the bar opened.
  HWND previous_ = nullptr;
  HICON tray_icon_ = nullptr;
  // Registered to hear when the displays turn off and on.
  HPOWERNOTIFY display_state_ = nullptr;
  // What the last notification shown was about, told when it is clicked.
  std::string notification_tag_;
  // The kinds of copy Dart wants to hear about.
  bool watch_text_ = false;
  bool watch_images_ = false;
  bool watch_files_ = false;
  UINT taskbar_created_ = 0;
  UINT show_message_ = 0;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
