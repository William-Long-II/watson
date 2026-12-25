import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../apps/apps_source.dart';
import '../platform.dart';

/// X11's modifier bits (Shift, Control, Mod1 for Alt, Mod4 for the
/// Super key) and the keysym of the key, which the runner turns into
/// the keyboard's own code. See `linux/runner/my_application.cc`.
({int modifiers, int key}) linuxHotkeyCodes(Hotkey hotkey) => (
  modifiers:
      (hotkey.shift ? 0x01 : 0) |
      (hotkey.ctrl ? 0x04 : 0) |
      (hotkey.alt ? 0x08 : 0) |
      (hotkey.cmd ? 0x40 : 0),
  key: _keysym(hotkey.key),
);

int _keysym(String key) {
  if (key == 'Space') return 0x20;
  if (key.length > 1 && key.startsWith('F')) {
    return 0xFFBE + int.parse(key.substring(1)) - 1;
  }
  // Letters by their small form, digits as they are.
  return key.toLowerCase().codeUnitAt(0);
}

String _home(Map<String, String> env) => env['HOME'] ?? '';

/// Where this user's Watson data is kept.
Directory linuxDataDirectory([Map<String, String>? environment]) {
  final env = environment ?? Platform.environment;
  final data = env['XDG_DATA_HOME'];
  return Directory(
    '${data == null || data.isEmpty ? '${_home(env)}/.local/share' : data}/watson',
  );
}

/// What a .desktop file says of an app, as far as Watson needs it.
class DesktopEntry {
  const DesktopEntry({required this.name, required this.listed});

  final String name;

  /// False for an entry that menus are told to leave out.
  final bool listed;
}

/// Reads the `[Desktop Entry]` part of a .desktop file. Null when it
/// does not describe an app that can be started. [desktops] is what
/// `XDG_CURRENT_DESKTOP` names, for entries meant for some desktops
/// only.
DesktopEntry? parseDesktopEntry(
  String text, {
  Set<String> desktops = const {},
}) {
  final fields = <String, String>{};
  var inside = false;
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    if (line.startsWith('[')) {
      if (inside) break;
      inside = line == '[Desktop Entry]';
      continue;
    }
    if (!inside) continue;
    final at = line.indexOf('=');
    if (at <= 0) continue;
    fields.putIfAbsent(
      line.substring(0, at).trim(),
      () => line.substring(at + 1).trim(),
    );
  }
  final name = fields['Name'];
  if (fields['Type'] != 'Application' ||
      name == null ||
      name.isEmpty ||
      !fields.containsKey('Exec')) {
    return null;
  }
  Set<String> list(String key) => {
    for (final item in (fields[key] ?? '').split(';'))
      if (item.isNotEmpty) item,
  };
  final only = list('OnlyShowIn');
  final not = list('NotShowIn');
  return DesktopEntry(
    name: name,
    listed:
        fields['NoDisplay'] != 'true' &&
        fields['Hidden'] != 'true' &&
        (only.isEmpty || only.intersection(desktops).isNotEmpty) &&
        not.intersection(desktops).isEmpty,
  );
}

/// The folders .desktop files are kept in, the user's own first, so
/// that a copy there stands in for the system's.
List<String> linuxAppFolders(Map<String, String> env) {
  final home = _home(env);
  final own = env['XDG_DATA_HOME'];
  final shared = env['XDG_DATA_DIRS'];
  final roots = [
    own == null || own.isEmpty ? '$home/.local/share' : own,
    ...(shared == null || shared.isEmpty
            ? '/usr/local/share:/usr/share'
            : shared)
        .split(':'),
    // Where Flatpak and Snap put theirs, for a session that was not
    // told of them.
    '$home/.local/share/flatpak/exports/share',
    '/var/lib/flatpak/exports/share',
    '/var/lib/snapd/desktop',
  ];
  final seen = <String>{};
  return [
    for (final root in roots)
      if (root.isNotEmpty && seen.add(_trimmed(root)))
        '${_trimmed(root)}/applications',
  ];
}

