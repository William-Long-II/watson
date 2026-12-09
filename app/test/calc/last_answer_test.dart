import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/calc/calculator_source.dart';
import 'package:watson/calc/expression.dart';
import 'package:watson/search/result.dart';
import 'package:watson/state/bar_controller.dart';

import '../support/fakes.dart';

void main() {
  test('ans is the last answer, when there is one', () {
    expect(evaluate('ans * 2', ans: 21), 42);
    expect(evaluate('sqrt(ans) + ANS', ans: 16), 20);
    expect(evaluate('ans * 2'), isNull);
    // Alone it is a word on the way to an app's name, as pi is.
    expect(evaluate('ans', ans: 5), isNull);
    expect(evaluate('answer * 2', ans: 5), isNull);
  });

  group('the calculator', () {
    List<(String, String?)> rows(String query, {double? ans = 12}) => [
      for (final row in CalculatorSource(lastAnswer: () => ans).search(query))
        (row.title, row.subtitle),
    ];

    test('carries on from the last answer after an operator', () {
      expect(rows('* 2'), [('24', 'ans * 2 · ans = 12')]);
      expect(rows('/4'), [('3', 'ans /4 · ans = 12')]);
      expect(rows('+ 1'), [('13', 'ans + 1 · ans = 12')]);
      expect(rows('^ 2'), [('144', 'ans ^ 2 · ans = 12')]);
      expect(rows('× 3').single.$1, '36');
      expect(rows('mod 5').single.$1, '2');
      expect(rows('mod(5)').single.$1, '2');
      expect(rows('MOD 5').single.$1, '2');
      expect(rows('ANS+1'), [('13', 'ANS+1 · ans = 12')]);
      expect(rows('ans in hex'), [('0xC', 'ans · ans = 12')]);
      expect(rows('255 in hex'), [('0xFF', '255')]);
      expect(rows('255 in hex', ans: null), [('0xFF', '255')]);
      expect(rows('2 * 3'), [('6', '2 * 3')]);
      expect(rows('* 2 in binary').single.$1, '0b11000');
    });

    test('a minus is still a negative number', () {
      expect(rows('-3 + 1'), [('-2', '-3 + 1')]);
    });

    test('nothing to carry on from, or not an operator', () {
      expect(rows('* 2', ans: null), isEmpty);
      expect(rows('ans + 1', ans: null), isEmpty);
      expect(rows('mode'), isEmpty);
      expect(rows('/usr/bin'), isEmpty);
      expect(rows('2 + 2'), [('4', '2 + 2')]);
    });
  });

  test('in the bar, a copied answer is the next ans', () async {
    final fakes = Fakes();
    final container = ProviderContainer(overrides: fakes.overrides);
    addTearDown(container.dispose);
    final controller = container.read(barControllerProvider.notifier);
    await controller.start();
    String first() => container.read(barControllerProvider).results.first.title;

    controller.setQuery('* 2');
    expect(container.read(barControllerProvider).results, isEmpty);

    controller.setQuery('6 * 7');
    await controller.openSelected();
    expect(fakes.clipboard.copied.last, '42');
    controller.setQuery('* 2');
    expect(first(), '84');

    // An answer copied as 3e20 too.
    controller.setQuery('10^20 * 3');
    await controller.openSelected();
    expect(fakes.clipboard.copied.last, '3e20');
    controller.setQuery('* 2');
    expect(first(), '6e20');

    // A copied base keeps its value; a copied date is not a number.
    controller.setQuery('255 in hex');
    await controller.openSelected();
    controller.setQuery('ans + 1');
    expect(first(), '256');
    controller.setQuery('2027-01-01');
    await controller.openSelected();
    controller.setQuery('ans + 1');
    expect(first(), '256');

    // Only what the calculator answered.
    await controller.run(
      const SearchResult(
        id: 'note',
        title: '99',
        kind: ResultKind.clipboard,
        action: CopyText('99'),
        score: 0,
        remembered: false,
      ),
      const CopyText('99'),
    );
    controller.setQuery('ans + 1');
    expect(first(), '256');
  });
}
