import 'dart:isolate';

import '../search/fuzzy.dart';
import '../search/result.dart';
import '../search/shorten.dart';
import '../search/source.dart';
import 'browser_pages.dart';
import 'browser_profiles.dart';

/// Reads one file of a profile; see [readBrowserFile].
typedef BrowserFileReader = Future<PagesRead?> Function(
  BrowserFamily family,
  String file, {
  required bool bookmarks,
  required bool history,
});

/// Bookmarks and history of the browsers on this computer, read from
/// their files. Bookmarks are found among apps and files; history is
/// listed under [keyword], as `h github`. The files are read by
/// [read], not [refresh], so that launch need not wait for them.
class BrowsersSource implements SearchSource {
  /// [_profiles] finds the profiles afresh each time it is called.
  BrowsersSource(
    this._profiles, {
    BrowserFileReader? read,
    DateTime? Function(String file)? changed,
  }) : _read = read ?? _readApart,
       _changed = changed ?? lastChanged;

  final List<BrowserProfile> Function() _profiles;
  final BrowserFileReader _read;
  final DateTime? Function(String file) _changed;

  /// Settings may change these while what was read stays known.
  String keyword = 'h';
  bool bookmarks = true;
  bool history = true;

  /// The most bookmark rows among other results.
  static const shown = 6;

  /// The most rows under [keyword].
  static const listed = 50;

  /// The most visits kept across every profile.
  static const _kept = 5000;

  /// Taken off a match score, so a bookmark sits under the app that
  /// would start another.
  static const _behindApps = 2000;

  /// The list under [keyword].
  static const _listScore = 12000;

  List<BrowserPage> _bookmarks = const [];
  List<BrowserPage> _history = const [];

  /// What each file gave when it last changed at the time with it,
  /// and what was asked of it.
  final _reads = <String, ({DateTime changed, PagesRead pages})>{};
  ({bool bookmarks, bool history})? _readFor;

  /// What the read under way was asked for.
  ({bool bookmarks, bool history})? _reading;
  Object? _latest;

  /// How many bookmarks and visits are known.
  int get bookmarkCount => _bookmarks.length;
  int get historyCount => _history.length;

  /// Whether [read] has run, or is under way, since what is to be read
  /// last changed in Settings.
  bool get readAsAsked =>
      (_reading ?? _readFor) == (bookmarks: bookmarks, history: history);

  static Future<PagesRead?> _readApart(
    BrowserFamily family,
    String file, {
    required bool bookmarks,
    required bool history,
  }) => Isolate.run(
    () => readBrowserFile(family, file, bookmarks: bookmarks, history: history),
  );

  /// Nothing: the files are read by [read], after the apps are shown.
  @override
  Future<void> refresh() async {}

  /// Reads the files that changed since they were last read; the rest
  /// keep what they gave. A file that cannot be read keeps what it
  /// gave before, and is tried again next time.
  Future<void> read() async {
    final mine = _latest = Object();
    final asked = (bookmarks: bookmarks, history: history);
    if (asked != _readFor) _reads.clear();
    if (!bookmarks && !history) {
      _bookmarks = const [];
      _history = const [];
      _readFor = asked;
      _reading = null;
      return;
    }
    _reading = asked;
    final files = <(BrowserFamily, String)>{
      for (final profile in _profiles()) ...[
        if (bookmarks) (profile.family, profile.bookmarksFile),
        if (history) (profile.family, profile.historyFile),
      ],
    };
    final reads = <String, ({DateTime changed, PagesRead pages})>{};
    for (final (family, file) in files) {
      final DateTime? changed;
      try {
        changed = _changed(file);
      } on Exception {
        continue;
      }
      if (changed == null) continue;
      final known = _reads[file];
      if (known != null && known.changed == changed) {
        reads[file] = known;
        continue;
      }
      final pages = await _read(
        family,
        file,
        bookmarks: bookmarks,
        history: history,
      );
      if (!identical(mine, _latest)) return;
      if (pages != null) {
        reads[file] = (changed: changed, pages: pages);
      } else if (known != null) {
        // Kept with the time it was read at, so it is read again.
        reads[file] = known;
      }
    }
    if (!identical(mine, _latest)) return;
    _reads
      ..clear()
      ..addAll(reads);
    _readFor = asked;
    _reading = null;

    final seen = <String>{};
    _bookmarks = [
      for (final read in reads.values)
        for (final page in read.pages.bookmarks)
          if (seen.add(page.url)) page,
    ];
    final visits = [for (final read in reads.values) ...read.pages.history]
      ..sort((a, b) => _time(b).compareTo(_time(a)));
    seen.clear();
    _history = [
      for (final page in visits)
        if (seen.add(page.url)) page,
    ];
    if (_history.length > _kept) _history = _history.sublist(0, _kept);
  }