String _trimmed(String folder) => folder.length > 1 && folder.endsWith('/')
    ? folder.substring(0, folder.length - 1)
    : folder;

/// The apps the desktop's own menu would list.
class LinuxAppCatalog implements AppCatalog {
  LinuxAppCatalog({Map<String, String>? environment})
    : _env = environment ?? Platform.environment;

  final Map<String, String> _env;

  @override
  List<String> get folders => linuxAppFolders(_env);

  @override
  Future<List<AppEntry>> scan() async {
    final desktops = {
      for (final name in (_env['XDG_CURRENT_DESKTOP'] ?? '').split(':'))
        if (name.isNotEmpty) name,
    };
    // By id, which is the file's place under its folder: the first
    // found is the one that counts, hidden or not.
    final byId = <String, AppEntry?>{};
    for (final folder in linuxAppFolders(_env)) {
      final List<FileSystemEntity> files;
      try {
        files = await Directory(folder).list(recursive: true).toList();
      } on FileSystemException {
        // Not there, or not this user's to read.
        continue;
      }
      for (final file in files) {
        final path = file.path;
        if (file is! File || !path.endsWith('.desktop')) continue;
        final id = path
            .substring(folder.length + 1)
            .replaceAll(Platform.pathSeparator, '-');
        if (byId.containsKey(id)) continue;
        final DesktopEntry? entry;
        try {
          entry = parseDesktopEntry(
            await file.readAsString(),
            desktops: desktops,
          );
        } on FileSystemException {
          continue;
        } on FormatException {
          // Not text Watson can read.
          continue;
        }
        byId[id] = entry != null && entry.listed
            ? AppEntry(name: entry.name, path: path)
            : null;
      }
    }
    return [for (final app in byId.values) ?app];
  }
}

/// `gio launch` for an app, as its .desktop file describes it, and
/// `xdg-open` for everything else. Neither is waited for: some
/// desktops keep `xdg-open` running for as long as what it opened.
class LinuxOpener implements Opener {
  static final _address = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:');

  @override
  bool open(String path) {
    final isAddress = _address.hasMatch(path) && !path.startsWith('/');
    if (!isAddress &&
        FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound) {
      return false;
    }
    final command = path.endsWith('.desktop') && !isAddress
        ? ['gio', 'launch', path]
        : ['xdg-open', path];
    unawaited(
      Process.start(
        command.first,
        command.sublist(1),
        mode: ProcessStartMode.detached,
      ).then<void>((_) {}, onError: (Object _) {}),
    );
    return true;
  }

  @override
  void reveal(String path) {
    unawaited(_reveal(path));
  }

  /// [path] as an address `dbus-send` takes as one item of a list: it
  /// parts a list at each comma, so a comma is written as its code.
  static String revealAddress(String path) =>
      Uri.file(path, windows: false).toString().replaceAll(',', '%2C');

  /// Asks the file manager to show [path] selected; one that does not
  /// answer to that is asked for the folder instead.
  Future<void> _reveal(String path) async {
    if (!await _askFileManager('ShowItems', path)) open(File(path).parent.path);
  }

  @override
  void openAsAdmin(String path) {}

  @override
  void showInstallFolder(String path) {}

  /// Never offered: there is no one way to ask for an app here.
  @override
  void openWith(String path) {}

  @override
  void showProperties(String path) {
    unawaited(_askFileManager('ShowItemProperties', path));
  }

  @override
  Future<void> trash(String path) async {
    try {
      await Process.run('gio', ['trash', '--', path]);
    } on ProcessException {
      // No gio here.
    }
  }

  /// Calls [method] of the file manager's D-Bus interface on [path].
  /// False when there is no `dbus-send`, or no file manager answered.
  Future<bool> _askFileManager(String method, String path) async {
    try {
      final asked = await Process.run('dbus-send', [
        '--session',
        '--print-reply',
        '--dest=org.freedesktop.FileManager1',
        '/org/freedesktop/FileManager1',
        'org.freedesktop.FileManager1.$method',
        'array:string:${revealAddress(path)}',
        'string:',
      ]);
      return asked.exitCode == 0;
    } on ProcessException {
      return false;
    }
  }
}

