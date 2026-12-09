import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/calc/dates.dart';
import 'package:watson/calc/tzif.dart';
import 'package:watson/calc/zones.dart';
import 'package:watson/platform/windows/icu_zones.dart';
import 'package:watson/state/bar_controller.dart';

import '../support/fakes.dart';

void main() {
  final winter = DateTime.utc(2026, 12, 8, 15, 30);
  final summer = DateTime.utc(2026, 7, 1, 12);
  final zones = FakeZoneData()..loaded = true;

  TimeAnswer? answer(
    String input, {
    DateTime? now,
    DateOrder order = DateOrder.dayMonthYear,
  }) => answerTime(input, zones: zones, now: now ?? winter, order: order);

  group('a time somewhere', () {
    test('now, in a city', () {
      expect(answer('time in Tokyo'), (
        title: '00:30 tomorrow in Tokyo',
        subtitle: 'Wednesday, UTC+9',
        copy: '00:30',
      ));
      expect(answer('now in kolkata')!.title, '21:00 in Kolkata');
      expect(answer('time in new york')!.title, '10:30 in New York');
      expect(answer('time in Europe/London')!.title, '15:30 in London');
    });

    test('a time in one place, told in another', () {
      expect(answer('3pm PST in London'), (
        title: '23:00 in London',
        subtitle: 'Tuesday, UTC · from 15:00 PST',
        copy: '23:00',
      ));
      expect(answer('11pm utc in tokyo')!.title, '08:00 tomorrow in Tokyo');
      expect(answer('midnight london to kolkata')!.title, '05:30 in Kolkata');
      expect(answer('9:30 a.m. tokyo in london')!.title, '00:30 in London');
      expect(answer('noon kolkata in new york')!.title, '01:30 in New York');
    });

    test('summer time where the place keeps it', () {
      expect(
        answer('9am new york to london', now: summer)!.title,
        '14:00 in London',
      );
      expect(answer('9am new york to london')!.title, '14:00 in London');
      expect(
        answer('noon et in london', now: summer)!.subtitle,
        'Wednesday, UTC+1 · from 12:00 ET',
      );
      expect(answer('time in london', now: summer)!.title, '13:00 in London');
    });

    test('a time just after the clocks go forward', () {
      // New York's clocks go from 2am to 3am at 07:00 UTC on 8 March.
      expect(
        answer(
          '3am new york in london',
          now: DateTime.utc(2026, 3, 8, 12),
        )!.title,
        '07:00 in London',
      );
    });

    test('a fixed offset', () {
      expect(answer('now in utc+5:30')!.title, '21:00 in UTC+5:30');
      expect(answer('now in gmt-3')!.subtitle, 'Tuesday, UTC−3');
      // Two days on, the weekday is named.
      expect(
        answer('11pm utc-12 in utc+14')!.title,
        '01:00 Thursday in UTC+14',
      );
      expect(answer('now in utc+15'), isNull);
    });

    test('in twelve hours where the locale writes dates month first', () {
      expect(
        answer('3pm pst in new york', order: DateOrder.monthDayYear)!.title,
        '6:00 PM in New York',
      );
      expect(
        answer('time in tokyo', order: DateOrder.monthDayYear)!.copy,
        '12:30 AM',
      );
    });

    test('from here, the clock this computer keeps', () {
      final here = DateTime(2026, 12, 8, 15);
      final london = answer('3pm in london', now: here)!;
      final utc = here.toUtc();
      expect(
        london.title,
        startsWith('${utc.hour.toString().padLeft(2, '0')}:00'),
      );
      expect(london.subtitle, endsWith('from 15:00 here'));
    });

    test('anything else is not a time, or not a place known', () {
      expect(answer('time in Atlantis'), isNull);
      expect(answer('3pm in nowhere'), isNull);
      expect(answer('3pm atlantis in london'), isNull);
      expect(answer('25:00 in tokyo'), isNull);
      expect(answer('13pm in tokyo'), isNull);
      expect(answer('3:75 in tokyo'), isNull);
      for (final other in [
        '3 in to cm',
        '10 km to mi',
        'time',
        '2 + 2',
        '100 usd to eur',
        'days until 2027-01-01',
      ]) {
        expect(asksTime(other), isFalse, reason: other);
      }
    });

    test('nothing is told while the zones are not loaded', () {
      expect(
        answerTime(
          'time in tokyo',
          zones: FakeZoneData(),
          now: winter,
          order: DateOrder.dayMonthYear,
        ),
        isNull,
      );
    });
  });

  group('a POSIX rule', () {
    Duration at(String rule, DateTime utc) =>
        PosixRule.parse(rule)!.offsetAt(utc);

    test('northern summer time starts and ends on the hour it says', () {
      const pacific = 'PST8PDT,M3.2.0,M11.1.0';
      expect(
        at(pacific, DateTime.utc(2026, 3, 8, 9, 59)),
        const Duration(hours: -8),
      );
      expect(
        at(pacific, DateTime.utc(2026, 3, 8, 10)),
        const Duration(hours: -7),
      );
      expect(
        at(pacific, DateTime.utc(2026, 11, 1, 8, 59)),
        const Duration(hours: -7),
      );
      expect(
        at(pacific, DateTime.utc(2026, 11, 1, 9)),
        const Duration(hours: -8),
      );

      const london = 'GMT0BST,M3.5.0/1,M10.5.0';
      expect(at(london, DateTime.utc(2026, 3, 29, 0, 59)), Duration.zero);
      expect(
        at(london, DateTime.utc(2026, 3, 29, 1)),
        const Duration(hours: 1),
      );
      expect(at(london, DateTime.utc(2026, 10, 25, 1)), Duration.zero);
    });

    test('a change before midnight, or after the day it names', () {
      // Nuuk changes at 01:00 UTC on the last Sunday of March: -1 on -2's
      // clock; Jerusalem at 02:00 the Friday before, written 26 hours on.
      const nuuk = '<-02>2<-01>,M3.5.0/-1,M10.5.0/0';
      expect(
        at(nuuk, DateTime.utc(2026, 3, 29, 0, 59)),
        const Duration(hours: -2),
      );
      expect(at(nuuk, DateTime.utc(2026, 3, 29, 1)), const Duration(hours: -1));
      const jerusalem = 'IST-2IDT,M3.4.4/26,M10.5.0';
      expect(
        at(jerusalem, DateTime.utc(2026, 3, 26, 23, 59)),
        const Duration(hours: 2),
      );
      expect(
        at(jerusalem, DateTime.utc(2026, 3, 27)),
        const Duration(hours: 3),
      );
    });

    test('southern summer time spans the new year', () {
      const sydney = 'AEST-10AEDT,M10.1.0,M4.1.0/3';
      expect(at(sydney, DateTime.utc(2026, 1, 15)), const Duration(hours: 11));
      expect(at(sydney, DateTime.utc(2026, 7, 15)), const Duration(hours: 10));
    });

    test('no summer time, and names in angle brackets', () {
      expect(at('<+0530>-5:30', winter), const Duration(hours: 5, minutes: 30));
      expect(at('<-03>3', winter), const Duration(hours: -3));
      expect(at('JST-9', summer), const Duration(hours: 9));
    });

    test('a rule this does not read', () {
      expect(PosixRule.parse('EST5EDT,J60,J300'), isNull);
      expect(PosixRule.parse(''), isNull);
    });
  });

  group('a TZif file', () {
    /// Version 2: an empty first block, then two changes and a rule.
    Uint8List file({
      String footer = 'GMT0BST,M3.5.0/1,M10.5.0',
      List<int> changes = const [0, 1000000],
    }) {
      final out = BytesBuilder();
      void header(List<int> counts) {
        out.add('TZif2'.codeUnits);
        out.add(List.filled(15, 0));
        for (final count in counts) {
          out.add((ByteData(4)..setUint32(0, count)).buffer.asUint8List());
        }
      }

      header([0, 0, 0, 0, 1, 4]);
      out.add([0, 0, 0, 0, 0, 0]);
      out.add('LMT\x00'.codeUnits);
      header([0, 0, 0, changes.length, 2, 8]);
      for (final change in changes) {
        out.add((ByteData(8)..setInt64(0, change)).buffer.asUint8List());
      }
      // Summer from the first change, then each in turn.
      out.add([for (var i = 0; i < changes.length; i++) (i + 1) % 2]);
      for (final (offset, summer) in [(0, 0), (3600, 1)]) {
        out.add((ByteData(4)..setInt32(0, offset)).buffer.asUint8List());
        out.add([summer, 0]);
      }
      out.add('GMT\x00BST\x00'.codeUnits);
      out.add('\n$footer\n'.codeUnits);
      return out.toBytes();
    }

    test('its changes, and its rule after the last', () {
      final zone = Zone.parse(file())!;
      DateTime seconds(int s) =>
          DateTime.fromMillisecondsSinceEpoch(s * 1000, isUtc: true);
      expect(zone.offsetAt(seconds(-5)), Duration.zero);
      expect(zone.offsetAt(seconds(10)), const Duration(hours: 1));
      expect(zone.offsetAt(seconds(1000001)), Duration.zero);
      expect(zone.offsetAt(summer), const Duration(hours: 1));
      expect(zone.offsetAt(winter), Duration.zero);
    });

    test('a time between earlier changes', () {
      final zone = Zone.parse(
        file(changes: [0, 100, 200, 300, 400, 500, 600, 700]),
      )!;
      DateTime seconds(int s) =>
          DateTime.fromMillisecondsSinceEpoch(s * 1000, isUtc: true);
      for (final (at, summer) in [
        (50, true),
        (150, false),
        (299, true),
        (300, false),
        (450, true),
        (650, true),
        (750, false),
      ]) {
        final expected = summer ? const Duration(hours: 1) : Duration.zero;
        expect(zone.offsetAt(seconds(at)), expected, reason: '$at');
      }
    });

    test('without a rule, the last change holds', () {
      final zone = Zone.parse(file(footer: ''))!;
      expect(zone.offsetAt(summer), Duration.zero);
    });

    test('anything else is not one', () {
      expect(Zone.parse(Uint8List.fromList('not a zone'.codeUnits)), isNull);
      expect(Zone.parse(file().sublist(0, 60)), isNull);
    });

    test('a file cut short is passed over, and the rest are read', () {
      final folder = Directory.systemTemp.createTempSync('watson_zones');
      addTearDown(() => folder.deleteSync(recursive: true));
      Directory('${folder.path}/Europe').createSync();
      File('${folder.path}/Europe/London').writeAsBytesSync(file());
      File('${folder.path}/Europe/Broken')
          .writeAsBytesSync(file().sublist(0, 120));

      expect(TzifZoneData.readAll(folder.path).keys, ['Europe/London']);
    });

    test('a folder that is not there is no zones, asked for once', () async {
      final data = TzifZoneData(folder: '/no/such/zoneinfo')..want();
      expect(await data.loadIfWanted(), isTrue);
      data.want();
      expect(await data.loadIfWanted(), isFalse);
      expect(data.zones, isEmpty);
      // Then the rest of the calculator answers what a time does not.
      expect(
        answerTime(
          'now in utc',
          zones: data,
          now: winter,
          order: DateOrder.dayMonthYear,
        )!.title,
        '15:30 in UTC',
      );
    });
  });

  test("the OS's own zones, on macOS and Linux", () {
    final read = TzifZoneData.readAll('/usr/share/zoneinfo');
    expect(read.keys, containsAll(['Europe/London', 'Asia/Tokyo']));
    final london = read['Europe/London']!;
    expect(london.offsetAt(DateTime.utc(2026, 1, 15)), Duration.zero);
    expect(
      london.offsetAt(DateTime.utc(2026, 7, 15)),
      const Duration(hours: 1),
    );
    expect(
      read['America/New_York']!.offsetAt(DateTime.utc(2030, 7, 1)),
      const Duration(hours: -4),
    );
  }, skip: Platform.isWindows ? 'Windows has no tz files' : false);

  test("Windows' own zones, from its ICU", () {
    final icu = IcuZoneData();
    expect(icu.zones, containsAll(['Europe/London', 'Asia/Kolkata']));
    // The same names as macOS and Linux keep, not ICU's aliases too.
    expect(icu.zones, isNot(contains('Japan')));
    expect(icu.zones, isNot(contains('US/Pacific')));
    expect(
      icu.offsetAt('Europe/London', DateTime.utc(2026, 1, 15)),
      Duration.zero,
    );
    expect(
      icu.offsetAt('Europe/London', DateTime.utc(2026, 7, 15)),
      const Duration(hours: 1),
    );
    expect(
      icu.offsetAt('America/Los_Angeles', DateTime.utc(2026, 1, 15)),
      const Duration(hours: -8),
    );
    expect(
      icu.offsetAt('Asia/Kolkata', DateTime.utc(2026, 7, 15)),
      const Duration(hours: 5, minutes: 30),
    );
  }, skip: Platform.isWindows ? false : 'ICU is bound on Windows only');

  group('in the bar', () {
    test('the zones are read when a time is asked, then it is told', () async {
      final fakes = Fakes(now: () => winter);
      final container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      final controller = container.read(barControllerProvider.notifier);
      await controller.start();

      controller.setQuery('3 in to cm');
      await pumpEventQueue();
      expect(fakes.zones.loads, 0);

      controller.setQuery('time in tokyo');
      expect(container.read(barControllerProvider).results, isEmpty);
      await pumpEventQueue();

      expect(
        container.read(barControllerProvider).results.first.title,
        '00:30 tomorrow in Tokyo',
      );
      expect(fakes.zones.loads, 1);
    });

    test('a time is not kept waiting on rates still coming', () async {
      final fakes = Fakes(now: () => winter)..ratesFeed.slow = Completer();
      addTearDown(() => fakes.ratesFeed.slow!.complete());
      final container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      final controller = container.read(barControllerProvider.notifier);
      await controller.start();

      controller.setQuery('100 usd to gbp');
      await pumpEventQueue();
      controller.setQuery('time in tokyo');
      await pumpEventQueue();

      expect(fakes.ratesFeed.asked, 1);
      expect(
        container.read(barControllerProvider).results.first.title,
        '00:30 tomorrow in Tokyo',
      );
    });

    test('a fixed offset is told before any zone is read', () async {
      final fakes = Fakes(now: () => winter);
      final container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      final controller = container.read(barControllerProvider.notifier);
      await controller.start();

      controller.setQuery('3pm in atlantis');
      expect(container.read(barControllerProvider).results, isEmpty);

      controller.setQuery('3pm pst in utc');
      expect(
        container.read(barControllerProvider).results.first.title,
        '23:00 in UTC',
      );
    });
  });
}
