import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/calc/currency.dart';
import 'package:watson/calc/currency_rates.dart';
import 'package:watson/search/result.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/settings.dart';

import '../support/fakes.dart';

const ecb = '''<?xml version="1.0" encoding="UTF-8"?>
<gesmes:Envelope xmlns:gesmes="http://www.gesmes.org/xml/2002-08-01">
  <Cube>
    <Cube time='2026-12-07'>
      <Cube currency='USD' rate='1.25'/>
      <Cube currency='JPY' rate='160.00'/>
      <Cube currency='GBP' rate='0.80'/>
    </Cube>
  </Cube>
</gesmes:Envelope>''';

void main() {
  final fetched = DateTime(2026, 12, 7, 18);
  final rates = Rates.fromEcb(ecb, fetched)!;

  group('the rates file', () {
    test('is read for its day and each rate against the euro', () {
      expect(rates.day, DateTime(2026, 12, 7));
      expect(rates.perEuro, {'EUR': 1.0, 'USD': 1.25, 'JPY': 160, 'GBP': 0.8});
    });

    test('anything else is not taken for rates', () {
      expect(
        Rates.fromEcb('<html>Service unavailable</html>', fetched),
        isNull,
      );
      expect(Rates.fromEcb("<Cube time='2026-12-07'></Cube>", fetched), isNull);
      final zero = Rates.fromEcb(ecb.replaceFirst("'0.80'", "'0.0'"), fetched)!;
      expect(zero.perEuro.containsKey('GBP'), isFalse);
    });

    test('names the currencies Watson knows, and no others', () {
      // A copy of the bank's file as it was on 2026-12-24. When the bank
      // adds or drops a currency, save the file again and change
      // currencyCodes to match.
      final saved = File('test/calc/ecb_daily.xml').readAsStringSync();
      final bank = Rates.fromEcb(saved, fetched)!;
      expect(bank.perEuro.keys.toSet(), currencyCodes);
    });

    test('kept as it was fetched, and nothing else read back', () {
      final back = Rates.fromJson(rates.toJson())!;
      expect(back.day, rates.day);
      expect(back.fetched, rates.fetched);
      expect(back.perEuro, rates.perEuro);
      expect(Rates.fromJson('{"day": 3}'), isNull);
      expect(Rates.fromJson('not json'), isNull);
      final odd = Rates.fromJson(
        '{"day": "2026-12-07", "fetched": "2026-12-07T18:00:00.000",'
        ' "perEuro": {"EUR": 1, "USD": -1.2, "GBP": 0, "JPY": 160}}',
      )!;
      expect(odd.perEuro, {'EUR': 1.0, 'JPY': 160.0});
    });
  });

  group('a conversion', () {
    test('is read with a code or a symbol, and "to" or "in"', () {
      expect(readCurrency('100 USD to EUR'), (
        amount: 100.0,
        from: 'USD',
        to: 'EUR',
      ));
      expect(readCurrency('€20 in gbp'), (
        amount: 20.0,
        from: 'EUR',
        to: 'GBP',
      ));
      expect(readCurrency(r'$5 to jpy'), (amount: 5.0, from: 'USD', to: 'JPY'));
      expect(readCurrency('1,000 gbp to usd')?.amount, 1000);
      expect(readCurrency('(2 + 3) usd to eur')?.amount, 5);
    });

    test('is not what says nothing of a currency, or two things', () {
      expect(readCurrency('100 to eur'), isNull);
      expect(readCurrency('€20 usd to eur'), isNull);
      expect(readCurrency('100 xyz to eur'), isNull);
      expect(readCurrency('100 usd to xyz'), isNull);
      expect(readCurrency('10 km to mi'), isNull);
      expect(readCurrency('usd to eur'), isNull);
      // Not fifteen, and not one and a half: it is not said which.
      expect(readCurrency('1,5 usd to eur'), isNull);
      expect(readCurrency('1,50 usd to eur'), isNull);
      expect(readCurrency('1,5000 usd to eur'), isNull);
      expect(readCurrency('12,345,678.9 usd to eur')?.amount, 12345678.9);
    });

    test('goes through the euro', () {
      final money = convertCurrency('100 usd to gbp', rates)!;
      expect(money.value, closeTo(64, 1e-9));
      expect(money.code, 'GBP');
      expect(money.fromValue, 100);
      expect(money.fromCode, 'USD');
      expect(
        convertCurrency('10 eur to usd', rates)!.value,
        closeTo(12.5, 1e-9),
      );
    });

    test('of a currency the rates leave out is not made', () {
      expect(convertCurrency('100 usd to chf', rates), isNull);
    });

    test('is written as money', () {
      expect(formatMoney(64), '64.00');
      expect(formatMoney(1234.5), '1,234.50');
      expect(formatMoney(1234.5, grouped: false), '1234.50');
      expect(formatMoney(0.0071234), '0.00712');
      expect(formatMoney(-3.333), '-3.33');
      expect(formatDay(DateTime(2026, 12, 7)), '7 Dec 2026');
    });
  });

  group('the rates kept', () {
    late DateTime now;
    late FakeRatesFeed feed;
    late Directory folder;
    CurrencyRates kept() => CurrencyRates(
      feed: feed,
      file: File('${folder.path}${Platform.pathSeparator}rates.json'),
      now: () => now,
    );

    setUp(() {
      now = fetched;
      feed = FakeRatesFeed()..xml = ecb;
      folder = Directory.systemTemp.createTempSync('watson_rates');
      addTearDown(() => folder.deleteSync(recursive: true));
    });

    test('are fetched only once a conversion asks', () async {
      final store = kept();
      expect(await store.fetchIfWanted(), isFalse);
      expect(feed.asked, 0);

      store.want();
      expect(await store.fetchIfWanted(), isTrue);
      expect(feed.asked, 1);
      expect(store.rates!.perEuro['USD'], 1.25);
    });

    test('at most once a day', () async {
      final store = kept();
      store.want();
      await store.fetchIfWanted();

      now = fetched.add(const Duration(hours: 23));
      store.want();
      expect(await store.fetchIfWanted(), isFalse);
      expect(feed.asked, 1);

      now = fetched.add(const Duration(days: 1));
      store.want();
      expect(await store.fetchIfWanted(), isTrue);
      expect(feed.asked, 2);
    });

    test('with the clock set back, are fetched again', () async {
      final store = kept();
      store.want();
      await store.fetchIfWanted();

      now = fetched.subtract(const Duration(days: 2));
      store.want();
      expect(await store.fetchIfWanted(), isTrue);
      expect(feed.asked, 2);
    });

    test('asked for twice at once are fetched once', () async {
      final store = kept();
      store.want();
      final first = store.fetchIfWanted();
      store.want();
      final second = store.fetchIfWanted();
      expect(await first, isTrue);
      expect(await second, isTrue);
      expect(feed.asked, 1);
    });

    test('offline, are asked for again only after a while', () async {
      feed.xml = null;
      final store = kept();
      store.want();
      expect(await store.fetchIfWanted(), isFalse);
      expect(store.rates, isNull);

      now = fetched.add(const Duration(minutes: 59));
      store.want();
      await store.fetchIfWanted();
      expect(feed.asked, 1);

      feed.xml = ecb;
      now = fetched.add(CurrencyRates.retry);
      store.want();
      expect(await store.fetchIfWanted(), isTrue);
      expect(feed.asked, 2);
    });

    test('are read back when Watson starts again, offline', () async {
      final first = kept();
      first.want();
      await first.fetchIfWanted();

      feed.xml = null;
      final again = kept();
      expect(again.rates!.day, DateTime(2026, 12, 7));
      expect(again.rates!.perEuro, rates.perEuro);
    });

    test('a file that cannot be read is no rates', () {
      File('${folder.path}${Platform.pathSeparator}rates.json')
          .writeAsStringSync('{broken');
      expect(kept().rates, isNull);
    });
  });

  group('in the bar', () {
    Future<(ProviderContainer, BarController)> bar(Fakes fakes) async {
      final container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      final controller = container.read(barControllerProvider.notifier);
      await controller.start();
      return (container, controller);
    }

    test(
      'the answer comes once the rates do, and says how old they are',
      () async {
        final fakes = Fakes(now: () => fetched)..ratesFeed.xml = ecb;
        final (container, controller) = await bar(fakes);

        controller.setQuery('100 usd to gbp');
        expect(container.read(barControllerProvider).results, isEmpty);
        await pumpEventQueue();

        final row = container.read(barControllerProvider).selectedResult!;
        expect(row.title, '64.00 GBP');
        expect(row.subtitle, '100.00 USD · rates of 7 Dec 2026');
        expect(fakes.ratesFeed.asked, 1);

        await controller.openSelected();
        expect(fakes.clipboard.copied, ['64.00']);
      },
    );

    test(
      'a day on, the rates are fetched again and say their own day',
      () async {
        var now = fetched;
        final fakes = Fakes(now: () => now)..ratesFeed.xml = ecb;
        final (container, controller) = await bar(fakes);
        controller.setQuery('100 usd to gbp');
        await pumpEventQueue();

        // Offline the next day: the kept rates, still of their own day.
        now = fetched.add(const Duration(days: 1));
        fakes.ratesFeed.xml = null;
        controller.setQuery('');
        controller.setQuery('100 usd to gbp');
        await pumpEventQueue();
        var row = container.read(barControllerProvider).selectedResult!;
        expect(row.subtitle, '100.00 USD · rates of 7 Dec 2026');
        expect(fakes.ratesFeed.asked, 2);

        // Back online the day after: the rates of the day they were set.
        now = fetched.add(const Duration(days: 2));
        fakes.ratesFeed.xml = ecb
            .replaceFirst('2026-12-07', '2026-12-08')
            .replaceFirst("'0.80'", "'0.90'");
        controller.setQuery('');
        controller.setQuery('100 usd to gbp');
        await pumpEventQueue();
        row = container.read(barControllerProvider).selectedResult!;
        expect(row.title, '72.00 GBP');
        expect(row.subtitle, '100.00 USD · rates of 8 Dec 2026');
        expect(fakes.ratesFeed.asked, 3);
      },
    );

    test('typed on before the rates come, what is typed now stays', () async {
      final fakes = Fakes(now: () => fetched)..ratesFeed.xml = ecb;
      final (container, controller) = await bar(fakes);

      controller.setQuery('100 usd to gbp');
      controller.setQuery('2 + 2');
      await pumpEventQueue();

      final state = container.read(barControllerProvider);
      expect(state.query, '2 + 2');
      expect(state.results.first.title, '4');
    });

    test('with no rates and no way to fetch them, nothing is said', () async {
      final fakes = Fakes(now: () => fetched);
      final (container, controller) = await bar(fakes);

      controller.setQuery('100 usd to gbp');
      await pumpEventQueue();

      expect(container.read(barControllerProvider).results, isEmpty);
      expect(fakes.ratesFeed.asked, 1);
    });

    test('turned off in Settings, neither fetched nor answered', () async {
      final fakes = Fakes(now: () => fetched)..ratesFeed.xml = ecb;
      fakes.settings.write(const Settings(currencyRates: false));
      final (container, controller) = await bar(fakes);

      controller.setQuery('100 usd to gbp');
      await pumpEventQueue();

      expect([
        for (final r in container.read(barControllerProvider).results) r.kind,
      ], isNot(contains(ResultKind.calculator)));
      expect(fakes.ratesFeed.asked, 0);
      expect(Settings.fromJson(const {}).currencyRates, isTrue);
      expect(
        Settings.fromJson(const Settings(currencyRates: false).toJson())
            .currencyRates,
        isFalse,
      );
    });

    test('other words never reach out for rates', () async {
      final fakes = Fakes(now: () => fetched)..ratesFeed.xml = ecb;
      final (container, controller) = await bar(fakes);

      controller.setQuery('10 in to cm');
      await pumpEventQueue();
      controller.setQuery('2 + 2');
      await pumpEventQueue();

      expect(container.read(barControllerProvider).results.first.title, '4');
      expect(fakes.ratesFeed.asked, 0);
    });
  });
}
