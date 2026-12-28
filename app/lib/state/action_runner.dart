import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../scenes/scene.dart';
import '../scenes/scene_runs.dart';
import '../scenes/scene_starter.dart';
import '../search/result.dart';
import '../platform/platform.dart';
import '../snippets/snippet.dart';
import 'providers.dart';

final actionRunnerProvider = Provider<ActionRunner>(ActionRunner.new);

/// Carries out an [OutwardAction], once the bar has gone and the app
/// the user came from has the keyboard again.
class ActionRunner {
  ActionRunner(this._ref);

  final Ref _ref;

  Future<void> run(OutwardAction action) async {
    final clipboard = _ref.read(clipboardProvider);
    final opener = _ref.read(openerProvider);
    switch (action) {
      case OpenPath(:final path):
        opener.open(path);
      case ShowInFolder(:final path):
        opener.reveal(path);
      case RunSystemCommand(:final command):
        await _ref.read(systemControlProvider).run(command);
      case SetLevel(:final level, :final to, :final by):
        final control = _ref.read(systemControlProvider);
        final percent = to ?? await control.level(level);
        // Not known, so there is nothing to move it from.
        if (percent == null) return;
        await control.setLevel(level, (percent + by).clamp(0, 100));
      case UseSoundOutput(:final id):
        await _ref.read(systemControlProvider).useOutput(id);
      case ChangeWindow(:final id, :final change):
        await _ref.read(windowSwitcherProvider).change(id, change);
      case RunAsAdmin(:final path):
        opener.openAsAdmin(path);
      case ShowInstallFolder(:final path):
        opener.showInstallFolder(path);
      case OpenWith(:final path):
        opener.openWith(path);
      case ShowProperties(:final path):
        opener.showProperties(path);
      case TrashPath(:final path):
        await opener.trash(path);
      case OpenUrl(:final url):
        opener.open(url);
      case CopyText(:final text):
        await clipboard.copy(text);
      case CopyNote(:final note):
        await clipboard.copy(_ref.read(noteStoreProvider).read(note));
      case CopyImage(:final path):
        await clipboard.copyImage(path);
      case CopyFiles(:final paths):
        await clipboard.copyFiles(paths);
      case PasteText(:final text):
        await _paste(clipboard.copy(text));
      case PasteSnippet(:final template, :final inputs):
        final text = expandSnippet(
          template,
          inputs: inputs,
          now: _ref.read(nowProvider)(),
          clipboard: snippetUsesClipboard(template)
              ? await clipboard.read()
              : null,
        );
        // What was typed for a field may be a password: not for any
        // clipboard history, Watson's or another's.
        await _paste(
          clipboard.copy(text, concealed: snippetInputs(template).isNotEmpty),
        );
      case PasteFiles(:final paths):
        await _paste(clipboard.copyFiles(paths));
      case PasteImage(:final path):
        await _paste(clipboard.copyImage(path));
      case RunScene(:final scene):
        await startScene(scene);
    }
  }

  /// Pastes once [copied] is done, and not at all when the copy could
  /// not be made: a paste then would be of whatever was there before.
  Future<void> _paste(Future<void> copied) async {
    try {
      await copied;
    } on Exception {
      return;
    }
    await _ref.read(barWindowProvider).paste();
  }

  /// Opens each thing in [scene] in turn. One that cannot be found is
  /// passed over, so the rest still open. Each step's window is watched
  /// for while the rest open, and placed if the step says where; this
  /// is done when every window is taken or let be. Watching them all
  /// keeps a step with a place from moving a window an earlier step
  /// opened, and tells [SceneRuns] which windows the scene may close.
  /// Answers how many of its lines opened something.
  Future<SceneRun> startScene(Scene scene) async {
    final runs = _ref.read(sceneRunsProvider)
      ..begin(scene, at: _ref.read(nowProvider)());
    try {
      return await _start(scene, runs);
    } finally {
      runs.ended(scene);
    }
  }

  Future<SceneRun> _start(Scene scene, SceneRuns runs) async {
    final opener = _ref.read(openerProvider);
    final gap = _ref.read(sceneGapProvider);
    final switcher = _ref.read(windowSwitcherProvider);
    final placer = _ref.read(scenePlacerProvider)(switcher);
    final watching = <Future<void>>[];
    var first = true;
    var opened = 0;
    for (final line in scene.steps) {
      final step = SceneStep.parse(line);
      final app = switch (step) {
        OpenApp(:final name) => _ref.read(appsSourceProvider).find(name),
        _ => null,
      };
      final target = switch (step) {
        OpenLink(:final address) => address,
        OpenFile(:final path) => path,
        OpenApp() => app?.path,
      };
      if (target == null) continue;
      if (!first && gap > Duration.zero) await Future<void>.delayed(gap);
      first = false;
      var place = step.place;
      // Screens come and go with docking: a scene for three screens
      // still works on a laptop alone. The runner checks again, as 0
      // here means the count is not known.
      final screens = _ref.read(screenCountProvider)();
      if (place != null && screens > 0 && place.screen > screens) {
        place = ScenePlace(place.part);
      }
      final what = app?.name ?? _named(step);
      final List<OpenWindow> before;
      final List<String> programs;
      try {
        before = await switcher.windows();
        programs = [
          ...await switcher.whatOpens(target),
          // Windows will not say what a Store app's program is, but its
          // id names the package the program is in.
          if (target.toLowerCase().startsWith(r'shell:appsfolder\')) target,
        ];
      } on Exception {
        // Watching is extra: what the step opens is opened all the same.
        if (opener.open(target)) opened++;
        runs.unseen(scene);
        continue;
      }
      if (opener.open(target)) opened++;
      if (programs.isEmpty && app == null) {
        runs.leftAlone(scene, '$what (Watson could not tell its window)');
        continue;
      }
      watching.add(() async {
        var mine = false;
        final took = await placer.watch(
          before: before,
          place: place,
          programs: programs,
          name: app?.name,
          taken: (window, {required opened}) {
            // One open before the step is not the scene's to close.
            if (!opened) return;
            runs.opened(scene, window);
            mine = true;
          },
        );
        if (!took) {
          runs.leftAlone(scene, '$what (no new window came)');
        } else if (!mine) {
          runs.leftAlone(scene, '$what (it was open before the scene)');
        }
      }());
    }
    await Future.wait(watching);
    return (opened: opened, of: scene.steps.length);
  }

  /// What the user calls what [step] opens: a link's site, a file's
  /// name.
  static String _named(SceneStep step) => switch (step) {
    OpenLink(:final address) =>
      Uri.tryParse(address)?.host.nullIfEmpty ?? address,
    OpenFile(:final path) =>
      path
              .split(RegExp(r'[\\/]'))
              .where((part) => part.isNotEmpty)
              .lastOrNull ??
          path,
    OpenApp(:final name) => name,
  };
}

extension on String {
  String? get nullIfEmpty => isEmpty ? null : this;
}
