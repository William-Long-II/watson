import '../platform/platform.dart';
import '../switcher/windows_source.dart';
import 'scene.dart';
import 'scene_placer.dart';

/// What closing a scene came to, for the one row the bar shows.
class SceneClosing {
  const SceneClosing(this.title, [this.detail]);
  final String title;

  /// What is still open and what was left alone, if anything.
  final String? detail;
}

/// The windows each scene opened since Watson started, so that closing
/// a scene closes those and nothing the user had open already. Kept in
/// memory only: once Watson quits, the OS may give a window's id to
/// another window, and closing from an old record could close that.
class SceneRuns {
  /// The windows opened, by scene.
  final _opened = <String, List<OpenWindow>>{};

  /// When each window recorded was recorded, as a count of records.
  final _recordedAt = <OpenWindow, int>{};
  var _records = 0;

  /// A mark to give [forgetGone], taken before the windows are listed.
  int get mark => _records;

  /// What the runs opened but no window of theirs was taken for, and
  /// why, by scene: said when the scene is closed.
  final _leftAlone = <String, Set<String>>{};

  /// The scenes for which the OS would not list windows.
  final _unseen = <String>{};

  static String _key(Scene scene) => scene.name.toLowerCase();

  /// When each scene's latest run began, and the scenes whose run is
  /// still going.
  final _begun = <String, DateTime>{};
  final _running = <String>{};

  /// A run of [scene] begins [at]: what was left alone is said for the
  /// latest run only, while the windows earlier runs opened stay.
  void begin(Scene scene, {DateTime? at}) {
    _leftAlone.remove(_key(scene));
    _unseen.remove(_key(scene));
    if (at != null) _begun[_key(scene)] = at;
    _running.add(_key(scene));
  }

  /// The run of [scene] is over: each window is taken or let be.
  void ended(Scene scene) => _running.remove(_key(scene));

  /// Whether a run of [scene] is still going, or began less than
  /// [within] before [now].
  bool busy(Scene scene, DateTime now, Duration within) {
    if (_running.contains(_key(scene))) return true;
    final begun = _begun[_key(scene)];
    return begun != null && now.difference(begun) < within;
  }

  /// [window] was opened by a run of [scene].
  void opened(Scene scene, OpenWindow window) {
    final windows = _opened.putIfAbsent(_key(scene), () => []);
    if (windows.every((known) => known.id != window.id)) {
      windows.add(window);
      _recordedAt[window] = ++_records;
    }
  }

  /// Forgets each window recorded before [mark] that is not among
  /// [open], the windows listed after [mark] was taken: once gone, the
  /// OS may give its id to a window the user opens later. An empty list
  /// is taken as not known.
  void forgetGone(List<OpenWindow> open, {required int mark}) {
    if (open.isEmpty) return;
    _forget(
      (recorded) =>
          (_recordedAt[recorded] ?? 0) <= mark &&
          !open.any((window) => _same(recorded, window)),
    );
  }

  void _forget(bool Function(OpenWindow) gone) {
    for (final windows in _opened.values) {
      windows.removeWhere((window) {
        if (!gone(window)) return false;
        _recordedAt.remove(window);
        return true;
      });
    }
    _opened.removeWhere((_, windows) => windows.isEmpty);
  }

  /// A step of [scene] opened something whose window is not the
  /// scene's to close; [note] names it and says why.
  void leftAlone(Scene scene, String note) =>
      _leftAlone.putIfAbsent(_key(scene), () => {}).add(note);

  /// The OS would not list windows while [scene] ran.
  void unseen(Scene scene) => _unseen.add(_key(scene));

  /// Whether [window] is the one recorded: an id the OS gave again to
  /// another program's window is not.
  static bool _same(OpenWindow recorded, OpenWindow window) =>
      recorded.id == window.id &&
      recorded.path == window.path &&
      recorded.program == window.program;

  /// Whether closing [scene] has anything to close, given the windows
  /// the bar knows are [open]; with none known, whether any were
  /// recorded at all.
  bool closable(Scene scene, List<OpenWindow> open) {
    final opened = _opened[_key(scene)] ?? const [];
    if (opened.isEmpty) return false;
    if (open.isEmpty) return true;
    return opened.any((recorded) => open.any((w) => _same(recorded, w)));
  }

