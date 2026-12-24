import 'dart:io';

import '../search/fuzzy.dart';
import '../search/result.dart';
import '../search/source.dart';
import 'folder_watch.dart';
import 'recent_files.dart';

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

/// Finds files by name across the disk, from an index another app
/// keeps, in place of the walk while it is there.
abstract interface class FileFinder {
  /// What the user knows it as, such as `Everything`.
  String get name;

  /// Where it finds files, as Settings says it: `on every disk`.
  String get reach;

  /// Whether it can be asked now; quick enough for each keystroke.
  bool get ready;

  /// Up to [limit] files and folders whose names hold every one of
  /// [words], or null when it cannot be asked after all; only files that
  /// end in one of [kinds] when there are any, only folders if [folders].
  Future<List<FileEntry>?> find(
    List<String> words,
    int limit, {
    Set<String> kinds = const {},
    bool folders = false,
  });
}

/// Files and folders, matched by name. Under an app that matches as
/// well, and only on letters typed together; `f words` lists files
/// alone and matches more loosely.
class FilesSource implements SearchSource {
  FilesSource(
    this._catalog, {
    this.home,
    this.inOneGo = 20000,
    this.finder,
    this.recents,
    this.freshFor = const Duration(seconds: 10),
  });

  /// What [keyword] with nothing after it lists.
  final RecentFiles? recents;
  List<FileEntry>? _recent;

  /// Since [_recent] was read.
  final _recentAge = Stopwatch();

  /// How long an answer read elsewhere, the files opened lately or
  /// what [finder] found, stands; it is shown as it was after that,
  /// and asked again.
  final Duration freshFor;

  /// Whether the answer [age] has timed is older than [freshFor], or
  /// there is none yet.
  bool _stale(Stopwatch age) => !age.isRunning || age.elapsed > freshFor;

  /// Asked beside the walk while it is [FileFinder.ready].
  final FileFinder? finder;

  /// How many [finder] is asked for, to rank here as the walk's are.
  static const _askFor = 300;

  /// Whether [finder] had a part in [_answered].
  bool _byFinder = false;

  /// Since [_answered] was found; the files [finder] knows change
  /// without the walk's list changing.
  final _answerAge = Stopwatch();

  /// Whether [finder] is asked now: it is there and has not just failed.
  bool get finding =>
      !(_sinceFailed.isRunning && _sinceFailed.elapsed < _retryAfter) &&
      (finder?.ready ?? false);

  /// Since [finder] last failed to answer, as one still reading its
  /// index does; the walk answers for a while after.
  final _sinceFailed = Stopwatch();
  static const _retryAfter = Duration(minutes: 1);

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
  Map<String, String> _icons = {};

  /// What is in each folder, by [_folderKey]; made when a folder is
  /// first walked into, and again after the files change.
  Map<String, List<FileEntry>>? _byFolder;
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
    _answered = null;
    _byFolder = null;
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
    _answered = null;
    _byFolder = null;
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

  /// Whether [typed] starts as a path does: at the top of a disk or
  /// share, or at home.
  static bool _isPath(String typed) =>
      typed.startsWith(Platform.pathSeparator) ||
      typed.startsWith('~') ||
      typed.startsWith('.${Platform.pathSeparator}') ||
      typed.startsWith('..${Platform.pathSeparator}') ||
      RegExp('^[a-z]:').hasMatch(typed);

  /// As many as this are looked through in one go, at once: a
  /// millisecond or two. More are looked through [_atATime], with the
  /// window given a turn in between, and [search] answers when asked
  /// again after [answer].
  final int inOneGo;
  static const _atATime = 4000;

  /// What is being looked for, until [answer] has looked.
  _Sought? _wanted;

  /// What the last [answer] looked for and found.
  _Sought? _answered;
  List<FileEntry> _found = const [];
  Object? _looking;

  /// Whether [search] gave less than there is to find, and [answer]
  /// would find the rest.
  bool get waiting => _wanted != null;

