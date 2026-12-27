import '../platform/platform.dart';
import 'scene.dart';

/// Finds the window a scene's step opened and puts it where the step
/// says. A step does not say which window it opened, so the window is
/// told by being new since the step began and belonging to the program
/// that opens what the step names. One placer serves one run of a
/// scene, so that each window is placed by one step only.
class ScenePlacer {
  ScenePlacer(
    this._switcher, {
    this.every = const Duration(milliseconds: 250),
    this.within = const Duration(seconds: 15),
    this.frontAfter = const Duration(seconds: 3),
    this.settle = const Duration(milliseconds: 1500),
    Future<void> Function(Duration)? wait,
  }) : _wait = wait ?? ((time) => Future<void>.delayed(time));

  final WindowSwitcher _switcher;

  /// How often the windows are looked at again.
  final Duration every;

  /// How long a window is waited for before the step is let be.
  final Duration within;

  /// How long a new window is waited for before the program's window in
  /// front is taken instead: a link opened as a tab in a browser that
  /// was already open, or an app with one window brought forward.
  final Duration frontAfter;

  /// How long after placing a window it is placed again: many apps put
  /// themselves back where they last were just after they show.
  final Duration settle;

  final Future<void> Function(Duration) _wait;

  /// The windows placed in this run.
  final _claimed = <int>{};

  /// Watches for the window of a step opened just after [before] was
  /// listed, and puts it at [place]. [program] is what opens the step
  /// (see [WindowSwitcher.whatOpens]) and [name] the app's name, either
  /// of which a window's program may go by; with neither, any new window
  /// is taken. True when a window was placed; false when none came in
  /// time, or the OS would not list or move windows.
  Future<bool> watch({
    required List<OpenWindow> before,
    required ScenePlace place,
    String? program,
    String? name,
  }) async {
    try {
      return await _watch(before, place, program, name);
    } on Exception {
      return false;
    }
  }

  Future<bool> _watch(
    List<OpenWindow> before,
    ScenePlace place,
    String? program,
    String? name,
  ) async {
    final known = {for (final window in before) window.id};
    bool ours(OpenWindow window) =>
        !_claimed.contains(window.id) && belongsTo(window, program, name);
    for (var waited = Duration.zero; waited < within; waited += every) {
      await _wait(every);
      final now = await _switcher.windows();
      var found = now
          .where((window) => !known.contains(window.id) && ours(window))
          .firstOrNull;
      // The list is the most recently used first. Not with nothing to
      // tell the program by: the window in front could be anyone's.
      if (found == null &&
          (program != null || name != null) &&
          waited + every >= frontAfter) {
        if (now.firstOrNull case final front? when ours(front)) found = front;
      }
      if (found == null) continue;
      _claimed.add(found.id);
      await _switcher.place(found.id, place.part, place.screen);
      await _wait(settle);
      await _switcher.place(found.id, place.part, place.screen);
      return true;
    }
    return false;
  }

  /// Whether [window]'s program is [program], or goes by [name]. A
  /// launcher may start a program other than its own, so the file's
  /// name without its folder or ending counts as well as the whole path.
  static bool belongsTo(OpenWindow window, String? program, String? name) {
    if (program == null && name == null) return true;
    if (program != null && window.path.isNotEmpty) {
      if (_plain(window.path) == _plain(program)) return true;
      if (_stem(window.path) == _stem(program)) return true;
    }
    final title = name?.trim().toLowerCase();
    return title != null &&
        title.isNotEmpty &&
        window.program.trim().toLowerCase() == title;
  }

  static String _plain(String path) => path.replaceAll('\\', '/').toLowerCase();

  static String _stem(String path) {
    var file = _plain(path);
    if (file.endsWith('/')) file = file.substring(0, file.length - 1);
    file = file.substring(file.lastIndexOf('/') + 1);
    final dot = file.lastIndexOf('.');
    return dot > 0 ? file.substring(0, dot) : file;
  }
}
