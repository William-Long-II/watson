import 'dart:async';
import 'dart:io';

import '../../apps/apps_source.dart';
import '../channel_platform.dart';
import '../platform.dart';

/// Carbon's modifier bits (`optionKey`, `controlKey`, `shiftKey`,
/// `cmdKey`) and virtual key code, which is the key's place on the keyboard and not
/// its letter. Alt is the Option key.
({int modifiers, int key}) macHotkeyCodes(Hotkey hotkey) => (
  modifiers:
      (hotkey.alt ? 0x0800 : 0) |
      (hotkey.ctrl ? 0x1000 : 0) |
      (hotkey.shift ? 0x0200 : 0) |
      (hotkey.cmd ? 0x0100 : 0),
  key: _keyCodes[hotkey.key]!,
);

const _keyCodes = {
  'Space': 49,
  'A': 0, 'S': 1, 'D': 2, 'F': 3, 'H': 4, 'G': 5, 'Z': 6, 'X': 7, //
  'C': 8, 'V': 9, 'B': 11, 'Q': 12, 'W': 13, 'E': 14, 'R': 15, 'Y': 16,
  'T': 17, 'O': 31, 'U': 32, 'I': 34, 'P': 35, 'L': 37, 'J': 38, 'K': 40,
  'N': 45, 'M': 46,
  '1': 18, '2': 19, '3': 20, '4': 21, '6': 22, '5': 23, '9': 25, '7': 26, //
  '8': 28, '0': 29,
  'F1': 122, 'F2': 120, 'F3': 99, 'F4': 118, 'F5': 96, 'F6': 97, //
  'F7': 98, 'F8': 100, 'F9': 101, 'F10': 109, 'F11': 103, 'F12': 111,
};

/// `open`, which does what a double click in Finder does.
class MacOpener implements Opener {
  @override
  bool open(String path) {
    try {
      // `--` so a name that starts with a dash is not read as an option.
      return Process.runSync('/usr/bin/open', ['--', path]).exitCode == 0;
    } on ProcessException {
      return false;
    }
  }

  @override
  void reveal(String path) {
    unawaited(
      Process.start('/usr/bin/open', [
        '-R',
        '--',
        path,
      ]).then<void>((_) {}, onError: (Object _) {}),
    );
  }

  @override
  void openAsAdmin(String path) {}

  @override
  void showInstallFolder(String path) {}

  @override
  void openWith(String path) {
    unawaited(_openWith(path));
  }

  Future<void> _openWith(String path) async {
    final chosen = await _script([
      'activate',
      'POSIX path of (choose application with prompt "Open with:" as alias)',
    ], const []);
    if (chosen == null) return;
    await Process.start('/usr/bin/open', [
      '-a',
      chosen.trim(),
      '--',
      path,
    ]).then<void>((_) {}, onError: (Object _) {});
  }

  @override
  void showProperties(String path) {
    unawaited(
      _script(
        [
          'on run argv',
          'tell application "Finder"',
          'activate',
          'open information window of (POSIX file (item 1 of argv) as alias)',
          'end tell',
          'end run',
        ],
        [path],
      ),
    );
  }

  /// Through the Finder, so that Put Back can return it.
  @override
  Future<void> trash(String path) => _script(
    [
      'on run argv',
      'tell application "Finder" to delete (POSIX file (item 1 of argv) as alias)',
      'end run',
    ],
    [path],
  );

  /// Runs AppleScript [lines], with [arguments] as `argv` so no path
  /// is ever read as script. What it printed, or null if it failed.
  static Future<String?> _script(
    List<String> lines,
    List<String> arguments,
  ) async {
    try {
      final run = await Process.run('/usr/bin/osascript', [
        for (final line in lines) ...['-e', line],
        ...arguments,
      ]);
      return run.exitCode == 0 ? run.stdout as String : null;
    } on ProcessException {
      return null;
    }
  }
}

UserFolders macUserFolders() {
  final home = Platform.environment['HOME'] ?? '';
  return UserFolders(
    home: home,
    usual: [
      for (final name in ['Desktop', 'Documents', 'Downloads'])
        if (Directory('$home/$name').existsSync()) '$home/$name',
    ],
  );
}