  @override
  List<SearchResult> search(String query) {
    final typed = query.trimLeft().toLowerCase();
    final _Sought sought;
    if (typed.startsWith('$keyword ')) {
      final wanted = typed.substring(keyword.length).trim();
      final separator = Platform.pathSeparator;
      // After a name, not a path, a separator asks for folders alone.
      final folders = wanted.endsWith(separator) && !_isPath(wanted);
      if (wanted.contains(separator) && !folders) {
        // As typed, for folders whose names differ only in case.
        return _walk(query.trimLeft().substring(keyword.length).trim());
      }
      sought = _Sought.typed(
        folders ? wanted.substring(0, wanted.length - 1).trim() : wanted,
        folders: folders,
      );
    } else {
      // One letter is in nearly every name.
      final words = typed.trim();
      if (words.length < 2) {
        _wanted = null;
        return const [];
      }
      sought = _Sought(words, words.split(_spaces), shown, listing: false);
    }

    if (sought.anything && recents != null) return _recentRows(sought);

    final asking = finding;
    if (asking != _byFinder) {
      // What the other way found is no answer for this one.
      _byFinder = asking;
      _answered = null;
    }

    final List<SearchResult> results;
    var looked = true;
    var again = false;
    if (!asking && _files.length <= inOneGo) {
      final best = _Best(sought.limit);
      _look(best, _files, 0, _files.length, sought);
      results = _rows(best.hits, sought);
    } else if (sought == _answered) {
      results = _rows(_matched(_found, sought), sought);
      // What it knows may have changed since: shown as it was, and
      // asked again.
      again = asking && _stale(_answerAge);
    } else {
      // Until the whole list has been looked through: what the last
      // look found that these words also fit, which is all there is of
      // it when a letter was only added.
      looked = false;
      final narrowed =
          _answered != null &&
          _answered!.listing == sought.listing &&
          _answered!.filters == sought.filters &&
          sought.text.startsWith(_answered!.text);
      results = _rows(
        _matched([if (narrowed) ..._found, ..._walked(sought)], sought),
        sought,
      );
    }
    _wanted = looked && !again ? null : sought;
    if (sought.listing && results.isEmpty) {
      results.add(
        _none(
          looked
              ? 'No file is called “${sought.text}”'
              : asking
              ? 'Asking ${finder!.name}…'
              : 'Looking through $count files…',
          _files.isEmpty && !asking ? 'Choose folders in Settings' : null,
        ),
      );
    }
    return results;
  }

  /// The files opened lately, as last read; [answer] reads them again.
  List<SearchResult> _recentRows(_Sought sought) {
    final recent = _recent;
    _wanted = _stale(_recentAge) ? sought : null;
    final results = _rows([
      for (final (i, file) in (recent ?? const <FileEntry>[]).indexed)
        (file, FuzzyMatch(recent!.length - i, const [])),
    ], sought);
    if (results.isEmpty) {
      results.add(
        _none(
          recent == null
              ? 'Looking for files opened lately…'
              : 'No file opened lately',
          'Type a name to find one',
        ),
      );
    }
    return results;
  }

  /// What is in the folder [wanted] names up to its last separator,
  /// that the words after it fit; all of it when there are none.
  List<SearchResult> _walk(String wanted) {
    _wanted = null;
    final cut = wanted.lastIndexOf(Platform.pathSeparator);
    final rest = wanted.substring(cut + 1).trim().toLowerCase();
    final sought = _Sought(rest, rest.split(_spaces), listed, listing: true);
    final inside =
        (_byFolder ??= _folders())[_folderKey(wanted.substring(0, cut + 1))] ??
        const [];
    final best = _Best(listed);
    if (rest.isEmpty) {
      for (final file in inside) {
        best.add(file, const FuzzyMatch(0, []));
      }
    } else {
      _look(best, inside, 0, inside.length, sought);
    }
    final results = _rows(best.hits, sought);
    if (results.isEmpty) {
      results.add(
        _none(
          rest.isEmpty
              ? 'No file known in this folder'
              : 'No file here is called “$rest”',
          'Only the folders chosen in Settings are known',
        ),
      );
    }
    return results;
  }

  /// Said in place of rows, or the keyword looks as if it did nothing.
  static SearchResult _none(String title, String? subtitle) => SearchResult(
    id: 'file:none',
    title: title,
    subtitle: subtitle,
    kind: ResultKind.file,
    action: const NoAction(),
    score: 0,
    remembered: false,
    exclusive: true,
  );

  Map<String, List<FileEntry>> _folders() {
    final byFolder = <String, List<FileEntry>>{};
    // Entries beside each other share one folder string.
    String? folder;
    var inside = <FileEntry>[];
    for (final file in _files) {
      if (!identical(file.folder, folder)) {
        folder = file.folder;
        inside = byFolder.putIfAbsent(_folderKey(folder), () => []);
      }
      inside.add(file);
    }
    return byFolder;
  }

