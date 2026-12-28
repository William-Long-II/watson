import '../search/result.dart';
import '../search/source.dart';
import 'emoji_table.dart';

/// Finds emoji and symbols after `:` (`:smile`, `:thumbs up`,
/// `:euro`), the best first, and symbols by a word of their name or
/// keywords (`arrow`, `euro`, `degree`), never first. Enter pastes the
/// character.
class EmojiSource implements SearchSource {
  EmojiSource(this.table);

  final EmojiTable table;

  late final _emojiCount = table.entries.where((e) => e.isEmoji).length;

  /// What starts an emoji name.
  static const mark = ':';

  /// Emoji after [mark], by how they match: the whole name, the name's
  /// start, a run of the name's words, then any word or keyword. In a
  /// band, each emoji is one under the one before it in Unicode's
  /// order, so the gap between bands is more than every emoji's place
  /// and the most use adds; the best stays under a snippet's keyword.
  static const emojiBands = (
    whole: 13000,
    start: 10000,
    words: 7000,
    other: 4000,
  );

  /// A word typed without [mark] never puts a symbol first: every
  /// symbol comes under the web search the bar offers for any words,
  /// so Enter does what it would without symbols. Only `:` and a name
  /// puts one first. Under the offer, by how the word matches: the
  /// whole name, or the name without "sign" (`euro`, `plus`); the
  /// name's first word (`minus` for − minus sign before - hyphen-minus);
  /// another word of it; a keyword (`weather` for ☀); the start of a
  /// word of the name; the start of a keyword. Unicode's order takes
  /// up to [symbolBandWidth] in each.
  static const symbolBands = (
    whole: 95,
    first: 80,
    word: 65,
    keyword: 50,
    start: 35,
    other: 20,
  );

  /// The gap between [symbolBands].
  static const symbolBandWidth = 15;

  /// The names people know from chat apps, where Unicode's own names
  /// or order would put another emoji first. The one named comes first.
  static const usual = {
    'smile': '😄',
    'heart': '❤️',
    '+1': '👍',
    '-1': '👎',
    'thumbsup': '👍',
    'thumbsdown': '👎',
    'pray': '🙏',
    'wave': '👋',
    'joy': '😂',
  };

  /// The most emoji listed for one name, the bar's own limit.
  static const emojiLimit = 50;

  /// The most symbols listed for a word typed without [mark], so they
  /// never push the rest away.
  static const symbolLimit = 8;

  /// A word must be this long before symbols are looked for: fewer
  /// letters start too many words.
  static const symbolLetters = 3;

  /// A shorter word must be a whole word of a symbol's name or
  /// keywords, as `yen` is; from this many letters, the start of one
  /// does. `pai` lists nothing, where `pair` lists the paired arrows.
  static const symbolStartLetters = 4;

  @override
  Future<void> refresh() async {}

  @override
  List<SearchResult> search(String query) {
    if (query.startsWith(mark)) {
      var typed = query.substring(mark.length).trim().toLowerCase();
      // `:heart:`, as chat apps write it, is `:heart`.
      if (typed.endsWith(mark)) {
        typed = typed.substring(0, typed.length - mark.length).trim();
      }
      return _emoji(typed);
    }
    final typed = query.trim().toLowerCase();
    if (typed.length < symbolLetters) return const [];
    final words = EmojiTable.wordsOf(typed);
    // One word, all of it: `10 euro` is the calculator's.
    if (words.length != 1 || words.single != typed) return const [];
    return _symbols(typed);
  }

  List<SearchResult> _emoji(String typed) {
    if (typed.isEmpty) {
      return const [
        SearchResult(
          id: 'emoji:hint',
          title: 'Type a name after : for an emoji',
          subtitle: 'such as :smile or :thumbs up',
          kind: ResultKind.emoji,
          action: NoAction(),
          score: 9500,
          remembered: false,
        ),
      ];
    }
    final found = _matches(
      typed,
      (e) => e.isEmoji || e.isSymbol,
      (e) => _band(e.lowerName, typed),
      [emojiBands.whole, emojiBands.start, emojiBands.words, emojiBands.other],
      // In a band, the emoji, then the symbols that are no emoji.
      (e) => e.isEmoji ? e.emojiRank : _emojiCount + e.symbolRank,
      emojiLimit,
      emojiFirst: true,
    );
    if (table.byChar(usual[typed]) case final best? when best.isEmoji) {
      found.removeWhere((f) => f.$1 == best);
      // `+1` is no word: what its `1` finds is not what was meant.
      if (!_word.hasMatch(typed)) found.clear();
      found.insert(0, (best, emojiBands.whole + 1, const []));
    }
    return [
      for (final (entry, score, highlights) in found)
        SearchResult(
          id: 'emoji:${entry.char}',
          title: entry.name,
          subtitle: entry.keywords.join(' · '),
          kind: ResultKind.emoji,
          action: PasteText(entry.char),
          score: score,
          highlights: highlights,
          emoji: entry.char,
        ),
    ];
  }

