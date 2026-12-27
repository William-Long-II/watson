import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../scenes/scene.dart';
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
        await _start(scene);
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
  /// passed over, so the rest still open. A step that says where its
  /// window goes has that window watched for and placed while the rest
  /// open; this is done when every window is placed or let be. In such a
  /// scene the other steps' windows are watched for too, so that a step
  /// with a place does not move a window an earlier step opened.
  Future<void> _start(Scene scene) async {
    final opener = _ref.read(openerProvider);
    final gap = _ref.read(sceneGapProvider);
    final switcher = _ref.read(windowSwitcherProvider);
    final placer = _ref.read(scenePlacerProvider)(switcher);
    final steps = [for (final line in scene.steps) SceneStep.parse(line)];
    final places = steps.any((step) => step.place != null);
    final placing = <Future<bool>>[];
    var first = true;
    for (final step in steps) {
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
      if (!places) {
        opener.open(target);
        continue;
      }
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
        // Placing is extra: what the step opens is opened all the same.
        opener.open(target);
        continue;
      }
      opener.open(target);
      placing.add(
        placer.watch(
          before: before,
          place: place,
          programs: programs,
          name: app?.name,
        ),
      );
    }
    await Future.wait(placing);
  }
}