/// Desktop, Documents and Downloads as the desktop has them, which
/// may be under other names or in another language.
UserFolders linuxUserFolders([Map<String, String>? environment]) {
  final env = environment ?? Platform.environment;
  final home = _home(env);
  final config = env['XDG_CONFIG_HOME'];
  final named = <String, String>{};
  try {
    final file = File(
      '${config == null || config.isEmpty ? '$home/.config' : config}/user-dirs.dirs',
    );
    named.addAll(parseUserDirs(file.readAsStringSync(), home));
  } on FileSystemException {
    // No such file; the usual names are tried.
  }
  final usual = <String>[];
  for (final (key, fallback) in [
    ('DESKTOP', 'Desktop'),
    ('DOCUMENTS', 'Documents'),
    ('DOWNLOAD', 'Downloads'),
  ]) {
    final folder = named[key] ?? '$home/$fallback';
    // A kind the user has no folder for is given as their home.
    if (_trimmed(folder) != _trimmed(home) &&
        !usual.contains(folder) &&
        Directory(folder).existsSync()) {
      usual.add(folder);
    }
  }
  return UserFolders(home: home, usual: usual);
}

final _userDir = RegExp(r'^XDG_([A-Z]+)_DIR="(.*)"$');

/// The folders in a `user-dirs.dirs` file by kind, as in
/// `{'DOWNLOAD': '/home/me/Downloads'}`.
Map<String, String> parseUserDirs(String text, String home) => {
  for (final line in text.split('\n'))
    if (_userDir.firstMatch(line.trim()) case final match?)
      match[1]!: _trimmed(match[2]!.replaceFirst(r'$HOME', home)),
};

/// Whether the desktop starts Watson at sign-in: a .desktop file in
/// the autostart folder that names this copy.
class LinuxSignInLaunch implements SignInLaunch {
  LinuxSignInLaunch({Map<String, String>? environment, String? executable})
    : _env = environment ?? Platform.environment,
      _executable = executable ?? Platform.resolvedExecutable;

  final Map<String, String> _env;
  final String _executable;

  File get _file {
    final config = _env['XDG_CONFIG_HOME'];
    return File(
      '${config == null || config.isEmpty ? '${_home(_env)}/.config' : config}'
      '/autostart/watson.desktop',
    );
  }

  String get _exec => 'Exec="$_executable"';

  /// One left by a copy that has since moved shows as off, and is put
  /// right by switching it on.
  @override
  Future<bool> isEnabled() async {
    try {
      return (await _file.readAsString()).split('\n').contains(_exec);
    } on FileSystemException {
      return false;
    }
  }

  @override
  Future<void> setEnabled(bool enabled) async {
    final file = _file;
    try {
      if (!enabled) {
        if (file.existsSync()) file.deleteSync();
        return;
      }
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(
        '[Desktop Entry]\n'
        'Type=Application\n'
        'Name=Watson\n'
        '$_exec\n'
        'X-GNOME-Autostart-enabled=true\n',
      );
    } on FileSystemException {
      // The switch reads back what is there, so it shows as unchanged.
    }
  }
}

/// By systemd's own commands, which a desktop session is let run; the
/// sound by PulseAudio's `pactl`, which PipeWire answers too; the
/// screen's brightness by `brightnessctl`; dark mode by GNOME's setting,
/// which the desktop portal hands on to other apps.
class LinuxSystemControl implements SystemControl {
  LinuxSystemControl({this.runProgram = Process.run});

  /// Runs a program and waits for it; a stand-in in tests.
  final Future<ProcessResult> Function(
    String program,
    List<String> arguments, {
    Map<String, String>? environment,
  })
  runProgram;

  /// PulseAudio before 16.0 wrote numbers in JSON with the language's
  /// decimal sign, as in `"balance":0,00`, which is not JSON.
  static const _pactlNumbers = {'LC_NUMERIC': 'C'};

  static const _sink = '@DEFAULT_SINK@';

