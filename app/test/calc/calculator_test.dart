import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/calc/calculator_source.dart';
import 'package:watson/calc/expression.dart';
import 'package:watson/calc/units.dart';
import 'package:watson/search/result.dart';
import 'package:watson/state/bar_controller.dart';

import '../support/fakes.dart';

void main() {
  group('evaluate', () {
    test('follows the usual order of operations', () {
      expect(evaluate('2 + 3 * 4'), 14);
      expect(evaluate('(2 + 3) * 4'), 20);
      expect(evaluate('10 - 4 - 3'), 3);
      expect(evaluate('2 ^ 3 ^ 2'), 512);
      expect(evaluate('-2 ^ 2'), -4);
      expect(evaluate('2 ^ -1'), 0.5);
    });

    test('reads decimals, thousands separators and no spaces', () {
      expect(evaluate('1.5+2.25'), 3.75);
      expect(evaluate('1,250 * 2'), 2500);
      expect(evaluate('.5 * 4'), 2);
    });

    test('knows percentages, of and mod', () {
      expect(evaluate('15% of 80'), 12);
      expect(evaluate('200 * 5%'), 10);
      expect(evaluate('17 mod 5'), 2);
    });

    test('knows functions and constants', () {
      expect(evaluate('sqrt(16) + 1'), 5);
      expect(evaluate('2 * pi'), closeTo(2 * math.pi, 1e-12));
      expect(evaluate('log(1000)'), closeTo(3, 1e-12));
      expect(evaluate('round(2.6)'), 3);
    });

    test('accepts the signs a keyboard does not have', () {
      expect(evaluate('6 × 7'), 42);
      expect(evaluate('9 ÷ 3'), 3);
    });

    test('is not interested in a bare number or name', () {
      expect(evaluate('42'), isNull);
      expect(evaluate('-42'), isNull);
      expect(evaluate('pi'), isNull);
      expect(evaluate('e'), isNull);
    });

    test('is not interested in app names', () {
      for (final name in ['notepad', '7-zip', '1password', '3d viewer', 'e+']) {
        expect(evaluate(name), isNull, reason: name);
      }
    });

    test('gives nothing for sums that are unfinished or have no answer', () {
      expect(evaluate('2 +'), isNull);
      expect(evaluate('(2 + 3'), isNull);
      expect(evaluate('1 / 0'), isNull);
      expect(evaluate('sqrt(-1)'), isNull);
      expect(evaluate(''), isNull);
    });
  });

  group('formatNumber', () {
    test('drops the noise of binary fractions', () {
      expect(formatNumber(0.1 + 0.2), '0.3');
      expect(formatNumber(1 / 3), '0.333333333333');
      expect(formatNumber(5), '5');
      expect(formatNumber(-0.0), '0');
    });

    test('groups thousands when asked', () {
      expect(formatNumber(1234567.5, grouped: true), '1,234,567.5');
      expect(formatNumber(-1000, grouped: true), '-1,000');
      expect(formatNumber(999, grouped: true), '999');
    });

    test('uses an exponent for the very large and very small', () {
      expect(formatNumber(1e20), '1e20');
      expect(formatNumber(2.5e-12), '2.5e-12');
      // Small numbers keep their figures rather than rounding to 0.
      expect(formatNumber(1e-9 * 5, significant: 7), '0.000000005');
      expect(formatNumber(1.234567e-7, significant: 7), '0.000000123457');
      expect(formatNumber(0.000123456789, significant: 7), '0.0001234568');
    });
  });

  group('convert', () {
    double value(String input) => convert(input)!.value;

    test('converts within a measure', () {
      expect(value('10 km to mi'), closeTo(6.2137, 1e-4));
      expect(value('1 lb to g'), closeTo(453.592, 1e-3));
      expect(value('2 h to min'), 120);
      expect(value('1 gb to mb'), 1000);
      expect(value('60 mph to km/h'), closeTo(96.56, 1e-2));
      expect(value('1 gallon to liters'), closeTo(3.785, 1e-3));
    });

    test('sizes are sold in thousands and shown in 1024s', () {
      expect(value('1 tb to gib'), closeTo(931.32, 1e-2));
      expect(value('1 gib to mib'), 1024);
      expect(value('1 kib to b'), 1024);
      expect(value('1 kb to bytes'), 1000);
      expect(value('2 pib to tib'), 2048);
      expect(value('1 petabyte to terabytes'), 1000);
      expect(convert('1 tb to gib')!.unit, 'GiB');
    });

    test('pressure and energy', () {
      expect(value('1 atm to kpa'), closeTo(101.325, 1e-9));
      expect(value('1 bar to psi'), closeTo(14.5038, 1e-4));
      expect(value('30 inhg to hpa'), closeTo(1015.92, 1e-2));
      expect(value('760 mmhg to atm'), closeTo(1, 1e-6));
      expect(value('1013.25 mbar to atm'), closeTo(1, 1e-9));
      expect(value('500 kcal to kj'), closeTo(2092, 1e-9));
      expect(value('1 kwh to mj'), closeTo(3.6, 1e-9));
      expect(value('1 btu to j'), closeTo(1055.056, 1e-3));
      expect(value('100 calories to j'), closeTo(418.4, 1e-9));
      expect(convert('1 kwh to j')!.unit, 'J');
      expect(convert('1 atm to kg'), isNull);
    });

    test('time spans from nanoseconds to years', () {
      expect(value('1 year to days'), 365.25);
      expect(value('1 month to days'), closeTo(30.44, 1e-2));
      expect(value('2 yrs to months'), closeTo(24, 1e-9));
      expect(value('1 ms to μs'), closeTo(1000, 1e-9));
      expect(value('1 s to ns'), closeTo(1e9, 1e-3));
      expect(value('3 microseconds to ns'), closeTo(3000, 1e-9));
    });

    test('every name a new unit answers to', () {
      expect(value('1 y to days'), 365.25);
      expect(value('1 mo to months'), 1);
      expect(value('1 wh to j'), 3600);
      expect(value('1 ev to j'), closeTo(1.602176634e-19, 1e-30));
      expect(value('760 torr to atm'), closeTo(1, 1e-6));
      expect(value('1 food calories to cal'), 1000);
      expect(value('1 pounds per square inch to psi'), 1);
      expect(value('1 kilopascal to pa'), 1000);
      expect(value('1 kilopascals to pa'), 1000);
      expect(value('1 kibibyte to b'), 1024);
      expect(value('1 gibibytes to mebibytes'), 1024);
      expect(value('1 µs to ns'), closeTo(1000, 1e-9));
    });

    test('a symbol whose case names another unit is not guessed at', () {
      expect(convert('5 mJ to J'), isNull);
      expect(convert('1 Mbar to bar'), isNull);
      expect(value('5 MJ to kJ'), 5000);
      expect(value('5 mj to kj'), 5000);
      expect(value('1013 mbar to hPa'), 1013);
      expect(value('5 Min to s'), 300);
      expect(value('1 GB to MB'), 1000);
    });

    test('bits are not read as bytes', () {
      for (final bits in ['Kb', 'Mb', 'Gb', 'Tb', 'Pb', 'Kib', 'Mib', 'Gib']) {
        expect(convert('100 $bits to MB'), isNull, reason: bits);
        expect(convert('100 MB to $bits'), isNull, reason: bits);
      }
      expect(value('100 mb to MB'), 100);
      expect(value('1 kb to b'), 1000);
      expect(value('1 kib to b'), 1024);
      expect(value('1 kB to b'), 1000);
      expect(value('1 MiB to KiB'), 1024);
    });

    test('converts temperatures, which do not start at the same zero', () {
      expect(value('100 c to f'), closeTo(212, 1e-9));
      expect(value('32 f to c'), closeTo(0, 1e-9));
      expect(value('0 c to k'), closeTo(273.15, 1e-9));
      expect(value('-40 f to c'), closeTo(-40, 1e-9));
    });

    test('accepts "in", unit names, no space, and a sum as the amount', () {
      expect(value('5 feet in inches'), closeTo(60, 1e-9));
      expect(value('10km to m'), 10000);
      expect(value('(1 + 1) m to cm'), closeTo(200, 1e-9));
      expect(value('10 in to cm'), closeTo(25.4, 1e-9));
      expect(value('100 cm in in'), closeTo(39.37, 1e-2));
    });

    test('knows UK measures apart from US ones', () {
      expect(value('1 uk gal to l'), closeTo(4.54609, 1e-9));
      expect(value('1 gal to l'), closeTo(3.785, 1e-3));
      expect(value('1 imperial pint to ml'), closeTo(568.26, 1e-2));
      expect(value('1 us pint to ml'), closeTo(473.18, 1e-2));
      expect(value('10 l to imperial gallons'), closeTo(2.19969, 1e-5));
      expect(value('1 uk gallon to us gallons'), closeTo(1.20095, 1e-5));
    });

    test('knows the three tons', () {
      expect(value('1 tonne to kg'), closeTo(1000, 1e-9));
      expect(value('1 ton to lb'), closeTo(2000, 1e-6));
      expect(value('1 long ton to lb'), closeTo(2240, 1e-6));
    });

    test('takes m³ and m² as Watson writes them', () {
      expect(value('5 m³ to l'), closeTo(5000, 1e-9));
      expect(value('5000 l to m³'), closeTo(5, 1e-9));
      expect(value('100 m² to ft²'), closeTo(1076.39, 1e-2));
    });

    test('converts areas, written as m2, sq m or in words', () {
      expect(value('100 m2 to ft2'), closeTo(1076.39, 1e-2));
      expect(value('1500 sq ft to m2'), closeTo(139.35, 1e-2));
      expect(value('1 acre to square meters'), closeTo(4046.86, 1e-2));
      expect(value('2 hectares to acres'), closeTo(4.942, 1e-3));
      expect(value('5 nautical miles to km'), closeTo(9.26, 1e-9));
    });

    test('names the units it settled on', () {
      final result = convert('72 fahrenheit to celsius')!;
      expect(result.unit, '°C');
      expect(result.fromUnit, '°F');
      expect(result.fromValue, 72);
    });

    test('refuses units that measure different things, or none', () {
      expect(convert('10 km to kg'), isNull);
      expect(convert('10 km to parsecs'), isNull);
      expect(convert('10 to mi'), isNull);
      expect(convert('notes to self'), isNull);
    });
  });

  group('CalculatorSource', () {
    final source = CalculatorSource();

    test('answers a sum with the sum beside it', () {
      final result = source.search('1200 * 3').single;
      expect(result.title, '3,600');
      expect(result.subtitle, '1200 * 3');
      expect(result.kind, ResultKind.calculator);
      expect((result.action as CopyText).text, '3600');
    });

    test('answers a conversion with its units', () {
      final result = source.search('5000 m to km').single;
      expect(result.title, '5 km');
      expect(result.subtitle, '5,000 m');
      expect((result.action as CopyText).text, '5');
    });

    test('has nothing to say about ordinary searches', () {
      expect(source.search(''), isEmpty);
      expect(source.search('notepad'), isEmpty);
      expect(source.search('42'), isEmpty);
    });
  });

  group('in the bar', () {
    test(
      'the answer leads, Enter copies it and it is not remembered',
      () async {
        final fakes = Fakes(apps: ['Calc']);
        final container = ProviderContainer(overrides: fakes.overrides);
        addTearDown(container.dispose);
        final controller = container.read(barControllerProvider.notifier);
        await controller.start();

        controller.setQuery('2 + 2');
        final state = container.read(barControllerProvider);
        expect(state.sections.first.title, 'Calculator');
        expect(state.results.first.title, '4');

        await controller.openSelected();

        expect(fakes.clipboard.copied, ['4']);
        expect(fakes.window.hides, 1);
        expect(fakes.usage.isEmpty, isTrue);
      },
    );
  });
}