  static final _epoch = DateTime.fromMillisecondsSinceEpoch(0);
  static DateTime _time(BrowserPage page) => page.visited ?? _epoch;

  static final _spaces = RegExp(r'\s+');

  @override
  List<SearchResult> search(String query) {
    final typed = query.trimLeft().toLowerCase();
    if (history && typed.startsWith('$keyword ')) {
      final wanted = typed.substring(keyword.length).trim();
      return _list(wanted.isEmpty ? const [] : wanted.split(_spaces), wanted);
    }
    if (!bookmarks) return const [];
    final words = typed.trim();
    // One letter is in nearly every title.
    if (words.length < 2) return const [];
    final results = <SearchResult>[];
    for (final page in _bookmarks) {
      final match = _match(words, page);
      if (match == null) continue;
      results.add(_bookmark(page, match.score - _behindApps, match.positions));
    }
    results.sort((a, b) => b.score.compareTo(a.score));
    return results.length > shown ? results.sublist(0, shown) : results;
  }

  /// [typed] together in the title, or failing that in the address,
  /// which lights up nothing in the title.
  static FuzzyMatch? _match(String typed, BrowserPage page) {
    final title = page.title.toLowerCase();
    if (title.contains(typed)) return fuzzyMatch(typed, title);
    final address = _shown(page.url).toLowerCase();
    if (!address.contains(typed)) return null;
    return FuzzyMatch(fuzzyMatch(typed, address)!.score - 1, const []);
  }

  List<SearchResult> _list(List<String> words, String wanted) {
    final results = <SearchResult>[];
    for (final page in _history) {
      final lit = _lit(words, page);
      if (lit == null) continue;
      results.add(_visit(page, _listScore - results.length, lit));
      if (results.length == listed) break;
    }
    if (results.isEmpty) {
      // Say so, or the keyword looks as if it did nothing.
      results.add(
        SearchResult(
          id: 'history:none',
          title: wanted.isEmpty
              ? 'No browser history was found'
              : 'No page in your history has “$wanted”',
          kind: ResultKind.history,
          action: const NoAction(),
          score: _listScore,
          remembered: false,
          exclusive: true,
        ),
      );
    }
    return results;
  }

  /// Where [words] are in the page's title, when each is in it or in
  /// its address; null when one is in neither.
  static List<int>? _lit(List<String> words, BrowserPage page) {
    final title = page.title.toLowerCase();
    final address = page.url.toLowerCase();
    final positions = <int>{};
    for (final word in words) {
      final at = title.indexOf(word);
      if (at < 0) {
        if (!address.contains(word)) return null;
        continue;
      }
      for (var i = 0; i < word.length; i++) {
        positions.add(at + i);
      }
    }
    return positions.toList()..sort();
  }

  static final _scheme = RegExp(r'^[a-z]+://(www\.)?', caseSensitive: false);

  /// The address as it is read: without `https://` or `www.`.
  static String _shown(String url) => url.replaceFirst(_scheme, '');

  static List<OutwardAction> _more(BrowserPage page) => [
    CopyText(page.url, label: 'Copy address'),
  ];

  SearchResult _bookmark(BrowserPage page, int score, List<int> highlights) {
    return SearchResult(
      id: 'bookmark:${page.url}',
      title: page.title,
      subtitle: shorten(_shown(page.url), 120),
      kind: ResultKind.bookmark,
      action: OpenUrl(page.url, label: 'Open'),
      score: score,
      highlights: highlights,
      more: _more(page),
    );
  }

  SearchResult _visit(BrowserPage page, int score, List<int> highlights) {
    return SearchResult(
      id: 'history:${page.url}',
      title: page.title,
      subtitle: shorten(_shown(page.url), 120),
      kind: ResultKind.history,
      action: OpenUrl(page.url, label: 'Open'),
      score: score,
      highlights: highlights,
      // Listed by when they were visited, not how often opened here.
      remembered: false,
      exclusive: true,
      more: _more(page),
    );
  }
}
