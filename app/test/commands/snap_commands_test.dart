import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/commands/commands_source.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/state/bar_controller.dart';

import '../support/fakes.dart';

void main() {
  List<String> titles(String query, {int screens = 2}) => [
    for (final result in CommandsSource(
      clipboardHistory: false,
      screens: () => screens,
    ).search(query))
      result.title,
  ];

  test('each place is found by the word a person would type', () {
    expect(titles('left'), ['Left Half']);
    expect(titles('right'), ['Right Half']);
    expect(titles('max'), ['Maximise Window']);
    expect(titles('centre'), ['Centre Window']);
    expect(titles('center'), ['Centre Window']);
    expect(titles('next screen'), ['Next Screen']);
  });

  test('only from the start of a word', () {
    expect(titles('gh'), isEmpty);
    expect(titles('ight'), isEmpty);
    // Only the first word: the rest may be letters along the title.
    expect(titles('left alf'), ['Left Half']);
  });

  test('with one screen there is no next one', () {
    expect(titles('next screen', screens: 1), isEmpty);
    expect(titles('left', screens: 1), ['Left Half']);
  });

  Future<(ProviderContainer, BarController)> bar(Fakes fakes) async {
    final container = ProviderContainer(overrides: fakes.overrides);
    addTearDown(container.dispose);
    final controller = container.read(barControllerProvider.notifier);
    await controller.start();
    return (container, controller);
  }

  test('each row does its own change to the window the bar was over', () async {
    const rows = {
      'left': ('Left half', WindowChange.leftHalf),
      'right': ('Right half', WindowChange.rightHalf),
      'maximize': ('Maximise', WindowChange.maximise),
      'center': ('Centre', WindowChange.centre),
      'next screen': ('Move to next screen', WindowChange.nextScreen),
    };
    for (final MapEntry(key: typed, value: (label, change)) in rows.entries) {
      final fakes = Fakes()..screens = 2;
      final (container, controller) = await bar(fakes);
      controller.setQuery(typed);
      final row = container.read(barControllerProvider).selectedResult!;
      expect(row.action.label, label, reason: typed);
      expect(row.remembered, isTrue, reason: typed);

      await controller.openSelected();

      expect(fakes.window.hides, 1, reason: typed);
      expect(fakes.switcher.changed, [(null, change)], reason: typed);
    }
  });

  test('the bar offers Next Screen only with more than one screen', () async {
    for (final (screens, offered) in [(1, false), (2, true), (0, true)]) {
      final (container, controller) = await bar(Fakes()..screens = screens);
      controller.setQuery('next screen');
      expect(
        [for (final r in container.read(barControllerProvider).results) r.title]
            .contains('Next Screen'),
        offered,
        reason: '$screens screens',
      );
    }
  });

  test('an app named as well comes first', () async {
    final (container, controller) = await bar(
      Fakes(apps: const ['Left 4 Dead', 'Right Brain']),
    );
    for (final (typed, app) in [
      ('left', 'Left 4 Dead'),
      ('right', 'Right Brain'),
    ]) {
      controller.setQuery(typed);
      expect(container.read(barControllerProvider).selectedResult!.title, app);
    }
  });
}