/// The apps in the folders Finder and Launchpad show them from.
class MacAppCatalog implements AppCatalog {
  /// The user's own first: a copy there is the one they chose.
  @override
  List<String> get folders => [
    '${Platform.environment['HOME'] ?? ''}/Applications',
    '/Applications',
    '/System/Applications',
    '/System/Library/CoreServices/Applications',
  ];

  @override
  Future<List<AppEntry>> scan() async {
    final byName = <String, AppEntry>{};
    for (final root in folders) {
      await _scan(Directory(root), root, 0, byName);
    }
    // Finder is an app like any other, kept where no folder above looks.
    const finder = '/System/Library/CoreServices/Finder.app';
    if (Directory(finder).existsSync()) {
      byName.putIfAbsent(
        'finder',
        () => AppEntry(name: 'Finder', path: finder),
      );
    }
    return byName.values.toList();
  }

  /// Apps sit at the top or a folder or two down, as in Utilities.
  static const _deepest = 2;

  Future<void> _scan(
    Directory folder,
    String root,
    int depth,
    Map<String, AppEntry> byName,
  ) async {
    final List<FileSystemEntity> entries;
    try {
      entries = await folder.list(followLinks: false).toList();
    } on FileSystemException {
      // Not there, or not this user's to read.
      return;
    }
    for (final entry in entries) {
      final path = entry.path;
      final file = path.substring(path.lastIndexOf('/') + 1);
      if (file.startsWith('.')) continue;
      if (file.endsWith('.app')) {
        final name = file.substring(0, file.length - 4);
        final within = folder.path.length > root.length
            ? folder.path.substring(root.length + 1).replaceAll('/', ' › ')
            : null;
        byName.putIfAbsent(
          name.toLowerCase(),
          () => AppEntry(name: name, path: path, folder: within),
        );
      } else if (entry is Directory && depth < _deepest) {
        await _scan(entry, root, depth + 1, byName);
      }
    }
  }
}

/// Where this user's Watson data is kept.
Directory macDataDirectory() => Directory(
  '${Platform.environment['HOME']}/Library/Application Support/Watson',
);

/// The sound and dark mode by AppleScript; the brightness of the Mac's
/// own screen and the sound output by the runner.
class MacSystemControl implements SystemControl {
  static const _runner = ChannelSystemSettings();

  @override
  Future<void> run(SystemCommand command) async {
    final events = 'tell application "System Events" to';
    switch (command) {
      case SystemCommand.lock:
        // As Control+Command+Q does.
        await MacOpener._script([
          '$events keystroke "q" using {control down, command down}',
        ], const []);
      case SystemCommand.sleep:
        try {
          await Process.run('/usr/bin/pmset', ['sleepnow']);
        } on ProcessException {
          // Nothing is left on screen to say so.
        }
      case SystemCommand.restart:
        await MacOpener._script(['$events restart'], const []);
      case SystemCommand.shutDown:
        await MacOpener._script(['$events shut down'], const []);
      case SystemCommand.signOut:
        await MacOpener._script(['$events log out'], const []);
      case SystemCommand.emptyTrash:
        await MacOpener._script([
          'tell application "Finder" to empty trash',
        ], const []);
      case SystemCommand.mute || SystemCommand.unmute:
        final muted = command == SystemCommand.mute;
        await MacOpener._script(['set volume output muted $muted'], const []);
      case SystemCommand.darkMode || SystemCommand.lightMode:
        final dark = command == SystemCommand.darkMode;
        await MacOpener._script([
          '$events tell appearance preferences to set dark mode to $dark',
        ], const []);
    }
  }

  @override
  Future<int?> level(Level level) async {
    switch (level) {
      case Level.volume:
        // "missing value" where the output has no volume of its own.
        final said = await MacOpener._script([
          'output volume of (get volume settings)',
        ], const []);
        return int.tryParse(said?.trim() ?? '')?.clamp(0, 100);
      case Level.brightness:
        return _runner.percent('getBrightness');
    }
  }

  @override
  Future<void> setLevel(Level level, int percent) async {
    switch (level) {
      case Level.volume:
        await MacOpener._script([
          'set volume output volume $percent',
          'set volume output muted false',
        ], const []);
      case Level.brightness:
        await _runner.send('setBrightness', percent);
    }
  }

  @override
  Future<List<SoundOutput>> outputs() => _runner.outputs();

  @override
  Future<void> useOutput(String id) => _runner.send('useOutput', id);
}
