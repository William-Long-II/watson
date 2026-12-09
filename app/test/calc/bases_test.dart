import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/calc/bases.dart';
import 'package:watson/calc/expression.dart';
import 'package:watson/search/result.dart';
import 'package:watson/state/bar_controller.dart';

import '../support/fakes.dart';

void main() {
  group('a number in another base', () {
    test('is read, alone or in arithmetic', () {
      expect(evaluate('0xFF'), 255);
      expect(evaluate('0b1010'), 10);
      expect(evaluate('0o17'), 15);
      expect(evaluate('0x10 + 0b1'), 17);
      expect(evaluate('-0x1f'), -31);
      expect(evaluate('0b0'), 0);
      expect(evaluate('0XFF'), 255);
      expect(evaluate('0xff*2'), 510);
    });

    test('is whole, in its digits, and exact', () {
      expect(evaluate('0b102'), isNull);
      expect(evaluate('0o8'), isNull);
      expect(evaluate('0xfg'), isNull);
      expect(evaluate('0x'), isNull);
      expect(evaluate('0x1.8'), isNull);
      expect(evaluate('0x1fffffffffffff'), 9007199254740991);
      expect(evaluate('0x20000000000000'), isNull);
      expect(evaluate('0xffffffffffffffffff'), isNull);
    });

    test('a plain number starting 0 is still one', () {
      expect(evaluate('0.5 * 2'), 1);
      expect(evaluate('007 + 1'), 8);
      expect(evaluate('0'), isNull);
      expect(evaluate('0of5'), 0);
      expect(evaluate('0o'), isNull);
      // Only a 0 starts a prefix.
      expect(evaluate('2x3'), isNull);
      expect(evaluate('1b1'), isNull);
    });
  });

  group('a number given back in another base', () {
    test('hex, binary, octal and decimal', () {
      expect(answerBase('255 in hex'), (
        title: '0xFF',
        subtitle: '255',
        copy: '0xFF',
      ));
      expect(answerBase('10 in binary')!.title, '0b1010');
      expect(answerBase('15 to octal')!.title, '0o17');
      expect(answerBase('0xff in decimal')!.title, '255');
      expect(answerBase('0b1111 in hexadecimal')!.title, '0xF');
      expect(answerBase('2^10 IN HEX')!.title, '0x400');
      expect(answerBase('0 in binary')!.title, '0b0');
    });

    test('keeps the sign, and what was typed', () {
      expect(answerBase('-255 in hex'), (
        title: '-0xFF',
        subtitle: '-255',
        copy: '-0xFF',
      ));
      expect(answerBase('2^53 - 1 in hex')!.title, '0x1FFFFFFFFFFFFF');
    });

    test('only for a whole number a double holds exactly', () {
      expect(answerBase('2.5 in hex'), isNull);
      // 2^53 + 1 is rounded to 2^53 before it is written.
      expect(answerBase('2^53 + 1 in hex'), isNull);
      expect(answerBase('2^53 in hex'), isNull);
      expect(answerBase('1/0 in hex'), isNull);
      expect(answerBase('in hex'), isNull);
      expect(answerBase('apples in hex'), isNull);
      expect(answerBase('255 in hexes'), isNull);
      expect(answerBase('255 in km'), isNull);
    });
  });

  test('in the bar, one answer to copy', () async {
    final container = ProviderContainer(overrides: Fakes().overrides);
    addTearDown(container.dispose);
    final controller = container.read(barControllerProvider.notifier);
    await controller.start();

    controller.setQuery('255 in hex');
    final hex = container.read(barControllerProvider).results.first;
    expect(hex.title, '0xFF');
    expect((hex.action as CopyText).text, '0xFF');

    controller.setQuery('0b1010');
    final bare = container.read(barControllerProvider).results.first;
    expect(bare.title, '10');
    expect(bare.subtitle, '0b1010');

    controller.setQuery('5 km in mi');
    expect(
      container.read(barControllerProvider).results.first.title,
      '3.106856 mi',
    );
  });
}
