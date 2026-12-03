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
}

/// Finds the apps installed on this computer.
abstract interface class AppCatalog {
  Future<List<AppEntry>> scan();
}

/// Installed apps, matched by name.
class AppsSource implements SearchSource {
  AppsSource(this._catalog);

  final AppCatalog _catalog;
  List<AppEntry> _apps = const [];

  /// The file to read each app's icon from.
  Iterable<String> get iconPaths => _apps.map((app) => app.path);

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
        ),
      );
    }
    return results;
  }
}