  /// [path] without a separator at its end unless it is all there is,
  /// and in lower case where names do not differ by case alone.
  static String _folderKey(String path) {
    final separator = Platform.pathSeparator;
    var key = Platform.isLinux ? path : path.toLowerCase();
    while (key.length > 1 && key.endsWith(separator)) {
      key = key.substring(0, key.length - 1);
    }
    return key;
  }

  /// Looks through the whole of a long list for what [search] was last
  /// asked, a part at a time. True when it is done and [search] will
  /// now answer in full; false when other words were asked for, or the
  /// list changed, before it was.
  Future<bool> answer() async {
    final sought = _wanted;
    if (sought == null) return false;
    final mine = _looking = Object();
    final recents = this.recents;
    if (sought.anything && recents != null) {
      final recent = await recents.recent(listed);
      if (!identical(mine, _looking)) return false;
      // Not read this time: what was read before stands.
      _recent = recent ?? _recent ?? const [];
      _recentAge
        ..reset()
        ..start();
      _learnIcons(_recent!);
      if (_wanted == sought) _wanted = null;
      return true;
    }
    final best = _Best(sought.limit);
    final finder = this.finder;
    if (_byFinder && finder != null) {
      final found = await finder.find(
        sought.words,
        _askFor,
        kinds: sought.kinds,
        folders: sought.folders,
      );
      if (!identical(mine, _looking)) return false;
      if (found != null) {
        // The walk is looked through too, for folders it does not know.
        _look(best, found, 0, found.length, sought);
      } else {
        // Gone, or not answering, since it was ready: the walk answers.
        _byFinder = false;
        _sinceFailed
          ..reset()
          ..start();
      }
    }
    final files = _files;
    for (var from = 0; from < files.length; from += _atATime) {
      final to = from + _atATime < files.length
          ? from + _atATime
          : files.length;
      _look(best, files, from, to, sought);
      // Keys and frames waiting are seen to before the next part.
      await Future<void>.delayed(Duration.zero);
      if (!identical(mine, _looking) || !identical(files, _files)) {
        return false;
      }
    }
    return _answer(sought, best.hits);
  }

  /// What the walk knows that [sought] fits, shown beside what [finder]
  /// found until it answers: a short list only, looked through at once.
  List<FileEntry> _walked(_Sought sought) {
    if (!_byFinder || _files.length > inOneGo) return const [];
    return [for (final (file, _) in _matched(_files, sought)) file];
  }

  bool _answer(_Sought sought, List<(FileEntry, FuzzyMatch)> hits) {
    _answered = sought;
    _answerAge
      ..reset()
      ..start();
    _found = [for (final (file, _) in hits) file];
    _learnIcons(_found);
    if (_wanted == sought) _wanted = null;
    return true;
  }

  /// The first file of each kind [files] has gives that kind's icon.
  void _learnIcons(List<FileEntry> files) {
    for (final file in files) {
      final kind = _kind(file);
      if (kind != null) _icons.putIfAbsent(kind, () => file.path);
    }
  }

  static void _look(
    _Best best,
    List<FileEntry> files,
    int from,
    int to,
    _Sought sought,
  ) {
    for (var i = from; i < to; i++) {
      final file = files[i];
      if (!sought.fits(file)) continue;
      final match = _match(sought.words, file.key, scattered: sought.listing);
      if (match != null) best.add(file, match);
    }
  }

  /// [path] as it is compared with another: Linux keeps names that
  /// differ only in case apart.
  static String _samePath(String path) =>
      Platform.isLinux ? path : path.toLowerCase();

  /// Those of [files] that [sought] fits, best first, each path once.
  static List<(FileEntry, FuzzyMatch)> _matched(
    List<FileEntry> files,
    _Sought sought,
  ) {
    final best = _Best(sought.limit);
    _look(best, files, 0, files.length, sought);
    return best.hits;
  }

  List<SearchResult> _rows(List<(FileEntry, FuzzyMatch)> hits, _Sought sought) {
    return [
      for (final (file, match) in hits)
        SearchResult(
          id: 'file:${file.path.toLowerCase()}',
          title: file.name,
          subtitle: _where(file.folder),
          kind: ResultKind.file,
          action: OpenPath(file.path),
          score: sought.listing ? match.score : match.score - _behindApps,
          highlights: match.positions,
          iconPath: _icons[_kind(file)],
          exclusive: sought.listing,
          more: _more(file),
          completion: file.isFolder ? _into(file.path) : null,
        ),
    ];
  }

  /// The query that lists what is in [folder].
  String _into(String folder) {
    final separator = Platform.pathSeparator;
    return folder.endsWith(separator)
        ? '$keyword $folder'
        : '$keyword $folder$separator';
  }

