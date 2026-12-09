import 'package:flutter_test/flutter_test.dart';
import 'package:watson/calc/calculator_source.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:watson/calc/dates.dart';
import 'package:watson/search/result.dart';
import 'package:watson/state/bar_controller.dart';

import '../support/fakes.dart';

void main() {
  // A Tuesday.
  final today = DateTime(2026, 12, 8, 15, 30);

  DateAnswer? answer(
    String input, [
    DateOrder order = DateOrder.dayMonthYear,
  ]) => answerDate(input, today: today, order: order);
  String? title(String input, [DateOrder order = DateOrder.dayMonthYear]) =>
      answer(input, order)?.title;

  test('a span added to or taken from a day', () {
    expect(answer('today + 45d'), (
      title: 'Friday 22 January 2027',
      subtitle: 'Tuesday 8 December 2026 + 45 d',
      copy: '2027-01-22',
    ));
    expect(title('2026-12-08 - 90 days'), 'Wednesday 9 September 2026');
    expect(title('tomorrow + 1 week'), 'Wednesday 16 December 2026');
    expect(title('yesterday-2w'), 'Monday 23 November 2026');
    expect(title('today + 3 years'), 'Saturday 8 December 2029');
  });

  test('a month on from its last days is the last of the next', () {
    expect(answer('2027-01-31 + 1 month')!.copy, '2027-02-28');
    expect(answer('2024-02-29 + 1 year')!.copy, '2025-02-28');
    expect(answer('2026-03-31 - 1 mo')!.copy, '2026-02-28');
  });

  test('days until and since, either way round', () {
    expect(answer('days until 2027-03-01'), (
      title: '83 days',
      subtitle: 'until Monday 1 March 2027',
      copy: '83',
    ));
    expect(answer('days since 2026-12-01'), (
      title: '7 days',
      subtitle: 'since Tuesday 1 December 2026',
      copy: '7',
    ));
    expect(answer('days until 2026-12-01')!.title, '7 days ago');
    expect(answer('days until 2026-12-01')!.copy, '7');
    expect(answer('days since 2026-12-15')!.copy, '7');
    expect(answer('days from tomorrow'), isNull);
    expect(title('days since 2026-12-15'), 'in 7 days');
    expect(title('days until tomorrow'), '1 day');
    expect(title('days until today'), 'Today');
    expect(title('days till 2026-12-15'), '7 days');
    expect(title('days to 2026-12-15'), '7 days');
    // Across the clocks going forward: days are counted, not hours.
    expect(title('days until 2027-04-01'), '114 days');
    expect(title('2027-11-15 - 2027-10-15'), '31 days');
  });

  test('two days apart', () {
    expect(answer('2027-03-01 - today'), (
      title: '83 days',
      subtitle: 'from Tuesday 8 December 2026 to Monday 1 March 2027',
      copy: '83',
    ));
    expect(title('2026-12-01 - 2026-12-08'), '-7 days');
  });

  test('the weekday of a day', () {
    expect(answer('weekday of 2027-01-01'), (
      title: 'Friday',
      subtitle: 'Friday 1 January 2027',
      copy: 'Friday',
    ));
    expect(title('day of today'), 'Tuesday');
  });

  test('a day written as the locale writes it', () {
    expect(title('weekday of 1/2/2027', DateOrder.monthDayYear), 'Saturday');
    expect(title('weekday of 1/2/2027'), 'Monday');
    expect(title('8.12.2026'), 'Tuesday 8 December 2026');
    expect(
      title('12/08/2026', DateOrder.monthDayYear),
      'Tuesday, December 8, 2026',
    );
    expect(title('2027/1/2', DateOrder.yearMonthDay), '2027-01-02 (Saturday)');
    // ISO is ISO whatever the locale.
    expect(answer('2027-01-02', DateOrder.monthDayYear)!.copy, '2027-01-02');
  });

  test('the locale says which order', () {
    expect(DateOrder.of('en_US'), DateOrder.monthDayYear);
    expect(DateOrder.of('en_US.UTF-8'), DateOrder.monthDayYear);
    expect(DateOrder.of('en-GB'), DateOrder.dayMonthYear);
    expect(DateOrder.of('de_DE'), DateOrder.dayMonthYear);
    expect(DateOrder.of('ja_JP'), DateOrder.yearMonthDay);
    expect(DateOrder.of('C'), DateOrder.dayMonthYear);
    expect(DateOrder.of('en-Latn-US'), DateOrder.monthDayYear);
    expect(DateOrder.of('zh-Hans-CN'), DateOrder.yearMonthDay);
    expect(DateOrder.of('sv_SE'), DateOrder.yearMonthDay);
    expect(DateOrder.of('en-CA'), DateOrder.yearMonthDay);
    expect(DateOrder.of('fr_CA'), DateOrder.yearMonthDay);
    expect(DateOrder.of('fr_FR'), DateOrder.dayMonthYear);
    expect(DateOrder.of('es_US'), DateOrder.dayMonthYear);
  });

  test('anything else is not a date', () {
    expect(answer('2027-02-30'), isNull);
    expect(answer('1/2/27'), isNull);
    expect(answer('today + 3 parsecs'), isNull);
    expect(answer('today + 45'), isNull);
    expect(answer('days until christmas'), isNull);
    expect(answer('10-2-3'), isNull);
    // Past any calendar this reads, rather than an error from DateTime.
    expect(answer('today + 100000000d'), isNull);
    expect(answer('today + 99999999999 years'), isNull);
    expect(answer('today + 9000000 months'), isNull);
    expect(answer('today - 8000 years'), isNull);
    expect(answer('1500-05-03'), isNull);
    expect(answer('today'), isNull);
    expect(answer('1 2 2026'), isNull);
  });

  group('in the bar', () {
    test("counts from the bar's today, in the locale's order", () async {
      // Not this machine's today, so the bar's own clock cannot pass.
      final fakes = Fakes(now: () => DateTime(2030, 6, 3, 9))
        ..dateOrder = DateOrder.monthDayYear;
      final container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      final controller = container.read(barControllerProvider.notifier);
      await controller.start();
      String first(String query) {
        controller.setQuery(query);
        return container.read(barControllerProvider).results.first.title;
      }

      expect(first('today + 1d'), 'Tuesday, June 4, 2030');
      expect(first('weekday of 1/2/2027'), 'Saturday');
    });
  });

  group('in the calculator', () {
    final source = CalculatorSource(now: () => today);
    List<String> titles(String query) => [
      for (final result in source.search(query)) result.title,
    ];

    test('a date alone is its day, not a sum, and copies as ISO', () {
      expect(titles('2027-01-01'), ['Friday 1 January 2027']);
      expect(
        source.search('8.12.2026').single.action,
        isA<CopyText>().having((a) => a.text, 'text', '2026-12-08'),
      );
    });

    test('a day no calendar has is nothing, not a sum', () {
      expect(titles('2027-02-30'), isEmpty);
      expect(titles('10-2-3'), ['5']);
      // Sums that only look like dates stay sums.
      expect(titles('1500/5/3'), ['100']);
      expect(titles('1000/10/10'), ['10']);
      expect(titles('100/5/2000'), ['0.01']);
    });

    test('Enter copies the day as ISO', () {
      expect(
        source.search('today + 1d').single.action,
        isA<CopyText>().having((a) => a.text, 'text', '2026-12-09'),
      );
    });
  });
}
