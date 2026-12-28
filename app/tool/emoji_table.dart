// Builds assets/emoji/table.txt, the emoji and symbols the bar finds,
// from two Unicode files:
//
//   emoji-test.txt   https://www.unicode.org/Public/emoji/latest/emoji-test.txt
//   en.xml           https://github.com/unicode-org/cldr/blob/main/common/annotations/en.xml
//
// Run from app/ when Unicode publishes a new version:
//
//   dart run tool/emoji_table.dart emoji-test.txt en.xml
//
// Both are under the Unicode License v3, kept beside the table in
// assets/emoji/LICENSE-Unicode.txt.
//
// Each line of the table is one character:
//
//   kind <tab> character <tab> name <tab> keywords
//
// kind is e (emoji), s (symbol) or b (both: an older character such
// as © that is an emoji too); keywords are separated by |, and
// leave out the words already in the name. Symbols come first, then
// emoji, each in Unicode's order.
import 'dart:io';

/// Newer emoji than this are left out: Windows 11 draws up to 15.1, so
/// later ones would show as empty boxes there.
const newest = 15.1;

/// The skin tones. An emoji with one is a variant of one without, which
/// is the one listed.
final _tones = RegExp('[\u{1F3FB}-\u{1F3FF}]', unicode: true);

final _emojiLine = RegExp(
  r'^[0-9A-F ]+; (?:fully-qualified|component)\s+# (\S+) E(\d+\.\d+) (.+)$',
);
final _annotation = RegExp(
  r'<annotation cp="([^"]+)"( type="tts")?>([^<]*)</annotation>',
);

void main(List<String> args) {
  if (args.length != 2) {
    stderr.writeln(
      'usage: dart run tool/emoji_table.dart emoji-test.txt en.xml',
    );
    exit(64);
  }
  final keywords = <String, List<String>>{};
  final names = <String, String>{};
  for (final m in _annotation.allMatches(File(args[1]).readAsStringSync())) {
    final cp = _unescape(m[1]!);
    final text = _unescape(m[3]!);
    if (m[2] != null) {
      names[cp] = text;
    } else {
      keywords[cp] = [for (final k in text.split('|')) k.trim().toLowerCase()];
    }
  }

  final emojiLines = StringBuffer();
  final seen = <String>{};
  var group = '';
  for (final line in File(args[0]).readAsLinesSync()) {
    if (line.startsWith('# group: ')) group = line.substring(9);
    final m = _emojiLine.firstMatch(line);
    if (m == null) continue;
    final emoji = m[1]!;
    final bare = emoji.replaceAll('\u{FE0F}', '');
    // Never a symbol either, even when too new or a part of others.
    seen.add(bare);
    if (group == 'Component' ||
        double.parse(m[2]!) > newest ||
        _tones.hasMatch(emoji)) {
      continue;
    }
    final name = m[3]!;
    // An older character such as © or ↔, drawn as text unless U+FE0F
    // asks for the colour picture, is a symbol as well. ➕ or ⭐, drawn
    // in colour with or without it, is only an emoji.
    final kind =
        emoji != bare && bare.runes.length == 1 && bare.runes.first < 0x3000
        ? 'b'
        : 'e';
    emojiLines.writeln(
      _line(kind, emoji, name, keywords[bare] ?? keywords[emoji]),
    );
  }
  // Symbols first: in a word's list, → comes before the emoji ➡️.
  final out = StringBuffer();
  for (final MapEntry(key: cp, value: name) in names.entries) {
    if (seen.contains(cp) || _tones.hasMatch(cp)) continue;
    // Letters and digits are typed, not looked up.
    if (RegExp(r'^[A-Za-z0-9]$').hasMatch(cp)) continue;
    out.writeln(_line('s', cp, name, keywords[cp]));
  }
  out.write(emojiLines);
  final file = File('assets/emoji/table.txt')..createSync(recursive: true);
  file.writeAsStringSync(out.toString());
  stdout.writeln('${file.path}: ${file.lengthSync()} bytes');
}

String _line(String kind, String char, String name, List<String>? keywords) {
  final inName = name.toLowerCase().split(RegExp(r'[\s:,]+')).toSet();
  final rest = [
    for (final k in keywords ?? const <String>[])
      if (k.isNotEmpty && !inName.contains(k) && !k.contains('\t')) k,
  ];
  return '$kind\t$char\t$name\t${rest.join('|')}';
}

String _unescape(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');
