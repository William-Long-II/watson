import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watson/state/custom_scheme.dart';
import 'package:watson/state/settings.dart';
import 'package:watson/ui/schemes.dart';
import 'package:watson/ui/theme.dart';

void main() {
  const mine = CustomScheme(
    id: 'custom-1',
    name: 'Mine',
    background: 0x101820,
    text: 0xF0F0F0,
    border: 0x304050,
    selected: 0x203040,
    accent: 0x33CC99,
  );

  group('parseHex', () {
    test('reads six digits, with or without the mark, in either case', () {
      expect(parseHex('#E8A33D'), 0xE8A33D);
      expect(parseHex('e8a33d'), 0xE8A33D);
      expect(parseHex('  #000000 '), 0);
    });

    test('reads three digits as each one doubled', () {
      expect(parseHex('#fa0'), 0xFFAA00);
    });

    test('refuses what is not a colour', () {
      const wrong = ['', '#', '#12', '#12345', '#1234567', 'red', '#GGGGGG'];
      for (final text in wrong) {
        expect(parseHex(text), isNull, reason: text);
      }
    });

    test('hex writes what parseHex reads', () {
      expect(hex(0x00A0FF), '#00A0FF');
      expect(parseHex(hex(0x00A0FF)), 0x00A0FF);
    });
  });

  group('CustomScheme', () {
    test('goes to JSON and back', () {
      expect(CustomScheme.fromJson(mine.toJson()), mine);
    });

    test('one with a colour missing or wrong is passed over', () {
      final json = mine.toJson();
      expect(CustomScheme.fromJson({...json, 'accent': 'green'}), isNull);
      expect(CustomScheme.fromJson({...json}..remove('text')), isNull);
      expect(CustomScheme.fromJson({...json, 'id': 'nord'}), isNull);
    });

    test('settings keep them, and drop one that cannot be read', () {
      final json = const Settings(
        customSchemes: [mine],
        scheme: 'custom-1',
      ).toJson();
      (json['customSchemes']! as List).add({'id': 'custom-2'});

      final back = Settings.fromJson(json.cast<String, Object?>());
      expect(back.customSchemes, [mine]);
      expect(back.scheme, 'custom-1');
    });

    test('a new id is one no other has', () {
      expect(CustomScheme.newId(const []), 'custom-1');
      expect(CustomScheme.newId(const [mine]), 'custom-2');
    });
  });

  group('paletteOf', () {
    test('a dark background makes a dark scheme, a pale one a light', () {
      expect(paletteOf(mine).brightness, Brightness.dark);
      final pale = mine.copyWith(background: 0xFAFAFA, text: 0x202020);
      expect(paletteOf(pale).brightness, Brightness.light);
      expect(paletteOf(pale).inkBase, const Color(0xFF000000));
    });

    test('uses the five colours as given', () {
      final palette = paletteOf(mine);
      expect(palette.surface, const Color(0xFF101820));
      expect(palette.text, const Color(0xFFF0F0F0));
      expect(palette.line, const Color(0xFF304050));
      expect(palette.rowSelected, const Color(0xFF203040));
      expect(palette.accent, const Color(0xFF33CC99));
    });

    test('quieter text lies between the text and the background', () {
      final palette = paletteOf(mine);
      final text = palette.text.computeLuminance();
      final dim = palette.dim.computeLuminance();
      final faint = palette.faint.computeLuminance();
      final surface = palette.surface.computeLuminance();
      expect(text, greaterThan(dim));
      expect(dim, greaterThan(faint));
      expect(faint, greaterThan(surface));
    });

    test('a copy of a palette draws with the same five colours', () {
      final copy = customFrom(Palette.dark, id: 'custom-1', name: 'Copy');
      final palette = paletteOf(copy);
      expect(palette.surface, Palette.dark.surface);
      expect(palette.accent, Palette.dark.accent);
      expect(palette.brightness, Brightness.dark);
    });

    test('find knows the schemes of your own, and falls back to Watson', () {
      expect(Scheme.find('custom-1', const [mine]).name, 'Mine');
      expect(Scheme.find('custom-9', const [mine]), same(Scheme.watson));
      expect(Scheme.find('nord', const [mine]).name, 'Nord');
    });
  });
}
