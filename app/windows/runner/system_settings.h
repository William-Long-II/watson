#ifndef RUNNER_SYSTEM_SETTINGS_H_
#define RUNNER_SYSTEM_SETTINGS_H_

#include <flutter/encodable_value.h>
#include <flutter/method_call.h>
#include <flutter/method_result.h>

// Answers the calls for the computer's own settings: the volume and
// sound output, the screens' brightness and dark mode. See
// `WindowsSystemControl` in `lib/platform/windows/windows_platform.dart`.
// Returns false for any other call, which is left to the caller.
bool HandleSystemSetting(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    flutter::MethodResult<flutter::EncodableValue>& result);

#endif  // RUNNER_SYSTEM_SETTINGS_H_
