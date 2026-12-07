import 'dart:io';

/// What this desktop calls the things Watson speaks of.

/// The key held with Enter or comma: Command on a Mac, where Ctrl
/// does the same but is not what anyone reaches for.
final String mainKey = Platform.isMacOS ? 'Cmd' : 'Ctrl';

/// Where files are copied from.
final String fileManager = Platform.isMacOS
    ? 'Finder'
    : Platform.isWindows
    ? 'File Explorer'
    : 'your file manager';

/// Where Watson finds the apps it lists.
final String appsPlace = Platform.isMacOS
    ? 'your Applications folders'
    : Platform.isWindows
    ? 'your Start Menu'
    : 'your desktop’s menu';
