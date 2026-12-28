/// One character the bar can paste: an emoji, a symbol, or an older
/// character such as © that is both.
class EmojiEntry {
  EmojiEntry({
    required this.char,
    required this.name,
    required this.keywords,
    required this.isEmoji,
    required this.isSymbol,
    required this.order,
  }) : lowerName = name.toLowerCase() {
    nameWords = EmojiTable.wordsOf(lowerName);
    words = {
      ...nameWords,
      for (final k in keywords) ...EmojiTable.wordsOf(k),
    }.toList();
  }

  /// As an emoji is written, with any U+FE0F that asks for the colour
  /// picture.
  final String char;
  final String name;
  final String lowerName;

  /// Other words it is known by, small letters, none already in [name].
  final List<String> keywords;

  /// Found after `:`.
  final bool isEmoji;

  /// Found by a word with no `:`.
  final bool isSymbol;

  /// Every word of [name] and [keywords], small letters, each once.
  late final List<String> words;

  /// The words of [name] alone, small letters.
  late final List<String> nameWords;

  /// Its place in the table: symbols, then emoji, each in Unicode's
  /// order, which puts the usual ones first.
  final int order;

  /// Its place among the emoji, or among the symbols, in [order]: what
  /// breaks a tie between two that match as well.
  int emojiRank = -1;
  int symbolRank = -1;

  /// [char] as text, without the request for a colour picture, as a
  /// symbol is pasted: © rather than ©️.
  String get plain => char.replaceAll('\u{FE0F}', '');
}

/// The emoji and symbols in `assets/emoji/table.txt`, read once and
/// kept, with every word of their names and keywords in order so a
/// search looks words up instead of reading every entry.
class EmojiTable {
  EmojiTable._(this.entries, this._words, this._owners, this.symbolCount);

  static final empty = EmojiTable.parse('');

  /// Builds the table from the text `tool/emoji_table.dart` writes:
  /// kind, character, name and keywords, a tab between each. A line
  /// that is not whole is skipped.
  factory EmojiTable.parse(String text) {
    final entries = <EmojiEntry>[];
    for (final line in text.split('\n')) {
      final fields = line.trimRight().split('\t');
      if (fields.length < 3 || fields[1].isEmpty || fields[2].isEmpty) {
        continue;
      }
      final kind = fields[0];
      if (kind != 'e' && kind != 's' && kind != 'b') continue;
      entries.add(
        EmojiEntry(
          char: fields[1],
          name: fields[2],
          keywords: [
            if (fields.length > 3)
              for (final k in fields[3].split('|'))
                if (k.isNotEmpty) k,
          ],
          isEmoji: kind != 's',
          isSymbol: kind != 'e',
          order: entries.length,
        ),
      );
    }
    var emoji = 0;
    var symbols = 0;
    for (final entry in entries) {
      if (entry.isEmoji) entry.emojiRank = emoji++;
      if (entry.isSymbol) entry.symbolRank = symbols++;
    }
    final pairs = <(String, int)>[];
    for (final entry in entries) {
      for (final word in entry.words) {
        pairs.add((word, entry.order));
      }
    }
    pairs.sort((a, b) {
      final byWord = a.$1.compareTo(b.$1);
      return byWord != 0 ? byWord : a.$2.compareTo(b.$2);
    });
    return EmojiTable._(
      entries,
      [for (final p in pairs) p.$1],
      [for (final p in pairs) p.$2],
      symbols,
    );
  }

  final List<EmojiEntry> entries;

  /// How many of [entries] are symbols.
  final int symbolCount;

  /// Every word of every entry, sorted; [_owners] holds the entry each
  /// belongs to, at the same place.
  final List<String> _words;
  final List<int> _owners;

  /// Each entry by its character, as it is written in the table.
  late final Map<String, EmojiEntry> _byChar = {
    for (final entry in entries) entry.char: entry,
  };

  /// The entry for [char], if the table has it.
  EmojiEntry? byChar(String? char) => char == null ? null : _byChar[char];

  /// How many entries the last [withWordStarting] gave: what a search
  /// costs, for tests.
  int lastLooked = 0;

  /// The entries that have a word starting with [prefix], in table
  /// order, each once.
  List<EmojiEntry> withWordStarting(String prefix) {
    var low = 0;
    var high = _words.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (_words[mid].compareTo(prefix) < 0) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    final found = <int>{};
    for (var i = low; i < _words.length && _words[i].startsWith(prefix); i++) {
      found.add(_owners[i]);
    }
    lastLooked = found.length;
    return [for (final at in found.toList()..sort()) entries[at]];
  }

  static final _apart = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  /// [text]'s words: letters and digits, whatever is between them
  /// dropped, as in `flag: Côte d’Ivoire`.
  static List<String> wordsOf(String text) => [
    for (final word in text.split(_apart))
      if (word.isNotEmpty) word,
  ];
}
