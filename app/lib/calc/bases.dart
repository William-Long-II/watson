import 'expression.dart';

typedef BaseAnswer = ({String title, String subtitle, String copy});

final _ask = RegExp(
  r'^(.+?)\s+(?:in|to)\s+(hex|hexadecimal|binary|octal|decimal)$',
  caseSensitive: false,
);

/// `255 in hex`, `0xFF in binary` or `2^10 to octal`: a whole number
/// written in another base, with its prefix. Null for anything else.
BaseAnswer? answerBase(String input, {double? ans}) {
  final match = _ask.firstMatch(input);
  if (match == null) return null;
  final from = match[1]!;
  // A bare `255` is not arithmetic to evaluate, but is a number here.
  final value = evaluate(from, ans: ans) ?? parseNumber(from, ans: ans);
  if (value == null || value != value.truncateToDouble()) return null;
  if (value.abs() > maxExact) return null;
  final size = value.abs().toInt();
  final written = switch (match[2]!.toLowerCase()) {
    'binary' => '0b${size.toRadixString(2)}',
    'octal' => '0o${size.toRadixString(8)}',
    'decimal' => '$size',
    _ => '0x${size.toRadixString(16).toUpperCase()}',
  };
  final text = value < 0 ? '-$written' : written;
  return (title: text, subtitle: from, copy: text);
}
