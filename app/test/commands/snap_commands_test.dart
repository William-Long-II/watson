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
  });

  test('with one screen there is no next one', () {
    expect(titles('next screen', screens: 1), isEmpty);
    expect(titles('left', screens: 1), ['Left Half']);
  });

  test('the window the bar was opened over is the one moved', () async {
    final fakes = Fakes(apps: const []);
    final container = ProviderContainer(overrides: fakes.overrides);
    addTearDown(container.dispose);
    final controller = container.read(barControllerProvider.notifier);
    await controller.start();
    controller.setQuery('left');
    final row = container.read(barControllerProvider).selectedResult!;
    expect(row.action.label, 'Left half');

    await controller.openSelected();

    expect(fakes.window.hides, 1);
    expect(fakes.switcher.changed, [(null, WindowChange.leftHalf)]);
  });
}
