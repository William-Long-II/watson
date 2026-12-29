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
// `watson/keys` channel as it comes and is not kept here. Keys are
// passed on only while the field with the keyboard is known to be a
// text box that is not a password box: not while a password box or
// other secure field has it, nor a field Windows cannot say anything
// sure about, nor Watson's own window, nor when another program sent
// the keys.
class KeyWatch {
 public:
  explicit KeyWatch(flutter::BinaryMessenger* messenger);
  ~KeyWatch();

 private:
  using Result = flutter::MethodResult<flutter::EncodableValue>;

  bool Start();
  void Stop();
  // Takes back `erase` characters and types `text`, unless a key came
  // after the one numbered `after` or the field with the keyboard is
  // not known to be a plain text box. Answers `result` later: the
  // field is looked at again first, which asks its app.
  void Replace(int64_t after, int erase, const std::wstring& text,
               std::unique_ptr<Result> result);
  // Runs on the window's thread: passes a key on to Dart, or answers a
  // replacement.
  static LRESULT CALLBACK WindowProc(HWND hwnd, UINT message, WPARAM wparam,
                                     LPARAM lparam);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  // A message-only window on Flutter's thread, where keys are posted.
  HWND window_ = nullptr;
  // The keyboard and mouse hooks' thread. It does nothing slow, as
  // Windows drops a hook that keeps the keyboard waiting.
  std::thread hooks_;
  std::atomic<DWORD> hooks_id_{0};
};

#endif  // RUNNER_KEY_WATCH_H_
