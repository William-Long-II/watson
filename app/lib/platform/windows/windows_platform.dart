import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import '../../apps/apps_source.dart';
import '../channel_platform.dart';
import '../platform.dart';
import 'win32.dart';

/// Win32 `MOD_ALT`, `MOD_CONTROL` and `MOD_SHIFT`, and the virtual-key
/// code: letters and digits are their own character codes, F1 is 0x70.
({int modifiers, int key}) windowsHotkeyCodes(Hotkey hotkey) => (
  modifiers:
      (hotkey.alt ? 0x1 : 0) |
      (hotkey.ctrl ? 0x2 : 0) |
      (hotkey.shift ? 0x4 : 0),
  key: switch (hotkey.key) {
    'Space' => 0x20,
    final key when key.length == 1 => key.codeUnitAt(0),
    final key => 0x6F + int.parse(key.substring(1)),
  },
);

/// Runs the Inno Setup installer of a newer Watson without its
/// pages. It closes this copy if it is still open, and opens the
/// new one when it is done.
///
/// When this copy is signed, the installer must be signed by the same
/// people: the hash it was checked against came from the same place as
/// the installer, and proves only that the two belong together.
class WindowsUpdateInstaller implements UpdateInstaller {
  WindowsUpdateInstaller({required this.signerOf, String? executable})
    : _executable = executable ?? Platform.resolvedExecutable;

  /// Who signed a file, or null when nobody Windows trusts did.
  final Future<String?> Function(String path) signerOf;
  final String _executable;

  @override
  Future<void> install(String path) async {
    final String? mine;
    final String? theirs;
    try {
      mine = await signerOf(_executable);
      theirs = mine == null ? null : await signerOf(path);
    } on Exception {
      throw const UpdateFailure('The download could not be checked.');
    }
    // A copy nobody signed was built by hand, and has no one to match.
    if (mine != null && theirs != mine) {
      throw const UpdateFailure(
        'The download is not signed by the makers of this Watson, so it '
        'was not installed.',
      );
    }
    try {
      await Process.start(path, const [
        '/SILENT',
        '/SUPPRESSMSGBOXES',
        '/NORESTART',
      ], mode: ProcessStartMode.detached);
    } on ProcessException catch (error) {
      throw UpdateFailure(
        'The installer could not be started: ${error.message}',
      );
    }
  }
}

class WindowsOpener implements Opener {
  @override
  bool open(String path) => shellOpen(path);

  @override
  void reveal(String path) {
    unawaited(Process.start('explorer.exe', ['/select,', path]));
  }

  @override
  void openAsAdmin(String path) => shellOpen(path, verb: 'runas');

  @override
  void showInstallFolder(String path) {
    unawaited(
      Isolate.run(() {
        final target = shortcutTarget(path);
        // A stale shortcut's target would leave Explorer in some other folder.
        return target != null && File(target).existsSync() ? target : path;
      }).then(reveal, onError: (Object _) => reveal(path)),
    );
  }

  @override
  void openWith(String path) {
    unawaited(Isolate.run(() => shellOpenWith(path)));
  }

  @override
  void showProperties(String path) => shellProperties(path);

  @override
  Future<void> trash(String path) => Isolate.run(() => recycle(path));
}

UserFolders windowsUserFolders() => UserFolders(
  home: Platform.environment['USERPROFILE'] ?? '',
  usual: [
    ?knownFolder(folderDesktop),
    ?knownFolder(folderDocuments),
    ?knownFolder(folderDownloads),
  ],
);

class WindowsIconSource implements IconSource {
  @override
  Future<List<IconPixels?>> load(List<String> paths) {
    return Isolate.run(() => _readIcons(paths));
  }
}

/// Runs in one go, with no awaits, so every shell call stays on the
/// thread that initialised COM.
List<IconPixels?> _readIcons(List<String> paths) {
  final reader = ShellIconReader();
  return [for (final path in paths) reader.read(path)];
}

