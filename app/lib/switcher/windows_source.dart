import '../platform/platform.dart';
import '../search/fuzzy.dart';
import '../search/result.dart';
import '../search/source.dart';

/// Open windows and browser tabs, matched by title. `w` and a space
/// lists them all, most recently used first; `w words` those whose
/// title or app has the words.
class WindowsSource implements SearchSource {
  WindowsSource(this._switcher, {int Function()? screens})
    : _screens = screens ?? (() => 0);

  /// How many screens there are; 0 when that is not known.
  final int Function() _screens;

  /// Settings may change it while the windows stay known.
  String keyword = 'w';

  /// The most rows of each kind among other results.
  static const shown = 6;

  /// Taken off a match score, so a window sits under the app that would
  /// start another, and a tab under a window.
  static const _behindApps = 2000;
  static const _behindWindows = 500;

  /// The list under [keyword]: windows, then tabs.
  static const _listScore = 12000;
  static const _tabListScore = 11000;

  /// Parts of a program's file name that mean it is a browser this can
  /// read the tabs of. On a Mac the name is the app's, such as
  /// `Microsoft Edge.app`.
  static const _browsers = [
    'chrome',
    'chromium',
    'msedge',
    'microsoft edge',
    'safari',
    'brave',
    'firefox',
    'vivaldi',
    'opera',
  ];

  final WindowSwitcher _switcher;
  List<OpenWindow> _windows = const [];
  List<BrowserTab> _tabs = const [];
  Object? _latest;

  /// The windows open when the bar last looked; none if it has not.
  List<OpenWindow> get known => _windows;

  /// The programs whose icons the rows show.
  Iterable<String> get iconPaths => {
    for (final window in _windows)
      if (window.path.isNotEmpty) window.path,
  };

  /// Filled by [look] instead: what is open is asked as the bar opens,
  /// not when the apps are listed.
  @override
  Future<void> refresh() async {}

  /// Replaces what is known with what is open now. The windows are
  /// known first; reading [tabs] takes longer. True when what is open
  /// was taken, false when a later look or [forget] came first.
  Future<bool> look({required bool tabs}) async {
    final mine = _latest = Object();
    final windows = await _switcher.windows();
    if (!identical(mine, _latest)) return false;
    _windows = windows;
    final open = {for (final window in windows) window.id: window};
    _tabs = [
      if (tabs)
        for (final tab in _tabs)
          if (open.containsKey(tab.window.id)) tab,
    ];
    if (!tabs) return true;
    final browsers = [
      for (final window in windows)
        if (isBrowser(window.path)) window,
    ];
    if (browsers.isEmpty) return true;
    final found = await _switcher.tabs(browsers);
    if (identical(mine, _latest)) _tabs = found;
    return true;
  }

  /// Nothing is open as far as the bar knows.
  void forget() {
    _latest = Object();
    _windows = const [];
    _tabs = const [];
  }

  /// Browsers whose tabs are not read, known only by their whole file
  /// name less `.exe`, `.app` or `-bin` (as some Linux packages start
  /// them), and Linux's ` (deleted)` once a running one is updated: a
  /// part would match other programs.
  static const _otherBrowsers = {
    'arc',
    'zen',
    'librewolf',
    'waterfox',
    'floorp',
  };

  /// The last part of [path], however this OS divides one, in lower case.
  static String _fileName(String path) =>
      path.split(RegExp(r'[\\/]')).last.toLowerCase();

  /// Whether [path] is the program of a browser whose tabs can be read.
  static bool isBrowser(String path) => _browsers.any(_fileName(path).contains);

  /// Whether [path] is the program of a browser Watson knows by name but
  /// does not read the tabs of.
  static bool isOtherBrowser(String path) => _otherBrowsers.contains(
    _fileName(path)
        .replaceFirst(RegExp(r'(\.exe|\.app|(-bin)?( \(deleted\))?)$'), ''),
  );

  static final _spaces = RegExp(r'\s+');

