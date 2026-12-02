import 'package:flutter_test/flutter_test.dart';
import 'package:watson/ui/schemes.dart';

void main() {
  test('scheme ids are unique', () {
    final ids = [for (final scheme in Scheme.all) scheme.id];
    expect(ids.toSet(), hasLength(ids.length));
  });

  test('an id from a newer version falls back to Watson', () {
    expect(Scheme.byId('nord').name, 'Nord');
    expect(Scheme.byId('no-such-scheme'), same(Scheme.watson));
  });

  test('titles stand out from their background in every scheme', () {
    for (final scheme in Scheme.all) {
      final palette = scheme.palette;
      if (palette == null) continue;
      final text = palette.text.computeLuminance();
      final surface = palette.surface.computeLuminance();
      final lighter = text > surface ? text : surface;
      final darker = text > surface ? surface : text;
      expect(
        (lighter + 0.05) / (darker + 0.05),
        greaterThan(7),
        reason: '${scheme.name} title contrast',
      );
    }
  });
}
