import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/providers.dart';

import '../support/fakes.dart';

void main() {
  late Fakes fakes;
  late ProviderContainer container;

  /// Whether the next frame asked for reaches the screen, and how many
  /// were asked for.
  late bool drawing;
  late int asked;

  BarController controller() => container.read(barControllerProvider.notifier);

  /// Runs [body] with Watson started and a clock it moves itself.
  void run(void Function(FakeAsync async) body, {bool watched = true}) {
    FakeAsync().run((async) {
      drawing = true;
      asked = 0;
      fakes = Fakes(apps: ['Notepad']);
      container = ProviderContainer(
        overrides: [
          ...fakes.overrides,
          if (watched)
            frameProbeProvider.overrideWithValue((patience) {
              asked++;
              return drawing
                  ? Future.value(true)
                  : Future.delayed(patience, () => false);
            }),
        ],
      );
      unawaited(controller().start());
      async.flushMicrotasks();
      body(async);
      container.dispose();
    });
  }

  void open(FakeAsync async) {
    fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
    async.flushMicrotasks();
  }

  test('while the window is up, frames are asked for now and then', () {
    run((async) {
      expect(asked, 0);
      open(async);
      expect(asked, 1);

      async.elapse(const Duration(seconds: 11));
      expect(asked, 3);
      expect(fakes.window.restarts, isEmpty);

      // Opened again while already watched: still one watch.
      open(async);
      async.elapse(const Duration(seconds: 5));
      expect(asked, 4);
    });
  });

  test('nothing is asked for once the bar is put away', () {
    run((async) {
      open(async);
      unawaited(controller().dismiss());
      async.elapse(const Duration(minutes: 1));
      expect(asked, 1);

      open(async);
      expect(asked, 2);
    });
  });

  test('two frames lost in a row start Watson afresh', () {
    run((async) {
      open(async);
      drawing = false;
      async.elapse(const Duration(seconds: 5));
      expect(asked, 2);

      async.elapse(const Duration(seconds: 3));
      expect(fakes.window.restarts, isEmpty, reason: 'one lost is not enough');

      async.elapse(const Duration(seconds: 5));
      expect(fakes.window.restarts, [true]);
      async.elapse(const Duration(minutes: 1));
      expect(fakes.window.restarts, [true]);
    });
  });

  test('one frame lost, as when the computer wakes, is let pass', () {
    run((async) {
      open(async);
      drawing = false;
      async.elapse(const Duration(seconds: 6));
      drawing = true;
      async.elapse(const Duration(minutes: 1));

      expect(fakes.window.restarts, isEmpty);
    });
  });

  test('a frame lost as the bar is put away counts for nothing', () {
    run((async) {
      open(async);
      drawing = false;
      async.elapse(const Duration(seconds: 6));
      unawaited(controller().dismiss());
      async.elapse(const Duration(minutes: 1));

      expect(fakes.window.restarts, isEmpty);
    });
  });

  test('a bar put away that cannot be hidden is not left on screen', () {
    run((async) {
      open(async);
      drawing = false;
      fakes.window.hideHangs = true;
      // Clicking elsewhere is what one does to a window that has stopped.
      fakes.window.emit(const BarBlurred());
      async.elapse(const Duration(seconds: 14));

      // Afresh, but not in the user's face: they had put it away.
      expect(fakes.window.restarts, [false]);
    });
  });

  test('a note being written is kept before Watson starts afresh', () {
    run((async) {
      open(async);
      controller().setQuery('n milk');
      unawaited(controller().openSelected());
      async.flushMicrotasks();
      controller().noteChanged('milk and eggs');
      drawing = false;
      // Sooner than typing stopping would have kept it.
      async.elapse(const Duration(seconds: 14));

      expect(fakes.window.restarts, [true]);
      expect(fakes.notes.notes.single.text, contains('milk and eggs'));
    });
  });

  test('where frames are not watched, nothing is asked or restarted', () {
    run((async) {
      open(async);
      async.elapse(const Duration(minutes: 1));

      expect(asked, 0);
      expect(fakes.window.restarts, isEmpty);
    }, watched: false);
  });

  test('started in place of a stopped copy, the bar is shown at once', () {
    FakeAsync().run((async) {
      fakes = Fakes(apps: ['Notepad']);
      container = ProviderContainer(overrides: fakes.overrides);
      unawaited(controller().start(show: true));
      async.flushMicrotasks();

      expect(fakes.window.shows, 1);
      container.dispose();
    });
  });
}