/// Start Menu shortcuts, for this user and for all users, and the
/// packaged apps that have no shortcut, such as those from the Store.
class WindowsAppCatalog implements AppCatalog {
  @override
  Future<List<AppEntry>> scan() => Isolate.run(_scanApps);

  @override
  List<String> get folders => _startMenus();
}

List<String> _startMenus() {
  final env = Platform.environment;
  return [
    '${env['ProgramData']}\\Microsoft\\Windows\\Start Menu\\Programs',
    '${env['APPDATA']}\\Microsoft\\Windows\\Start Menu\\Programs',
  ];
}

/// Runs in one go, with no awaits, so every shell call stays on the
/// thread that initialised COM.
List<AppEntry> _scanApps() {
  final roots = _startMenus();
  final byName = <String, AppEntry>{};
  for (final root in roots) {
    final dir = Directory(root);
    if (!dir.existsSync()) continue;
    try {
      for (final entity in dir.listSync(recursive: true, followLinks: false)) {
        if (entity is! File) continue;
        final path = entity.path;
        if (!path.toLowerCase().endsWith('.lnk')) continue;
        final slash = path.lastIndexOf('\\');
        final file = path.substring(slash + 1);
        final name = file.substring(0, file.length - 4);
        if (name.toLowerCase().contains('uninstall')) continue;
        // "Accessories\System Tools" reads "Accessories › System Tools".
        final folder = slash > root.length
            ? path.substring(root.length + 1, slash).replaceAll('\\', ' › ')
            : null;
        byName.putIfAbsent(
          name.toLowerCase(),
          () => AppEntry(name: name, path: path, folder: folder),
        );
      }
    } on FileSystemException {
      // A folder this user cannot read; the rest still index.
    }
  }
  // A packaged app that also has a shortcut keeps the shortcut, which
  // says where in the Start Menu it sits.
  for (final app in packagedApps()) {
    byName.putIfAbsent(
      app.name.toLowerCase(),
      () => AppEntry(name: app.name, path: app.path),
    );
  }
  return byName.values.toList();
}

/// Where this user's Watson data is kept. The Tauri app keeps its own
/// in a `Watson` folder beside this, so the two never share a file.
Directory watsonDataDirectory() {
  return Directory('${Platform.environment['APPDATA']}\\Watson\\next');
}

/// The sound, brightness and dark mode by the runner, which has COM to
/// reach them; see `windows/runner/system_settings.cpp`.
class WindowsSystemControl implements SystemControl {
  static const _runner = ChannelSystemSettings();

  @override
  Future<void> run(SystemCommand command) async {
    switch (command) {
      case SystemCommand.lock:
        lockScreen();
      case SystemCommand.sleep:
        // It returns only on waking.
        await Isolate.run(suspend);
      case SystemCommand.restart:
        await _shutdown(['/r', '/t', '0']);
      case SystemCommand.shutDown:
        await _shutdown(['/s', '/t', '0']);
      case SystemCommand.signOut:
        await _shutdown(['/l']);
      case SystemCommand.emptyTrash:
        await Isolate.run(emptyRecycleBin);
      case SystemCommand.mute || SystemCommand.unmute:
        await _runner.send('setMuted', command == SystemCommand.mute);
      case SystemCommand.darkMode || SystemCommand.lightMode:
        await _runner.send('setDark', command == SystemCommand.darkMode);
    }
  }

  @override
  Future<int?> level(Level level) => _runner.percent(switch (level) {
    Level.volume => 'getVolume',
    Level.brightness => 'getBrightness',
  });

  @override
  Future<void> setLevel(Level level, int percent) =>
      _runner.send(switch (level) {
        Level.volume => 'setVolume',
        Level.brightness => 'setBrightness',
      }, percent);

  @override
  Future<List<SoundOutput>> outputs() => _runner.outputs();

  @override
  Future<void> useOutput(String id) => _runner.send('useOutput', id);

  /// With no wait given, apps with unsaved work may still say no.
  static Future<void> _shutdown(List<String> arguments) async {
    try {
      await Process.run('shutdown.exe', arguments);
    } on ProcessException {
      // Nothing is left on screen to say so.
    }
  }
}
