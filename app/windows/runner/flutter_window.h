#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "win32_window.h"

// The launcher bar: a hidden popup that a global hotkey shows and hides.
class FlutterWindow : public Win32Window {
 public:
  // Size in logical pixels. The bar never resizes.
  static constexpr int kWidth = 720;
  static constexpr int kHeight = 468;

  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void ShowBar();
  void HideBar();
  // Replaces the current hotkey. False when another app holds the keys.
  bool SetHotkey(UINT modifiers, UINT key);
  // Colours the outline Windows 11 draws round the window, from 0xRRGGBB.
  void SetBorderColor(UINT rgb);
  void AddTrayIcon();
  void RemoveTrayIcon();
  // Opens the notification-area menu at a screen position.
  void ShowTrayMenu(int x, int y);

  flutter::DartProject project_;
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  // True while HideBar runs, so its own deactivation is not reported as blur.
  bool hiding_ = false;
  // The window that had focus when the bar opened.
  HWND previous_ = nullptr;
  HICON tray_icon_ = nullptr;
  UINT taskbar_created_ = 0;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