  @override
  List<SearchResult> search(String query) {
    final typed = query.trimLeft().toLowerCase();
    if (typed.startsWith('$keyword ')) {
      final wanted = typed.substring(keyword.length).trim();
      return _list(wanted.isEmpty ? const [] : wanted.split(_spaces), wanted);
    }
    final words = typed.trim();
    // One letter is in nearly every title.
    if (words.length < 2) return const [];

    final windows = <SearchResult>[];
    for (final window in _windows) {
      final match = _match(words, window.title, window.program);
      if (match == null) continue;
      windows.add(_window(window, match.score - _behindApps, match.positions));
    }
    final tabs = <SearchResult>[];
    for (final tab in _tabs) {
      final match = _match(words, tab.title, null);
      if (match == null) continue;
      tabs.add(
        _tab(tab, match.score - _behindApps - _behindWindows, match.positions),
      );
    }
    return [..._best(windows), ..._best(tabs)];
  }

  static List<SearchResult> _best(List<SearchResult> results) {
    results.sort((a, b) => b.score.compareTo(a.score));
    return results.length > shown ? results.sublist(0, shown) : results;
  }

  /// [typed] together in [title], or failing that in the [program]'s
  /// name, which lights up nothing in the title.
  static FuzzyMatch? _match(String typed, String title, String? program) {
    final key = title.toLowerCase();
    if (key.contains(typed)) return fuzzyMatch(typed, key);
    if (program == null) return null;
    final name = program.toLowerCase();
    if (!name.contains(typed)) return null;
    return FuzzyMatch(fuzzyMatch(typed, name)!.score - 1, const []);
  }

  List<SearchResult> _list(List<String> words, String wanted) {
    final results = <SearchResult>[];
    for (final (index, window) in _windows.indexed) {
      final lit = _lit(words, window.title, window.program);
      if (lit == null) continue;
      results.add(_window(window, _listScore - index, lit, listed: true));
    }
    for (final (index, tab) in _tabs.indexed) {
      final lit = _lit(words, tab.title, tab.window.program);
      if (lit == null) continue;
      results.add(_tab(tab, _tabListScore - index, lit, listed: true));
    }
    if (results.isEmpty) {
      // Say so, or the keyword looks as if it did nothing.
      results.add(
        SearchResult(
          id: 'window:none',
          title: wanted.isEmpty
              ? 'No windows are open'
              : 'No window has “$wanted”',
          kind: ResultKind.window,
          action: const NoAction(),
          score: _listScore,
          remembered: false,
          exclusive: true,
        ),
      );
    }
    return results;
  }

  /// Where [words] are in [title], when each is in it or in [program];
  /// null when one is in neither.
  static List<int>? _lit(List<String> words, String title, String program) {
    final key = title.toLowerCase();
    final name = program.toLowerCase();
    final positions = <int>{};
    for (final word in words) {
      final at = key.indexOf(word);
      if (at < 0) {
        if (!name.contains(word)) return null;
        continue;
      }
      for (var i = 0; i < word.length; i++) {
        positions.add(at + i);
      }
    }
    return positions.toList()..sort();
  }

  SearchResult _window(
    OpenWindow window,
    int score,
    List<int> highlights, {
    bool listed = false,
  }) {
    return SearchResult(
      id: 'window:${window.id}',
      title: window.title,
      subtitle: window.program,
      kind: ResultKind.window,
      action: FocusWindow(window.id),
      score: score,
      highlights: highlights,
      iconPath: window.path.isEmpty ? null : window.path,
      // A window is gone when it closes; there is nothing to remember.
      remembered: false,
      exclusive: listed,
      more: [
        ChangeWindow(window.id, WindowChange.minimise),
        if (_screens() != 1) ChangeWindow(window.id, WindowChange.nextScreen),
        ChangeWindow(window.id, WindowChange.close),
      ],
    );
  }

  SearchResult _tab(
    BrowserTab tab,
    int score,
    List<int> highlights, {
    bool listed = false,
  }) {
    return SearchResult(
      id: 'tab:${tab.window.id}:${tab.index}',
      title: tab.title,
      subtitle: tab.window.program,
      kind: ResultKind.tab,
      action: FocusTab(tab),
      score: score,
      highlights: highlights,
      iconPath: tab.window.path.isEmpty ? null : tab.window.path,
      remembered: false,
      exclusive: listed,
    );
  }
}
