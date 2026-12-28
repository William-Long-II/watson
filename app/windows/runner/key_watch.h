#ifndef RUNNER_KEY_WATCH_H_
#define RUNNER_KEY_WATCH_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <atomic>
#include <memory>
#include <string>
#include <thread>

// Watches the keyboard, while Dart asks, so that snippets expand as
// their keywords are typed in any app (lib/snippets/snippet_typer.dart).
//
// Each key pressed in another app is passed on to Dart over the
// `watson/keys` channel as it comes and is not kept here. Keys are not
// passed on while a password box or other secure field has the
// keyboard, nor while Watson's own window has it, nor when another
// program sent them.
class KeyWatch {
 public:
  explicit KeyWatch(flutter::BinaryMessenger* messenger);
  ~KeyWatch();

 private:
  bool Start();
  void Stop();
  // Takes back `erase` characters and types `text`, unless a key came
  // after the one numbered `after` or a secure field has the keyboard.
  bool Replace(int64_t after, int erase, const std::wstring& text);
  // Runs on the window's thread: passes a key on to Dart.
  static LRESULT CALLBACK WindowProc(HWND hwnd, UINT message, WPARAM wparam,
                                     LPARAM lparam);

  // The thread that looks at each field as it gets the keyboard, which
  // asks other apps and so may be slow.
  void RunFocus();

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  // A message-only window on Flutter's thread, where keys are posted.
  HWND window_ = nullptr;
  // The keyboard and mouse hooks' thread. It does nothing slow, as
  // Windows drops a hook that keeps the keyboard waiting.
  std::thread hooks_;
  std::thread focus_;
  std::atomic<DWORD> hooks_id_{0};
  std::atomic<DWORD> focus_id_{0};
};

#endif  // RUNNER_KEY_WATCH_H_
