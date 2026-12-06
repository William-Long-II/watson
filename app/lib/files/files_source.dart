import 'dart:io';

import '../search/fuzzy.dart';
import '../search/result.dart';
import '../search/source.dart';
import 'folder_watch.dart';

/// A file or folder the bar can open.
class FileEntry {
  FileEntry({required this.name, required this.folder, this.isFolder = false})
    : key = name.toLowerCase();

  final String name;

  /// The folder it is in. Entries beside each other share one string.
  final String folder;
  final bool isFolder;

  /// [name] in lower case, for matching.
  final String key;

  String get path => folder.endsWith(Platform.pathSeparator)
      ? '$folder$name'
      : '$folder${Platform.pathSeparator}$name';
}

/// The most files and folders that are kept. The deepest are the
/// ones left out.
const fileLimit = 100000;

/// Finds what is in the folders the user chose.
abstract interface class FileCatalog {
  Future<List<FileEntry>> scan(List<String> folders);

  /// What is at [paths] now, and in those that are folders, as far as
  /// a [scan] of [folders] would have found them.
  Future<List<FileEntry>> look(List<String> paths, List<String> folders);

  /// What the last [scan] of these same [folders] found, kept from
  /// when Watson last ran. Null when nothing was kept for them.
  Future<List<FileEntry>?> recall(List<String> folders);

  /// Throws away what is kept for [recall].
  void forget();
}

/// Files and folders, matched by name. Under an app that matches as
/// well, and only on letters typed together; `f words` lists files
/// alone and matches more loosely.
class FilesSource implements SearchSource {
  FilesSource(this._catalog, {this.home});

  /// Settings may change it while the files stay known.
  String keyword = 'f';

  /// The most rows files take among other results.
  static const shown = 20;

  /// The most rows under [keyword].
  static const listed = 50;

  /// Taken off a match score, so a file sits under an app that matched
  /// in the same way.
  static const _behindApps = 3000;

  /// Files of these kinds each have a picture of their own, so one
  /// cannot stand for the rest.
  static const _ownIcon = {'exe', 'ico', 'cur', 'ani', 'url', 'scr', 'msi'};

  final FileCatalog _catalog;

  /// The user's own folder, left off the front of what a row says.
  final String? home;

  List<FileEntry> _files = const [];
  Map<String, String> _icons = const {};
  Object? _latest;

  /// How many files and folders are known.
  int get count => _files.length;

  /// One file of each kind, whose icons are the ones rows show.
  Iterable<String> get iconPaths => _icons.values;

  /// Filled by [scan] instead, which the bar runs on its own so that
  /// apps need not wait for a walk of the disk.
  @override
  Future<void> refresh() async {}

  /// Whether there were more than are kept.
  bool get full => _files.length >= fileLimit;

  /// Replaces what is known with what is in [folders] now.
  Future<void> scan(List<String> folders) async {
    final mine = _latest = Object();
    if (folders.isEmpty) _catalog.forget();
    final found = folders.isEmpty
        ? const <FileEntry>[]
        : await _catalog.scan(folders);
    // A scan started since, for other folders, has the say.
    if (!identical(mine, _latest)) return;
    _know(found);
  }

  /// Until the first [scan] is back, knows what the last one of
  /// [folders] found before Watson was closed.
  Future<void> recall(List<String> folders) async {
    if (_latest != null || folders.isEmpty) return;
    final found = await _catalog.recall(folders);
    if (found != null && _latest == null) _know(found);
  }

  void _know(List<FileEntry> found) {
    final icons = <String, String>{};
    for (final file in found) {
      final kind = _kind(file);
      if (kind != null) icons.putIfAbsent(kind, () => file.path);
    }
    _files = found;
    _icons = icons;
  }