  List<SearchResult> _symbols(String typed) {
    final found = _matches(
      typed,
      typed.length < symbolStartLetters
          ? (e) => e.isSymbol && e.words.contains(typed)
          : (e) => e.isSymbol,
      (e) => _symbolBand(e, typed),
      [
        symbolBands.whole,
        symbolBands.first,
        symbolBands.word,
        symbolBands.keyword,
        symbolBands.start,
        symbolBands.other,
      ],
      (e) => e.symbolRank * symbolBandWidth ~/ table.symbolCount,
      symbolLimit,
    );
    return [
      for (final (entry, score, highlights) in found)
        SearchResult(
          id: 'symbol:${entry.plain}',
          title: entry.name,
          subtitle: entry.keywords.join(' · '),
          kind: ResultKind.emoji,
          action: PasteText(entry.plain),
          score: score,
          highlights: highlights,
          emoji: entry.plain,
          // Use would lift it over the web offer.
          remembered: false,
        ),
    ];
  }

  /// The entries [wanted] keeps whose words and keywords start with
  /// every word of [typed], in the [scores] of their [band], best
  /// first, at most [limit]. In a band, each is [below] the band's
  /// score.
  List<(EmojiEntry, int, List<int>)> _matches(
    String typed,
    bool Function(EmojiEntry) wanted,
    int Function(EmojiEntry) band,
    List<int> scores,
    int Function(EmojiEntry) below,
    int limit, {
    bool emojiFirst = false,
  }) {
    final words = EmojiTable.wordsOf(typed);
    if (words.isEmpty) return [];
    // The longest word has the fewest entries to look through.
    final longest = words.reduce((a, b) => b.length > a.length ? b : a);
    // Each band in table order, as the entries come: Unicode's order,
    // which puts the usual ones first. No sort is needed.
    final inBand = [for (final _ in scores) <EmojiEntry>[]];
    for (final entry in table.withWordStarting(longest)) {
      if (!wanted(entry)) continue;
      if (words.length > 1 &&
          !words.every((w) => entry.words.any((o) => o.startsWith(w)))) {
        continue;
      }
      inBand[band(entry)].add(entry);
    }
    final found = <(EmojiEntry, int, List<int>)>[];
    for (final (at, entries) in inBand.indexed) {
      // The table has symbols first. After a colon the emoji go first,
      // so that [limit] leaves out symbols before emoji.
      final ordered = emojiFirst
          ? entries
                .where((e) => e.isEmoji)
                .followedBy(entries.where((e) => !e.isEmoji))
          : entries;
      for (final entry in ordered) {
        if (found.length == limit) return found;
        final shown = _wordAt(entry.lowerName, typed);
        found.add((
          entry,
          scores[at] - below(entry),
          [for (var i = shown; shown >= 0 && i < shown + typed.length; i++) i],
        ));
      }
    }
    return found;
  }

  /// 0 when [name] is [typed], 1 when it starts so, 2 when a word of
  /// it does, 3 for the rest.
  static int _band(String name, String typed) {
    if (name == typed) return 0;
    final at = _wordAt(name, typed);
    if (at == 0) return 1;
    if (at > 0) return 2;
    return 3;
  }

  /// 0 when [entry]'s name is [typed] or "[typed] sign", 1 when its
  /// first word is, 2 when another word of it is, 3 when a keyword is,
  /// 4 when a word of the name starts so, 5 for the rest: a keyword
  /// that starts so.
  static int _symbolBand(EmojiEntry entry, String typed) {
    if (entry.lowerName == typed || entry.lowerName == '$typed sign') {
      return 0;
    }
    if (entry.nameWords.firstOrNull == typed) return 1;
    if (entry.nameWords.contains(typed)) return 2;
    if (entry.words.contains(typed)) return 3;
    if (entry.nameWords.any((w) => w.startsWith(typed))) return 4;
    return 5;
  }

  static final _letter = RegExp(r'[\p{L}\p{N}]', unicode: true);
  static final _word = RegExp(r'^[\p{L}\p{N} ]+$', unicode: true);

  /// Where [typed] starts a word of [name], or -1.
  static int _wordAt(String name, String typed) {
    for (
      var at = name.indexOf(typed);
      at >= 0;
      at = name.indexOf(typed, at + 1)
    ) {
      if (at == 0 || !_letter.hasMatch(name[at - 1])) return at;
    }
    return -1;
  }
}
