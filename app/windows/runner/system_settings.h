#ifndef RUNNER_SYSTEM_SETTINGS_H_
#define RUNNER_SYSTEM_SETTINGS_H_

#include <flutter/encodable_value.h>
#include <flutter/method_call.h>
#include <flutter/method_result.h>

#include <functional>
#include <memory>

// Runs the work it is given away from the window's thread and answers
// the call with what the work returns.
using OffThread =
    std::function<void(std::function<flutter::EncodableValue()> work)>;

// Answers the calls for the computer's own settings: the volume and
// sound output, the screens' brightness and dark mode. See
// `WindowsSystemControl` in `lib/platform/windows/windows_platform.dart`.
// Returns false for any other call, which is left to the caller.
// Slow calls are handed to [off_thread], which takes [result].
bool HandleSystemSetting(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>& result,
    const OffThread& off_thread);

#endif  // RUNNER_SYSTEM_SETTINGS_H_
