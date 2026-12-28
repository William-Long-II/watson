import '../search/result.dart';
import '../search/source.dart';
import 'emoji_table.dart';

/// Finds emoji after `:` (`:smile`, `:thumbs up`), and symbols by a
/// word of their name or keywords (`arrow`, `euro`, `degree`). Enter
/// pastes the character.
class EmojiSource implements SearchSource {
  EmojiSource(this.table);

  final EmojiTable table;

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

  /// Symbols come under apps that match as well, even by a run of
  /// letters inside a name (about 6000), and above letters scattered
  /// through one (about 1000). In a band, Unicode's order takes up to
  /// 200, which with the most use added is under the gap between bands.
  static const symbolBands = (
    whole: 4700,
    start: 3900,
    words: 3100,
    other: 2300,
  );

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
      final typed = query.substring(mark.length).trim().toLowerCase();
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
      (e) => e.isEmoji,
      (e) => e.emojiRank,
      emojiBands,
      emojiLimit,
    );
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
      (e) => e.symbolRank * 200 ~/ table.symbolCount,
      symbolBands,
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
        ),
    ];
  }

  /// The entries [wanted] keeps whose words and keywords start with
  /// every word of [typed], best first, at most [limit].
  List<(EmojiEntry, int, List<int>)> _matches(
    String typed,
    bool Function(EmojiEntry) wanted,
    int Function(EmojiEntry) below,
    ({int whole, int start, int words, int other}) bands,
    int limit,
  ) {
    final words = EmojiTable.wordsOf(typed);
    if (words.isEmpty) return const [];
    // The longest word has the fewest entries to look through.
    final longest = words.reduce((a, b) => b.length > a.length ? b : a);
    // Each band in table order, as the entries come: Unicode's order,
    // which puts the usual ones first. No sort is needed.
    final inBand = [
      <EmojiEntry>[],
      <EmojiEntry>[],
      <EmojiEntry>[],
      <EmojiEntry>[],
    ];
    for (final entry in table.withWordStarting(longest)) {
      if (!wanted(entry)) continue;
      if (words.length > 1 &&
          !words.every((w) => entry.words.any((o) => o.startsWith(w)))) {
        continue;
      }
      inBand[_band(entry.lowerName, typed)].add(entry);
    }
    final scores = [bands.whole, bands.start, bands.words, bands.other];
    final found = <(EmojiEntry, int, List<int>)>[];
    for (final (band, entries) in inBand.indexed) {
      for (final entry in entries) {
        if (found.length == limit) return found;
        final at = band == 3 ? -1 : entry.lowerName.indexOf(typed);
        found.add((
          entry,
          scores[band] - below(entry),
          [for (var i = at; at >= 0 && i < at + typed.length; i++) i],
        ));
      }
    }
    return found;
  }

  /// 0 when [name] is [typed], 1 when it starts so, 2 when a word of
  /// it does, 3 for the rest.
  static int _band(String name, String typed) {
    if (name == typed) return 0;
    final at = name.indexOf(typed);
    if (at == 0) return 1;
    if (at > 0 && _isWordStart(name, at)) return 2;
    return 3;
  }

  static final _letter = RegExp(r'[\p{L}\p{N}]', unicode: true);

  static bool _isWordStart(String s, int i) =>
      i == 0 || !_letter.hasMatch(s[i - 1]);
}