  /// Takes in what [events] say came and went under [folders], without
  /// a look through all of them.
  Future<void> change(List<FolderEvent> events, List<String> folders) async {
    final mine = _latest;
    final separator = Platform.pathSeparator;
    final gone = {for (final event in events) event.path.toLowerCase()};
    final come = {
      for (final event in events)
        if (event.created) event.path,
    };
    final found = come.isEmpty
        ? const <FileEntry>[]
        : await _catalog.look(come.toList(), folders);
    // A scan started since knows better.
    if (!identical(mine, _latest)) return;

    String pathOf(String folder, String key) =>
        folder.endsWith(separator) ? '$folder$key' : '$folder$separator$key';
    // Entries beside each other share a folder, asked about once.
    final asked = <String, (String, bool)>{};
    final kept = <FileEntry>[];
    for (final file in _files) {
      var answer = asked[file.folder];
      if (answer == null) {
        final lower = file.folder.toLowerCase();
        answer = asked[file.folder] = (lower, _within(lower, gone));
      }
      final (folder, lost) = answer;
      if (!lost && !gone.contains(pathOf(folder, file.key))) kept.add(file);
    }
    final icons = {..._icons};
    final added = <String>{};
    for (final file in found) {
      if (kept.length >= fileLimit) break;
      if (!added.add(pathOf(file.folder.toLowerCase(), file.key))) continue;
      kept.add(file);
      final kind = _kind(file);
      if (kind != null) icons.putIfAbsent(kind, () => file.path);
    }
    _files = kept;
    _icons = icons;
  }

  /// Whether [folder], or a folder it is in, is one of [paths].
  static bool _within(String folder, Set<String> paths) {
    final separator = Platform.pathSeparator;
    var at = folder;
    while (true) {
      if (paths.contains(at)) return true;
      final slash = at.lastIndexOf(separator);
      if (slash <= 0) return false;
      at = at.substring(0, slash);
    }
  }

  /// What tells files with the same icon apart, or null when the file
  /// has an icon of its own.
  static String? _kind(FileEntry file) {
    if (file.isFolder) return '/';
    final dot = file.key.lastIndexOf('.');
    if (dot <= 0) return '';
    final extension = file.key.substring(dot + 1);
    return _ownIcon.contains(extension) ? null : extension;
  }

  static final _spaces = RegExp(r'\s+');

  @override
  List<SearchResult> search(String query) {
    final typed = query.trimLeft().toLowerCase();
    if (typed.startsWith('$keyword ')) {
      final wanted = typed.substring(keyword.length).trim();
      final results = _find(wanted.split(_spaces), listed, listing: true);
      if (results.isEmpty) {
        // Say so, or the keyword looks as if it did nothing.
        results.add(
          SearchResult(
            id: 'file:none',
            title: 'No file is called “$wanted”',
            subtitle: _files.isEmpty ? 'Choose folders in Settings' : null,
            kind: ResultKind.file,
            action: const NoAction(),
            score: 0,
            remembered: false,
            exclusive: true,
          ),
        );
      }
      return results;
    }
    // One letter is in nearly every name.
    final words = typed.trim();
    if (words.length < 2) return const [];
    return _find(words.split(_spaces), shown, listing: false);
  }

  List<SearchResult> _find(
    List<String> words,
    int limit, {
    required bool listing,
  }) {
    final hits = <(FileEntry, FuzzyMatch)>[];
    for (final file in _files) {
      final match = _match(words, file.key, scattered: listing);
      if (match != null) hits.add((file, match));
    }
    hits.sort((a, b) {
      final byScore = b.$2.score.compareTo(a.$2.score);
      return byScore != 0 ? byScore : a.$1.key.compareTo(b.$1.key);
    });
    return [
      for (final (file, match) in hits.take(limit))
        SearchResult(
          id: 'file:${file.path.toLowerCase()}',
          title: file.name,
          subtitle: _where(file.folder),
          kind: ResultKind.file,
          action: OpenPath(file.path),
          score: listing ? match.score : match.score - _behindApps,
          highlights: match.positions,
          iconPath: _icons[_kind(file)],
          exclusive: listing,
        ),
    ];
  }

  /// Every word must be in [key]. One word alone may also match as
  /// [scattered] letters.
  static FuzzyMatch? _match(
    List<String> words,
    String key, {
    required bool scattered,
  }) {
    if (words.length == 1) {
      if (!scattered && !key.contains(words.single)) return null;
      return fuzzyMatch(words.single, key);
    }
    final positions = <int>{};
    for (final word in words) {
      final at = key.indexOf(word);
      if (at < 0) return null;
      for (var i = 0; i < word.length; i++) {
        positions.add(at + i);
      }
    }
    // Ranked by how the first word sits in the name.
    final first = fuzzyMatch(words.first, key)!;
    return FuzzyMatch(first.score, positions.toList()..sort());
  }

  String _where(String folder) {
    final home = this.home;
    if (home == null || home.isEmpty) return folder;
    if (folder.length == home.length) return folder;
    final under = folder.toLowerCase().startsWith(home.toLowerCase());
    return under && folder[home.length] == Platform.pathSeparator
        ? folder.substring(home.length + 1)
        : folder;
  }
}
