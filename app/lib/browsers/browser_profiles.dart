import 'dart:io';

import 'package:path/path.dart' as p;

/// How a browser keeps its bookmarks and history.
enum BrowserFamily {
  /// Chrome and those built on it: Edge, Brave, Vivaldi, Opera. A
  /// `Bookmarks` file of JSON and a `History` database.
  chrome,

  /// Firefox: both in its `places.sqlite` database.
  firefox,
}

/// One profile of one browser: a folder of its own.
class BrowserProfile {
  const BrowserProfile(this.browser, this.folder, this.family);

  /// The browser's name, such as "Microsoft Edge".
  final String browser;
  final String folder;
  final BrowserFamily family;

  /// The files the bookmarks and the history are read from, which may
  /// not be there.
  String get bookmarksFile => p.join(
    folder,
    family == BrowserFamily.chrome ? 'Bookmarks' : 'places.sqlite',
  );
  String get historyFile => p.join(
    folder,
    family == BrowserFamily.chrome ? 'History' : 'places.sqlite',
  );

  @override
  bool operator ==(Object other) =>
      other is BrowserProfile &&
      other.browser == browser &&
      other.folder == folder &&
      other.family == family;

  @override
  int get hashCode => Object.hash(browser, folder, family);

  @override
  String toString() => '$browser at $folder';
}

/// Where each browser keeps its profiles on this OS, under [home]. On
/// Windows [environment] says where the AppData folders are; on Linux,
/// the config folder.
List<BrowserProfile> findBrowserProfiles({
  required String home,
  Map<String, String> environment = const {},
}) {
  final profiles = <BrowserProfile>[];
  for (final (browser, folder) in _chromeFolders(home, environment)) {
    profiles.addAll(_chromeProfiles(browser, folder));
  }
  for (final folder in _firefoxFolders(home, environment)) {
    profiles.addAll(_firefoxProfiles(folder));
  }
  return profiles;
}

/// The folder each Chrome-family browser keeps its profiles in.
List<(String, String)> _chromeFolders(String home, Map<String, String> env) {
  if (Platform.isWindows) {
    final local = env['LOCALAPPDATA'] ?? p.join(home, 'AppData', 'Local');
    final roaming = env['APPDATA'] ?? p.join(home, 'AppData', 'Roaming');
    return [
      ('Google Chrome', p.join(local, 'Google', 'Chrome', 'User Data')),
      ('Chrome Beta', p.join(local, 'Google', 'Chrome Beta', 'User Data')),
      ('Chromium', p.join(local, 'Chromium', 'User Data')),
      ('Microsoft Edge', p.join(local, 'Microsoft', 'Edge', 'User Data')),
      ('Brave', p.join(local, 'BraveSoftware', 'Brave-Browser', 'User Data')),
      ('Vivaldi', p.join(local, 'Vivaldi', 'User Data')),
      ('Opera', p.join(roaming, 'Opera Software', 'Opera Stable')),
      ('Opera GX', p.join(roaming, 'Opera Software', 'Opera GX Stable')),
    ];
  }
  if (Platform.isMacOS) {
    final support = p.join(home, 'Library', 'Application Support');
    return [
      ('Google Chrome', p.join(support, 'Google', 'Chrome')),
      ('Chrome Beta', p.join(support, 'Google', 'Chrome Beta')),
      ('Chromium', p.join(support, 'Chromium')),
      ('Microsoft Edge', p.join(support, 'Microsoft Edge')),
      ('Brave', p.join(support, 'BraveSoftware', 'Brave-Browser')),
      ('Vivaldi', p.join(support, 'Vivaldi')),
      ('Opera', p.join(support, 'com.operasoftware.Opera')),
    ];
  }
  final config = env['XDG_CONFIG_HOME'] ?? p.join(home, '.config');
  return [
    ('Google Chrome', p.join(config, 'google-chrome')),
    ('Chrome Beta', p.join(config, 'google-chrome-beta')),
    ('Chromium', p.join(config, 'chromium')),
    ('Chromium', p.join(home, 'snap', 'chromium', 'common', 'chromium')),
    ('Microsoft Edge', p.join(config, 'microsoft-edge')),
    ('Brave', p.join(config, 'BraveSoftware', 'Brave-Browser')),
    ('Vivaldi', p.join(config, 'vivaldi')),
    ('Opera', p.join(config, 'opera')),
  ];
}

/// The folders holding a Firefox `profiles.ini`.
List<String> _firefoxFolders(String home, Map<String, String> env) {
  if (Platform.isWindows) {
    final roaming = env['APPDATA'] ?? p.join(home, 'AppData', 'Roaming');
    return [p.join(roaming, 'Mozilla', 'Firefox')];
  }
  if (Platform.isMacOS) {
    return [p.join(home, 'Library', 'Application Support', 'Firefox')];
  }
  return [
    p.join(home, '.mozilla', 'firefox'),
    p.join(home, 'snap', 'firefox', 'common', '.mozilla', 'firefox'),
    p.join(home, '.var', 'app', 'org.mozilla.firefox', '.mozilla', 'firefox'),
  ];
}

/// Each profile of a Chrome-family browser is a folder in [folder]
/// with a `Bookmarks` or `History` file in it: "Default", "Profile 1"
/// and so on. Opera keeps its one profile in [folder] itself.
List<BrowserProfile> _chromeProfiles(String browser, String folder) {
  bool isProfile(String path) =>
      File(p.join(path, 'Bookmarks')).existsSync() ||
      File(p.join(path, 'History')).existsSync();
  final List<FileSystemEntity> entries;
  try {
    entries = Directory(folder).listSync(followLinks: false);
  } on FileSystemException {
    return const [];
  }
  final folders = [
    if (isProfile(folder)) folder,
    for (final entry in entries)
      if (entry is Directory && isProfile(entry.path)) entry.path,
  ]..sort();
  return [
    for (final path in folders)
      BrowserProfile(browser, path, BrowserFamily.chrome),
  ];
}

/// The profiles `profiles.ini` in [folder] names, as `Path=` lines,
/// relative to [folder] unless `IsRelative=0` says otherwise.
List<BrowserProfile> _firefoxProfiles(String folder) {
  final List<String> lines;
  try {
    lines = File(p.join(folder, 'profiles.ini')).readAsLinesSync();
  } on FileSystemException {
    return const [];
  }
  final found = <String>{};
  String? path;
  var relative = true;
  void end() {
    if (path case final named? when named.isNotEmpty) {
      found.add(p.normalize(relative ? p.join(folder, named) : named));
    }
    path = null;
    relative = true;
  }

  for (final raw in lines) {
    final line = raw.trim();
    if (line.startsWith('[')) {
      end();
    } else if (line.startsWith('Path=')) {
      path = line.substring('Path='.length).trim();
    } else if (line.startsWith('IsRelative=')) {
      relative = line.substring('IsRelative='.length).trim() != '0';
    }
  }
  end();
  return [
    for (final path in found.toList()..sort())
      if (File(p.join(path, 'places.sqlite')).existsSync())
        BrowserProfile('Firefox', path, BrowserFamily.firefox),
  ];
}
