import 'dart:io';

import '../search/fuzzy.dart';
import '../search/result.dart';
import '../search/source.dart';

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

/// Finds what is in the folders the user chose.
abstract interface class FileCatalog {
  Future<List<FileEntry>> scan(List<String> folders);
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

  /// Replaces what is known with what is in [folders] now.
  Future<void> scan(List<String> folders) async {
    final mine = _latest = Object();
    final found = folders.isEmpty
        ? const <FileEntry>[]
        : await _catalog.scan(folders);
    // A scan started since, for other folders, has the say.
    if (!identical(mine, _latest)) return;
    final icons = <String, String>{};
    for (final file in found) {
      final kind = _kind(file);
      if (kind != null) icons.putIfAbsent(kind, () => file.path);
    }
    _files = found;
    _icons = icons;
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