  /// Closes each window a run of [scene] opened that is still open, as
  /// its own close button would, so an app with unsaved work asks
  /// first. A browser window is closed only when it holds one tab, and
  /// only if [readTabs], as the user may have opened more in it since.
  /// After [wait] the windows are listed again, and those still open,
  /// the user having kept them when asked, are named and kept in the
  /// record.
  Future<SceneClosing> close(
    Scene scene,
    WindowSwitcher switcher, {
    required bool readTabs,
    required Future<void> Function() wait,
  }) async {
    final key = _key(scene);
    final opened = [...?_opened[key]];
    final leftAlone = [...?_leftAlone[key]];
    if (opened.isEmpty) {
      return SceneClosing(
        _unseen.contains(key)
            ? 'Watson could not see which windows ${scene.name} opened'
            : 'Nothing of ${scene.name} is open',
        _saying(leftAlone),
      );
    }
    final List<OpenWindow> now;
    try {
      now = await switcher.windows();
    } on Exception {
      return SceneClosing('Watson could not list the open windows');
    }
    final open = [
      for (final recorded in opened)
        if (now.any((window) => _same(recorded, window))) recorded,
    ];
    if (open.isEmpty) {
      _forget((window) => opened.contains(window) && !open.contains(window));
      return SceneClosing(
        'Nothing of ${scene.name} is open',
        _saying(leftAlone),
      );
    }

    // A browser whose tabs are not read is known by its name or by
    // opening web addresses, and always kept: its tabs are not known.
    bool other(OpenWindow window) =>
        !WindowsSource.isBrowser(window.path) &&
        WindowsSource.isOtherBrowser(window.path);
    var browsing = const <String>[];
    if (open.any(
      (window) => !WindowsSource.isBrowser(window.path) && !other(window),
    )) {
      try {
        browsing = await switcher.whatOpens(_webAddress);
      } on Exception {
        // Taken as no other browser.
      }
    }
    final browsers = [
      for (final window in open)
        if (WindowsSource.isBrowser(window.path) ||
            other(window) ||
            ScenePlacer.belongsTo(window, browsing, null))
          window,
    ];
    // Only the browsers listed are asked: what another one would say of
    // its tabs is not known.
    final listed = [
      for (final window in browsers)
        if (WindowsSource.isBrowser(window.path)) window,
    ];
    final tabs = <int, int>{};
    if (readTabs && listed.isNotEmpty) {
      try {
        for (final tab in await switcher.tabs(listed)) {
          tabs[tab.window.id] = (tabs[tab.window.id] ?? 0) + 1;
        }
      } on Exception {
        // Not known, so none is closed.
      }
    }
    final closing = <OpenWindow>[];
    final kept = <OpenWindow>[];
    for (final window in open) {
      if (browsers.contains(window) && tabs[window.id] != 1) {
        kept.add(window);
        leftAlone.add('${_name(window)} (it may have other tabs now)');
      } else {
        closing.add(window);
      }
    }
    for (final window in closing) {
      try {
        await switcher.change(window.id, WindowChange.close);
      } on Exception {
        // Counted as still open below.
      }
    }
    var after = now;
    if (closing.isNotEmpty) {
      await wait();
      try {
        after = await switcher.windows();
      } on Exception {
        // Taken as still open: the record stays.
      }
    }
    final still = [
      for (final window in closing)
        if (after.any((open) => _same(window, open))) window,
    ];
    // Those recorded meanwhile, by a run still going, stay.
    _forget((window) => closing.contains(window) && !still.contains(window));
    final closed = closing.length - still.length;
    return SceneClosing(
      closed == 0
          ? 'Closed nothing of ${scene.name}'
          : 'Closed $closed ${closed == 1 ? 'window' : 'windows'} '
                'of ${scene.name}',
      [
        if (still.isNotEmpty)
          'Still open: ${still.map(_name).toSet().join(', ')}',
        ?_saying(leftAlone),
      ].join(' · ').emptyToNull,
    );
  }

  static const _webAddress = 'https://example.com';

  static String? _saying(List<String> notes) =>
      notes.isEmpty ? null : 'Left alone: ${notes.toSet().join(', ')}';

  /// What the user calls [window]'s app.
  static String _name(OpenWindow window) {
    if (window.program.trim().isNotEmpty) return window.program.trim();
    final file = window.path.split(RegExp(r'[\\/]')).last;
    final dot = file.lastIndexOf('.');
    return dot > 0 ? file.substring(0, dot) : file;
  }
}

extension on String {
  String? get emptyToNull => isEmpty ? null : this;
}
