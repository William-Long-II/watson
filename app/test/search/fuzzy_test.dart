import 'package:flutter_test/flutter_test.dart';
import 'package:watson/search/fuzzy.dart';

void main() {
  test('a prefix beats a word-start substring, which beats any substring, '
      'which beats scattered letters', () {
    final prefix = fuzzyMatch('code', 'code runner')!.score;
    final wordStart = fuzzyMatch('code', 'visual studio code')!.score;
    final inside = fuzzyMatch('code', 'barcoder')!.score;
    final scattered = fuzzyMatch('code', 'control desk')!.score;
    expect(prefix, greaterThan(wordStart));
    expect(wordStart, greaterThan(inside));
    expect(inside, greaterThan(scattered));
  });

  test('initials match across words', () {
    expect(fuzzyMatch('vsc', 'visual studio code'), isNotNull);
  });

  test('of two prefix matches the shorter name wins', () {
    expect(
      fuzzyMatch('note', 'notepad')!.score,
      greaterThan(fuzzyMatch('note', 'notepad++ portable')!.score),
    );
  });

  test('letters out of order do not match', () {
    expect(fuzzyMatch('edoc', 'code'), isNull);
  });

  test('a query longer than the name does not match', () {
    expect(fuzzyMatch('notepad', 'note'), isNull);
  });

  test('an empty query matches everything equally', () {
    expect(fuzzyMatch('', 'anything')!.score, 0);
    expect(fuzzyMatch('', '')!.score, 0);
  });

  test('reports which letters matched', () {
    expect(fuzzyMatch('code', 'visual studio code')!.positions, [
      14,
      15,
      16,
      17,
    ]);
    expect(fuzzyMatch('vsc', 'visual studio code')!.positions, [0, 7, 14]);
    expect(fuzzyMatch('', 'anything')!.positions, isEmpty);
  });

  test('letters past an initial are still found before it', () {
    expect(fuzzyMatch('nts', 'notes.txt')!.positions, [0, 2, 4]);
  });
}
