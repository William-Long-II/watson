import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/state/bar_controller.dart';

import '../support/fakes.dart';

void main() {
  late Fakes fakes;
  late ProviderContainer container;

  BarState state() => container.read(barControllerProvider);
  BarController controller() => container.read(barControllerProvider.notifier);
  List<String> titles() => [for (final r in state().results) r.title];

  Future<void> start({
    List<String> apps = const ['Calc', 'Notepad', 'Paint'],
  }) async {
    fakes = Fakes(apps: apps, now: () => DateTime(2026, 12, 1));
    container = ProviderContainer(overrides: fakes.overrides);
    addTearDown(container.dispose);
    await controller().start();
  }

  test('lists every app once indexing finishes', () async {
    fakes = Fakes(apps: ['Calc', 'Notepad']);
    container = ProviderContainer(overrides: fakes.overrides);
    addTearDown(container.dispose);
    expect(state().indexing, isTrue);
    expect(state().results, isEmpty);

    await controller().start();

    expect(state().indexing, isFalse);
    expect(titles(), ['Calc', 'Notepad']);
  });

  test('says when the hotkey belongs to another app', () async {
    fakes = Fakes()..window.hotkeyFree = false;
    container = ProviderContainer(overrides: fakes.overrides);
    addTearDown(container.dispose);

    await controller().start();

    expect(state().hotkeyTaken, isTrue);
  });

  test('typing filters and puts the highlight back on the first row', () async {
    await start();
    controller().move(2);

    controller().setQuery('pa');

    expect(titles().take(2), ['Paint', 'Notepad']);
    expect(state().selected, 0);
  });

  test('the highlight stops at both ends of the list', () async {
    await start();

    controller().move(-1);
    expect(state().selected, 0);

    controller().move(99);
    expect(state().selected, 2);
  });

  test('with wrap, the highlight comes round at both ends', () async {
    await start();

    controller().move(-1, wrap: true);
    expect(state().selected, 2);

    controller().move(1, wrap: true);
    expect(state().selected, 0);
  });

  test('the bar is visible from shown until it starts closing', () async {
    await start();
    expect(state().visible, isFalse);

    fakes.window.emit(const BarShown(nativeMs: 3, tookFocus: true));
    expect(state().visible, isTrue);

    await controller().dismiss();
    expect(state().visible, isFalse);
  });

  test(
    'Enter opens the highlighted app, hides the bar and clears it',
    () async {
      await start();
      controller().setQuery('note');

      await controller().openSelected();

      expect(fakes.opener.opened, ['C:\\apps\\Notepad.lnk']);
      expect(fakes.window.hides, 1);
      expect(state().query, '');
      expect(titles().first, 'Notepad', reason: 'the app just used leads');
      expect(state().sections.first.title, 'Recent');
    },
  );

  test('Enter with no results does nothing', () async {
    await start();
    controller().setQuery('zzz');

    await controller().openSelected();

    expect(fakes.opener.opened, isEmpty);
    expect(fakes.window.hides, 0);
  });

  test('losing focus clears and hides the bar', () async {
    await start();
    controller().setQuery('note');

    fakes.window.emit(const BarBlurred());
    await pumpEventQueue();

    expect(state().query, '');
    expect(fakes.window.hides, 1);
  });

  test('focus lost while already closing hides only once', () async {
    await start();

    final closing = controller().dismiss();
    fakes.window.emit(const BarBlurred());
    await closing;
    await pumpEventQueue();

    expect(fakes.window.hides, 1);
  });

  test('records each time the bar is shown', () async {
    await start();
    const shown = BarShown(nativeMs: 3, tookFocus: true);

    fakes.window.emit(shown);

    expect(state().lastShown, same(shown));
  });
}
