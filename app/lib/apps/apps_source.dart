import 'dart:io';

import '../search/fuzzy.dart';
import '../search/result.dart';
import '../search/source.dart';

/// An installed app the bar can open.
class AppEntry {
  AppEntry({required this.name, required this.path, this.folder})
    : key = name.toLowerCase();

  final String name;

  /// What to open: a shortcut on Windows.
  final String path;

  /// Where the app sits in the OS's own menu, such as
  /// "Accessories › System Tools". Null at the top level.
  final String? folder;

  /// [name] in lower case, for matching.
  final String key;

  /// What its action list offers, made once rather than per keystroke.
  late final List<OutwardAction> more = _actions(path);

  /// On a Mac the app is its own folder, so showing it is showing where
  /// it is installed; Linux has nothing in common to offer.
  static List<OutwardAction> _actions(String path) {
    if (Platform.isMacOS) return [ShowInFolder(path)];
    // A packaged app's shortcut is not a file and its folder is locked,
    // and Ctrl+Enter, the first action, must not be the way to Settings.
    if (!Platform.isWindows || !path.toLowerCase().endsWith('.lnk')) {
      return const [];
    }
    return [ShowInstallFolder(path), RunAsAdmin(path), _uninstall];
  }

  static const _uninstall = OpenUrl(
    'ms-settings:appsfeatures',
    label: 'Uninstall in Settings',
  );
}

/// Finds the apps installed on this computer.
abstract interface class AppCatalog {
  Future<List<AppEntry>> scan();

  /// The folders a new app turns up in, to be watched for one.
  List<String> get folders;
}

/// Installed apps, matched by name.
class AppsSource implements SearchSource {
  AppsSource(this._catalog);

  final AppCatalog _catalog;
  List<AppEntry> _apps = const [];

  /// How many apps are known.
  int get count => _apps.length;

  /// The file to read each app's icon from.
  Iterable<String> get iconPaths => _apps.map((app) => app.path);

  /// The app a scene means by [name]: the one called exactly that,
  /// or else the best match that has it whole, as "chrome" is in
  /// "Google Chrome".
  AppEntry? find(String name) {
    final wanted = name.trim().toLowerCase();
    if (wanted.isEmpty) return null;
    AppEntry? best;
    var bestScore = _whole - 1;
    for (final app in _apps) {
      if (app.key == wanted) return app;
      final score = fuzzyMatch(wanted, app.key)?.score ?? 0;
      if (score > bestScore) (best, bestScore) = (app, score);
    }
    return best;
  }

  /// The least a match scores when the letters sit together.
  static const _whole = 6000;

  @override
  Future<void> refresh() async {
    _apps = await _catalog.scan();
  }

  @override
  List<SearchResult> search(String query) {
    final typed = query.trim().toLowerCase();
    final results = <SearchResult>[];
    for (final app in _apps) {
      final match = fuzzyMatch(typed, app.key);
      if (match == null) continue;
      results.add(
        SearchResult(
          id: 'app:${app.path.toLowerCase()}',
          title: app.name,
          subtitle: app.folder,
          kind: ResultKind.app,
          action: OpenPath(app.path),
          score: match.score,
          highlights: match.positions,
          iconPath: app.path,
          more: app.more,
        ),
      );
    }
    return results;
  }
}
