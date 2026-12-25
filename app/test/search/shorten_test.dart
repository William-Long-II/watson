import 'package:flutter_test/flutter_test.dart';
import 'package:watson/search/shorten.dart';

void main() {
  test('a text short enough is kept whole', () {
    expect(shorten('short', 5), 'short');
  });

  test('a longer text is cut with an ellipsis within the most', () {
    expect(shorten('abcdefgh', 5), 'abcd…');
  });

  test('an emoji falling across the cut is left out whole', () {
    expect(shorten('abc😀defg', 5), 'abc…');
  });

  test('an emoji ending just before the cut is kept', () {
    expect(shorten('ab😀defg', 5), 'ab😀…');
  });

  test('another ending may be asked for, or none', () {
    expect(shorten('abcdefgh', 5, end: ''), 'abcde');
    expect(shorten('abcd😀fgh', 5, end: ''), 'abcd');
  });
}
