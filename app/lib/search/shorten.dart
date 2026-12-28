import 'dart:convert';

/// [text] cut to at most [most] code units, ending in [end] when it is
/// cut, and never between the halves of an emoji: half of one cannot
/// be drawn, and a row that holds it is not drawn at all.
String shorten(String text, int most, {String end = '…'}) {
  if (text.length <= most) return text;
  var cut = most - end.length;
  if (cut > 0 && _isHigh(text.codeUnitAt(cut - 1))) cut--;
  return '${text.substring(0, cut)}$end';
}

bool _isHigh(int unit) => unit & 0xFC00 == 0xD800;

/// [text] with half an emoji (a lone surrogate) made `�`, since Flutter
/// cannot draw text that is not well-formed UTF-16.
String wellFormed(String text) => utf8.decode(utf8.encode(text));
