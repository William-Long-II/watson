import '../platform/platform.dart';
import 'scene.dart';

/// Finds the window a scene's step opened and puts it where the step
/// says. A step does not say which window it opened, so the window is
/// told by being new since the step began and belonging to the program
/// that opens what the step names. One placer serves one run of a
/// scene, so that each window is placed by one step only, and the steps
/// waiting for windows of one program get them in the order they began.
class ScenePlacer {
  ScenePlacer(
    this._switcher, {
    this.every = const Duration(milliseconds: 250),
    this.within = const Duration(seconds: 15),
    this.frontAfter = const Duration(seconds: 3),
    this.frontUntil = const Duration(seconds: 6),
    this.settle = const Duration(milliseconds: 1500),
    Future<void> Function(Duration)? wait,
  }) : _wait = wait ?? ((time) => Future<void>.delayed(time));

  final WindowSwitcher _switcher;

  /// How often the windows are looked at again.
  final Duration every;

  /// How long a window is waited for before the step is let be.
  final Duration within;

  /// From [frontAfter] until [frontUntil] with no new window, the
  /// program's most recent window, if it was open before the step, is
  /// taken instead if it came ahead of the window in front then or
  /// changed its title since the step began, and at the last look
  /// before [frontUntil] in any case: a link opened as a tab
  /// in a browser that was already open, or an app with one window
  /// brought forward. Not before, as a new window may still come; not
  /// after, as by then the user may have gone back to it themselves.
  final Duration frontAfter;
  final Duration frontUntil;

  /// How long after taking a window it is looked at again, and placed
  /// again if the step has a place: many apps put themselves back where
  /// they last were just after they show, and a splash screen goes.
  final Duration settle;

  final Future<void> Function(Duration) _wait;

  /// The windows taken in this run.
  final _claimed = <int>{};

  /// The steps still waiting for a window, the first begun first: a
  /// window that more than one would take goes to the first.
  final _waiting = <bool Function(OpenWindow)>[];

  /// Watches for the window of a step opened just after [before] was
  /// listed, and puts it at [place]; with no place, the window is only
  /// taken, so that a later step of the same program does not move it;
  /// one open before the step is then told but not taken, as a later
  /// step may place it.
  /// [programs] are what the window's program may go by (see
  /// [WindowSwitcher.whatOpens]) and [name] the app's name. With
  /// neither, nothing ties a window to the step, so none is taken. True
  /// when a window was taken; false when none came in time, or the OS
  /// would not list or move windows. [taken] is told the window taken,
  /// and whether it is new rather than one open before the step.
  Future<bool> watch({
    required List<OpenWindow> before,
    ScenePlace? place,
    List<String> programs = const [],
    String? name,
    void Function(OpenWindow window, {required bool opened})? taken,
  }) async {
    if (programs.isEmpty && (name == null || name.trim().isEmpty)) {
      return false;
    }
    final known = {for (final window in before) window.id};
    bool wants(OpenWindow window) =>
        !window.isApp &&
        !known.contains(window.id) &&
        belongsTo(window, programs, name);
    _waiting.add(wants);
    try {
      return await _watch(before, place, programs, name, wants, taken);
    } on Exception {
      return false;
    } finally {
      _waiting.remove(wants);
    }
  }

  Future<bool> _watch(
    List<OpenWindow> before,
    ScenePlace? place,
    List<String> programs,
    String? name,
    bool Function(OpenWindow) wants,
    void Function(OpenWindow window, {required bool opened})? taken,
  ) async {
    final was = before.firstOrNull;
    final titles = {for (final window in before) window.id: window.title};
    for (var waited = Duration.zero; waited < within; waited += every) {
      await _wait(every);
      final now = await _switcher.windows();
      var found = now
          .where(
            (window) =>
                !_claimed.contains(window.id) &&
                _waiting.firstWhere(
                      (step) => step(window),
                      orElse: () => _none,
                    ) ==
                    wants,
          )
          .firstOrNull;
      // The list is the most recently used first.
      final late = waited + every;
      if (found == null && late >= frontAfter && late < frontUntil) {
        // Only a window open before the step: a new one is for the steps
        // waiting, in the order they began. The program's first window
        // counts if it is now ahead of the one in front before the step,
        // or has a new title; or, at the last look, even if neither: an
        // app already in front cannot come forward, and another line's
        // app may have gone in front of it since.
        final mine = now
            .where(
              (window) => !window.isApp && belongsTo(window, programs, name),
            )
            .firstOrNull;
        if (mine != null &&
            titles.containsKey(mine.id) &&
            !_claimed.contains(mine.id)) {
          final wasAt = now.indexWhere((window) => window.id == was?.id);
          final forward = mine.id != was?.id && now.indexOf(mine) < wasAt;
          final last = late + every >= frontUntil;
          if (forward || titles[mine.id] != mine.title || last) found = mine;
        }
      }
      if (found == null) continue;
      final opened = !titles.containsKey(found.id);
      if (!opened && place == null) {
        // The step brought forward a window open before it, so a window
        // of that app the user opens from now on is not the step's. Not
        // claimed: a later step may still place it.
        taken?.call(found, opened: false);
        return true;
      }
      _claimed.add(found.id);
      taken?.call(found, opened: opened);
      if (place != null) {
        await _switcher.place(found.id, place.part, place.screen);
      }
      await _wait(settle);
      waited += settle;
      // A splash screen has gone by now, and the real window is to come.
      final id = found.id;
      if (!(await _switcher.windows()).any((window) => window.id == id)) {
        continue;
      }
      if (place != null) {
        await _switcher.place(id, place.part, place.screen);
      }
      return true;
    }
    return false;
  }

  static bool _none(OpenWindow window) => false;

  /// Whether [window]'s program is one of [programs], or goes by [name].
  /// A launcher may start a program other than its own, so the file's
  /// name without its folder or ending counts as well as the whole path.
  /// A program may also be a window class, as Linux names programs, or
  /// a Windows Store app's `shell:AppsFolder\` id, whose package is in
  /// the folder its window's program is in.
  static bool belongsTo(
    OpenWindow window,
    List<String> programs,
    String? name,
  ) {
    final kind = window.program.trim().toLowerCase();
    for (final program in programs) {
      if (program.trim().isEmpty) continue;
      if (_inPackage(window.path, program)) return true;
      if (program.trim().toLowerCase() == kind) return true;
      if (window.path.isEmpty) continue;
      if (_plain(window.path) == _plain(program)) return true;
      if (_stem(window.path) == _stem(program)) return true;
    }
    final title = name?.trim().toLowerCase();
    return title != null && title.isNotEmpty && kind == title;
  }

  static const _store = r'shell:appsfolder\';

  /// Whether [path] is in the package of the Store app [program] names
  /// as `shell:AppsFolder\<name>_<publisher>!<app>`. Its folder is
  /// `<name>_<version>_<processor>_<resource>_<publisher>`.
  static bool _inPackage(String path, String program) {
    final id = program.trim().toLowerCase();
    if (!id.startsWith(_store)) return false;
    final family = id.substring(_store.length).split('!').first;
    final cut = family.lastIndexOf('_');
    if (cut <= 0 || cut == family.length - 1) return false;
    final package = family.substring(0, cut);
    final publisher = family.substring(cut + 1);
    return _plain(path)
        .split('/')
        .any(
          (folder) =>
              folder.startsWith('${package}_') &&
              folder.endsWith('_$publisher'),
        );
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