  @override
  Future<void> run(SystemCommand command) async {
    final session = Platform.environment['XDG_SESSION_ID'];
    await _first(switch (command) {
      SystemCommand.lock => [
        ('loginctl', ['lock-session']),
      ],
      SystemCommand.sleep => [
        ('systemctl', ['suspend']),
      ],
      SystemCommand.restart => [
        ('systemctl', ['reboot']),
      ],
      SystemCommand.shutDown => [
        ('systemctl', ['poweroff']),
      ],
      // The desktop's own, which lets apps save; ending the session
      // outright only where there is none of those.
      SystemCommand.signOut => [
        ('gnome-session-quit', ['--logout', '--no-prompt']),
        ('xfce4-session-logout', ['--logout']),
        if (session != null) ('loginctl', ['terminate-session', session]),
      ],
      SystemCommand.emptyTrash => [
        ('gio', ['trash', '--empty']),
      ],
      SystemCommand.mute => [
        ('pactl', ['set-sink-mute', _sink, '1']),
      ],
      SystemCommand.unmute => [
        ('pactl', ['set-sink-mute', _sink, '0']),
      ],
      SystemCommand.darkMode => [
        (
          'gsettings',
          ['set', 'org.gnome.desktop.interface', 'color-scheme', 'prefer-dark'],
        ),
      ],
      SystemCommand.lightMode => [
        (
          'gsettings',
          ['set', 'org.gnome.desktop.interface', 'color-scheme', 'default'],
        ),
      ],
    });
  }

  @override
  Future<int?> level(Level level) async {
    final said = await _first([
      switch (level) {
        // "Volume: front-left: 32768 /  50% / -18.06 dB, ..."
        Level.volume => ('pactl', ['get-sink-volume', _sink]),
        // "intel_backlight,backlight,400,40%,1000"
        Level.brightness => ('brightnessctl', ['-m', '-c', 'backlight']),
      },
    ]);
    final percent = RegExp(r'(\d+)%').firstMatch(said ?? '')?[1];
    return percent == null ? null : int.parse(percent).clamp(0, 100);
  }

  @override
  Future<void> setLevel(Level level, int percent) async {
    switch (level) {
      case Level.volume:
        await _first([
          ('pactl', ['set-sink-volume', _sink, '$percent%']),
        ]);
        await run(SystemCommand.unmute);
      case Level.brightness:
        await _first([
          ('brightnessctl', ['-q', '-c', 'backlight', 'set', '$percent%']),
        ]);
    }
  }

  @override
  Future<List<SoundOutput>> outputs() async {
    final listed = await _first([
      ('pactl', ['-f', 'json', 'list', 'sinks']),
    ]);
    if (listed == null) return const [];
    final inUse = (await _first([
      ('pactl', ['get-default-sink']),
    ]))?.trim();
    return linuxSoundOutputs(listed, inUse: inUse);
  }

  @override
  Future<void> useOutput(String id) => _first([
    ('pactl', ['set-default-sink', id]),
  ]);

  /// Tries each of [ways] in turn, until one works. What it printed,
  /// or null if none did.
  Future<String?> _first(List<(String, List<String>)> ways) async {
    for (final (program, arguments) in ways) {
      try {
        final result = await runProgram(
          program,
          arguments,
          environment: program == 'pactl' ? _pactlNumbers : null,
        );
        if (result.exitCode == 0) return result.stdout as String;
      } on ProcessException {
        // Not there; the next way may be.
      }
    }
    return null;
  }
}

/// The outputs in what `pactl -f json list sinks` printed, by the names
/// the sound settings show; [inUse] is the one sound plays through.
List<SoundOutput> linuxSoundOutputs(String listed, {String? inUse}) {
  final Object? sinks;
  try {
    sinks = jsonDecode(listed);
  } on FormatException {
    return const [];
  }
  if (sinks is! List) return const [];
  return [
    for (final sink in sinks)
      if (sink case {'name': final String id})
        SoundOutput(
          id: id,
          name: switch (sink['description']) {
            final String said when said.trim().isNotEmpty => said.trim(),
            _ => id,
          },
          inUse: id == inUse,
        ),
  ];
}
