import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/emoji/emoji_table.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/search/result.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/providers.dart';
import 'package:watson/state/settings.dart';

import '../support/fakes.dart';

void main() {
  late Fakes fakes;
  late ProviderContainer container;

  BarState state() => container.read(barControllerProvider);
  BarController controller() => container.read(barControllerProvider.notifier);

  Future<void> start({List<String> apps = const []}) async {
    fakes = Fakes(apps: apps);
    container = ProviderContainer(overrides: fakes.overrides);
    addTearDown(container.dispose);
    await container.read(emojiTableProvider.future);
    await controller().start();
  }

  test(':smile lists emoji, and Enter pastes the chosen one into the app '
      'the user came from', () async {
    await start();
    controller().setQuery(':smile');

    final rows = state().results;
    expect(rows, isNotEmpty);
    expect(rows.every((r) => r.kind == ResultKind.emoji), isTrue);
    expect(rows.map((r) => r.emoji), contains('😀'));

    await controller().openSelected();

    expect(rows.first.emoji, '😄');
    expect(fakes.clipboard.copied, ['😄']);
    expect(fakes.window.hides, 1);
    expect(fakes.window.pastes, 1);
  });

  test('a symbol\'s keyword lists it, under an app it names', () async {
    await start(apps: ['Degree Planner']);
    controller().setQuery('degree');

    final [app, symbol, ...] = state().results;
    expect(app.title, 'Degree Planner');
    expect(symbol.emoji, '°');

    controller().setQuery(':euro');
    await controller().openSelected();

    expect(fakes.clipboard.copied, ['€']);
    expect(fakes.window.pastes, 1);
  });

  test('with the web search offered, Enter on a word without a colon '
      'searches the web, symbols listed under it', () async {
    await start();
    container.read(settingsProvider.notifier).setWebOffer(true);

    for (final word in ['clock', 'for', 'weather', 'euro', 'plus']) {
      controller().setQuery(word);
      final enter = state().selectedResult!;
      expect(enter.kind, ResultKind.web, reason: word);
      expect(enter.action, isA<OpenUrl>(), reason: word);
      expect(
        state().results.where((r) => r.kind == ResultKind.emoji),
        isNotEmpty,
        reason: word,
      );
    }

    // Pasting one, even often, does not put it over the web search.
    for (var i = 0; i < 5; i++) {
      controller().setQuery('euro');
      controller().select(
        state().results.indexWhere((r) => r.kind == ResultKind.emoji),
      );
      await controller().openSelected();
    }
    expect(fakes.clipboard.copied, everyElement('€'));
    controller().setQuery('euro');
    expect(state().selectedResult!.kind, ResultKind.web);

    controller().setQuery(':heart:');
    await controller().openSelected();
    expect(fakes.clipboard.copied.last, '❤️');
  });

  test('with the web search not offered, a word without a colon never '
      'puts a symbol first', () async {
    await start(apps: ['Degree Planner']);
    container.read(settingsProvider.notifier).setWebOffer(false);

    for (final word in ['clock', 'for', 'weather', 'euro', 'plus']) {
      controller().setQuery(word);
      expect(state().selectedResult?.kind, isNot(ResultKind.emoji));
      await controller().openSelected();
    }
    expect(fakes.clipboard.copied, isEmpty);
    expect(fakes.window.pastes, 0);
    // Under something else, symbols are still listed.
    controller().setQuery('degree');
    final [app, symbol, ...] = state().results;
    expect(app.title, 'Degree Planner');
    expect(symbol.emoji, '°');
    // After a colon, one still comes first.
    controller().setQuery(':euro');
    expect(state().selectedResult!.emoji, '€');
  });

  test('with the web search not offered and only symbols found, Enter '
      'pastes nothing until one is chosen', () async {
    await start();
    container.read(settingsProvider.notifier).setWebOffer(false);

    controller().setQuery('euro');
    final rows = state().results;
    expect(rows, isNotEmpty);
    expect(rows.every((r) => r.kind == ResultKind.emoji), isTrue);
    expect(state().selectedResult, isNull);
    await controller().openSelected();
    expect(fakes.clipboard.copied, isEmpty);
    expect(fakes.window.pastes, 0);

    // Down chooses the first; then Enter pastes it.
    controller().move(1);
    expect(state().selectedResult!.emoji, '€');
    await controller().openSelected();
    expect(fakes.clipboard.copied, ['€']);
    expect(fakes.window.pastes, 1);

    // Up from none goes round to the last.
    controller().setQuery('arrow');
    controller().move(-1, wrap: true);
    expect(state().selected, state().results.length - 1);
  });

  test('with the web search not offered, a symbol that moves up into '
      'the place of a row that went is not chosen', () async {
    await start();
    container.read(settingsProvider.notifier).setWebOffer(false);
    fakes.switcher.open = [
      const OpenWindow(id: 1, title: 'Euro prices', program: 'X', path: ''),
    ];
    fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
    await pumpEventQueue();
    controller().setQuery('euro');
    expect(state().selectedResult!.title, 'Euro prices');

    // The window closed before Watson looked again.
    fakes.switcher.open = [];
    fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
    controller().setQuery('euro');
    await pumpEventQueue();

    expect(state().results.first.emoji, '€');
    expect(state().selectedResult, isNull);
    await controller().openSelected();
    expect(fakes.clipboard.copied, isEmpty);
  });

  test('with the web search not offered, files found later go into the '
      'list and leave a chosen symbol chosen', () async {
    for (final choose in [false, true]) {
      await start();
      container.read(settingsProvider.notifier).setWebOffer(false);
      fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
      await pumpEventQueue();
      controller().setQuery('euro');
      if (choose) controller().move(1);
      expect(state().selectedResult?.emoji, choose ? '€' : null);

      fakes.files.files = [r'C:\d\euro.txt'];
      await controller().scanFiles();
      await pumpEventQueue();

      // The file is listed above the symbols even with none chosen.
      expect(state().results.first.title, 'euro.txt', reason: '$choose');
      final chosen = state().selectedResult!;
      expect(chosen.emoji ?? chosen.title, choose ? '€' : 'euro.txt');
    }
  });

  test('what is pasted often comes first', () async {
    await start();
    controller().setQuery(':thumbs');
    expect(state().results.first.emoji, '👍');
    controller().select(1);
    final down = state().selectedResult!.emoji;
    for (var i = 0; i < 3; i++) {
      controller().setQuery(':thumbs');
      controller().select(1);
      await controller().openSelected();
    }

    controller().setQuery(':thumbs');
    expect(state().results.first.emoji, down);
  });

  test('with no table read, the bar finds the rest as before', () async {
    fakes = Fakes(apps: ['Euro Truck'])..emoji = EmojiTable.empty;
    container = ProviderContainer(overrides: fakes.overrides);
    addTearDown(container.dispose);
    await controller().start();

    controller().setQuery('euro');
    expect([for (final r in state().results) r.title], ['Euro Truck']);
    controller().setQuery(':smile');
    expect(state().results.where((r) => r.kind == ResultKind.emoji), isEmpty);
  });
}