  /// Linux has no one way to ask which app should open a file.
  static List<OutwardAction> _more(FileEntry file) => [
    ShowInFolder(file.path),
    if (!Platform.isLinux) OpenWith(file.path),
    CopyText(file.path, label: 'Copy path'),
    CopyFiles([file.path], label: file.isFolder ? 'Copy folder' : 'Copy file'),
    ShowProperties(file.path),
    TrashPath(file.path),
  ];

  /// Every word must be in [key]. One word alone may also match as
  /// [scattered] letters.
  static FuzzyMatch? _match(
    List<String> words,
    String key, {
    required bool scattered,
  }) {
    // Only a kind was asked for, such as `.pdf`.
    if (words.isEmpty) return const FuzzyMatch(0, []);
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

/// What a search of the files is for.
class _Sought {
  _Sought(
    this.text,
    this.words,
    this.limit, {
    required this.listing,
    this.kinds = const {},
    this.folders = false,
  });

  /// What follows the keyword: words, and `.pdf` or `folder:` for the
  /// kind of thing wanted.
  factory _Sought.typed(String text, {bool folders = false}) {
    final words = <String>[];
    final kinds = <String>{};
    for (final word in text.split(_spaces)) {
      if (word.isEmpty) continue;
      if (_kind.hasMatch(word)) {
        kinds.add(word.substring(1));
      } else if (word == 'folder:') {
        folders = true;
      } else {
        words.add(word);
      }
    }
    final anything = words.isEmpty && kinds.isEmpty && !folders;
    return _Sought(
      // As before for words alone, so `f` with nothing more lists all.
      text,
      anything ? [''] : words,
      FilesSource.listed,
      listing: true,
      kinds: kinds,
      folders: folders,
    );
  }

  static final _spaces = RegExp(r'\s+');
  static final _kind = RegExp(r'^\.[a-z0-9]{1,10}$');

  /// Without their dots: `pdf`, `docx`.
  final Set<String> kinds;
  final bool folders;

  /// What [fits] asks, to compare: what was found for other filters is
  /// no start for these, as `.p` is none for `.pdf`.
  String get filters => '${(kinds.toList()..sort()).join(' ')}|$folders';

  bool fits(FileEntry file) {
    if (folders && !file.isFolder) return false;
    if (kinds.isEmpty) return true;
    // A name that is all dot and kind, as `.gitignore` or `.git` is.
    if (file.key.startsWith('.') && kinds.contains(file.key.substring(1))) {
      return true;
    }
    if (file.isFolder) return false;
    final dot = file.key.lastIndexOf('.');
    return dot > 0 && kinds.contains(file.key.substring(dot + 1));
  }

  /// The words as typed, without the keyword.
  final String text;
  final List<String> words;

  /// The most rows wanted.
  final int limit;

  /// Whether files alone are listed, and matched more loosely.
  final bool listing;

  /// Whether nothing was typed after the keyword.
  bool get anything =>
      listing && words.length == 1 && words.first.isEmpty && !folders;

  @override
  bool operator ==(Object other) =>
      other is _Sought &&
      other.text == text &&
      other.listing == listing &&
      other.folders == folders;

  @override
  int get hashCode => Object.hash(text, listing, folders);
}

/// Keeps the best few of the matches it is given, best first: by
/// score, and by name where scores are level. The same file found
/// twice, by the finder and the walk, is kept once.
class _Best {
  _Best(this.limit);

  final int limit;
  final hits = <(FileEntry, FuzzyMatch)>[];

  /// The paths kept so far, as [FilesSource._samePath] gives them. Two
  /// copies of a file have the same key and score, so one turned away
  /// as too low means the other is too: only those let in are noted.
  final _seen = <String>{};

  static bool _before((FileEntry, FuzzyMatch) a, (FileEntry, FuzzyMatch) b) {
    final byScore = a.$2.score.compareTo(b.$2.score);
    return byScore != 0 ? byScore > 0 : a.$1.key.compareTo(b.$1.key) < 0;
  }

  void add(FileEntry file, FuzzyMatch match) {
    final hit = (file, match);
    if (hits.length == limit && !_before(hit, hits.last)) return;
    if (!_seen.add(FilesSource._samePath(file.path))) return;
    var at = hits.length;
    while (at > 0 && _before(hit, hits[at - 1])) {
      at--;
    }
    hits.insert(at, hit);
    if (hits.length > limit) hits.removeLast();
  }
}
