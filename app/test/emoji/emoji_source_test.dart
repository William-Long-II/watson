import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:watson/emoji/emoji_source.dart';
import 'package:watson/emoji/emoji_table.dart';
import 'package:watson/search/engine.dart';
import 'package:watson/search/result.dart';
import 'package:watson/snippets/snippets_source.dart';
import 'package:watson/web/web_source.dart';

/// The table Watson ships, as the app reads it.
final shipped = EmojiTable.parse(
  File('assets/emoji/table.txt').readAsStringSync(),
);

String pasted(SearchResult r) => (r.action as PasteText).text;

List<String> chars(List<SearchResult> results) => [
  for (final r in results) pasted(r),
];

void main() {
  group('the table', () {
    test('reads each line as a character, its name and keywords', () {
      final table = EmojiTable.parse(
        'e\t😀\tgrinning face\tgrin|happy\n'
        's\t€\teuro\tcurrency|eur\n'
        'b\t©️\tcopyright\t\n',
      );

      expect(table.entries, hasLength(3));
      final [grin, euro, copyright] = table.entries;
      expect(grin.char, '😀');
      expect(grin.name, 'grinning face');
      expect(grin.keywords, ['grin', 'happy']);
      expect((grin.isEmoji, grin.isSymbol), (true, false));
      expect((euro.isEmoji, euro.isSymbol), (false, true));
      expect((copyright.isEmoji, copyright.isSymbol), (true, true));
      expect(copyright.keywords, isEmpty);
      expect(copyright.plain, '©');
    });

    test('skips lines that are not whole', () {
      final table = EmojiTable.parse(
        '\n'
        'e\t😀\n'
        'x\t?\tunknown kind\t\n'
        'e\t\tno character\t\n'
        's\t€\teuro\n',
      );

      expect([for (final e in table.entries) e.char], ['€']);
    });

    test('the shipped table has emoji and symbols in it', () {
      expect(shipped.entries.where((e) => e.isEmoji).length, greaterThan(1500));
      expect(shipped.entries.where((e) => e.isSymbol).length, greaterThan(400));
    });

    test('the shipped table has no skin-tone variants', () {
      final tones = RegExp('[\u{1F3FB}-\u{1F3FF}]', unicode: true);
      expect(shipped.entries.where((e) => tones.hasMatch(e.char)), isEmpty);
    });

    test('finds by the start of any word, each entry once', () {
      final table = EmojiTable.parse(
        'e\t🙂\tslightly smiling face\tsmile\n'
        'e\t😺\tgrinning cat\tsmile|smiling\n'
        'e\t🐶\tdog face\tpet\n',
      );

      expect(
        [for (final e in table.withWordStarting('smil')) e.char],
        ['🙂', '😺'],
      );
      expect(table.lastLooked, 2);
      expect(table.withWordStarting('face'), hasLength(2));
      expect(table.withWordStarting('zebra'), isEmpty);
    });
  });

  group('emoji after a colon', () {
    test(':smile lists smiling emoji, each pasted as it is', () {
      final results = EmojiSource(shipped).search(':smile');

      expect(results, isNotEmpty);
      expect(chars(results), contains('😀'));
      expect(chars(results), contains('🙂'));
      for (final r in results) {
        expect(r.kind, ResultKind.emoji);
        expect(r.emoji, pasted(r));
        expect(r.id, 'emoji:${pasted(r)}');
      }
    });

    test('the whole name comes first, then a name that starts so, then a '
        'word of the name, then a keyword', () {
      final source = EmojiSource(
        EmojiTable.parse(
          'e\t😺\tgrinning cat\tcat face\n'
          'e\t🐱\tcat face\tpet\n'
          'e\t🐈\tblack cat\t\n'
          'e\t🐈\tcat\tpet\n',
        ),
      );

      expect(chars(source.search(':cat')), ['🐈', '🐱', '😺', '🐈']);
      final titles = [for (final r in source.search(':cat')) r.title];
      expect(titles, ['cat', 'cat face', 'grinning cat', 'black cat']);
    });

    test('a match only by keyword comes after one by name, and has no '
        'highlight', () {
      final source = EmojiSource(
        EmojiTable.parse(
          'e\t😀\tgrinning face\tsmile\n'
          'e\t😼\tcat with wry smile\t\n',
        ),
      );

      final results = source.search(':smile');
      expect(chars(results), ['😼', '😀']);
      expect(results.first.highlights, [for (var i = 13; i < 18; i++) i]);
      expect(results.last.highlights, isEmpty);
    });

    test('in one band the table\'s order holds', () {
      final source = EmojiSource(
        EmojiTable.parse(
          'e\t😃\tgrinning face with big eyes\t\n'
          'e\t😀\tgrinning face\t\n'
          'e\t😁\tbeaming face\tgrin\n'
          'e\t😆\tgrinning squinting face\t\n',
        ),
      );

      // The name exactly, then those that start so in table order,
      // then a match by words apart.
      expect(chars(source.search(':grinning face')), ['😀', '😃', '😆']);
      expect(chars(source.search(':grin')), ['😃', '😀', '😆', '😁']);
      // In the scores too, since the bar sorts by them and a tie goes
      // by title.
      final scores = [for (final r in source.search(':grin')) r.score];
      for (var i = 1; i < scores.length; i++) {
        expect(scores[i], lessThan(scores[i - 1]));
      }
    });

    test('the names people know from chat apps give the usual emoji '
        'first', () {
      final source = EmojiSource(shipped);

      for (final (typed, emoji) in [
        (':smile', '😄'),
        (':heart', '❤️'),
        (':+1', '👍'),
        (':-1', '👎'),
        (':pray', '🙏'),
        (':wave', '👋'),
        (':joy', '😂'),
        (':thumbsup', '👍'),
        (':thumbsdown', '👎'),
      ]) {
        final results = source.search(typed);
        expect(pasted(results.first), emoji, reason: typed);
        expect(chars(results).where((c) => c == emoji), hasLength(1));
      }
      // `+1` is not a search for `1`.
      expect(chars(source.search(':+1')), ['👍']);
    });

    test('a closing colon, as chat apps write names, changes nothing', () {
      final source = EmojiSource(shipped);

      for (final name in ['heart', '+1', '-1', 'fire', 'joy', 'thumbsup']) {
        expect(
          chars(source.search(':$name:')),
          chars(source.search(':$name')),
          reason: name,
        );
      }
      expect(pasted(source.search(':heart:').first), '❤️');
      expect(pasted(source.search(':+1:').first), '👍');
      expect(pasted(source.search(':fire:').first), '🔥');
    });

    test('a usual name the table lacks is searched as any other', () {
      final source = EmojiSource(
        EmojiTable.parse('e\t😼\tcat with wry smile\t\n'),
      );

      expect(chars(source.search(':smile')), ['😼']);
      expect(source.search(':+1'), isEmpty);
    });

    test('a word found inside a word of the name, by a keyword, counts as '
        'the keyword', () {
      final results = EmojiSource(shipped).search(':hero');
      final superhero = results.firstWhere((r) => r.title == 'superhero');

      expect(superhero.highlights, isEmpty);
      expect(superhero.score, lessThanOrEqualTo(EmojiSource.emojiBands.other));
    });

    test('every word typed must start a word of the name or a keyword', () {
      final source = EmojiSource(
        EmojiTable.parse(
          'e\t👍\tthumbs up\t+1|good|hand\n'
          'e\t👎\tthumbs down\t-1|bad|hand\n'
          'e\t☝️\tindex pointing up\thand|point|up\n',
        ),
      );

      expect(chars(source.search(':thumbs up')), ['👍']);
      expect(chars(source.search(':up hand')), ['👍', '☝️']);
      expect(chars(source.search(':THUMBS')), ['👍', '👎']);
    });

    test('a colon alone says what to type, and Enter does nothing', () {
      final [hint] = EmojiSource(shipped).search(':');

      expect(hint.action, isA<NoAction>());
      expect(hint.remembered, isFalse);
      expect(EmojiSource(shipped).search(':  '), hasLength(1));
    });

    test('a name nothing has lists nothing', () {
      expect(EmojiSource(shipped).search(':qqqxj'), isEmpty);
    });

    test('lists no more than the bar shows', () {
      expect(
        EmojiSource(shipped).search(':f'),
        hasLength(EmojiSource.emojiLimit),
      );
    });

    test('a colon lists symbols too, after emoji that match as well; '
        'the one named comes first', () {
      final source = EmojiSource(shipped);

      expect(chars(source.search(':euro')).take(2), ['€', '💶']);
      expect(pasted(source.search(':degree').first), '°');
      expect(chars(source.search(':arrow')), contains('→'));
    });

    test('after a colon, the emoji of a band come before its symbols, so '
        'the limit leaves out symbols first', () {
      final source = EmojiSource(shipped);

      expect(chars(source.search(':arrow')), contains('➡️'));
      final isEmoji = [
        for (final c in chars(source.search(':l'))) shipped.byChar(c)!.isEmoji,
      ];
      expect(isEmoji.where((e) => e).length, greaterThan(10));
      // No emoji after the first symbol that is no emoji.
      expect(isEmoji.skipWhile((e) => e), everyElement(isFalse));
      expect(chars(source.search(':heart')).first, '❤️');
    });

    test('flags are found by their country', () {
      expect(chars(EmojiSource(shipped).search(':germany')), ['🇩🇪']);
    });

    test('emoji rank above apps that match as well, but under a snippet '
        'keyword', () {
      final [best, ...] = EmojiSource(shipped).search(':smile');

      expect(best.score, lessThan(14000));
      expect(best.score, greaterThan(6000));
    });
  });

  group('symbols by a word', () {
    test('a keyword lists symbols, pasted as text', () {
      final source = EmojiSource(shipped);

      expect(chars(source.search('euro')), contains('€'));
      expect(chars(source.search('degree')), contains('°'));
      expect(chars(source.search('plus')), contains('±'));
      expect(chars(source.search('arrow')), contains('→'));
      for (final r in source.search('arrow')) {
        expect(pasted(r), isNot(contains('\u{FE0F}')));
        expect(r.id, 'symbol:${pasted(r)}');
        expect(r.kind, ResultKind.emoji);
      }
    });

    test('an older character that is an emoji too is pasted as text', () {
      final source = EmojiSource(shipped);

      expect(chars(source.search('copyright')), contains('©'));
      expect(chars(source.search('copyright')), isNot(contains('©️')));
    });

    test('plus, minus and divide give the sign, not the coloured emoji', () {
      final source = EmojiSource(shipped);

      expect(pasted(source.search('plus').first), '+');
      expect(pasted(source.search('minus').first), '−');
      expect(pasted(source.search('divide').first), '÷');
      for (final word in ['plus', 'minus', 'divide', 'star', 'check']) {
        for (final c in ['➕', '➖', '➗', '⭐', '✅']) {
          expect(chars(source.search(word)), isNot(contains(c)));
        }
      }
    });

    test('in the table, only an emoji with a text form is a symbol', () {
      for (final e in shipped.entries.where((e) => e.isEmoji && e.isSymbol)) {
        expect(e.char, contains('\u{FE0F}'), reason: e.name);
      }
      final plus = shipped.byChar('➕')!;
      expect(plus.isSymbol, isFalse);
      expect(shipped.byChar('©️')!.isSymbol, isTrue);
    });

    test('a word typed without a colon lists symbols, all under the web '
        'search offered for any words, and use never lifts them', () {
      final source = EmojiSource(shipped);

      for (final word in [
        'clock', 'for', 'weather', 'long', 'image', 'face', 'note',
        // Even the whole name of one.
        'euro', 'degree', 'plus', 'arrow', 'copyright',
      ]) {
        final results = source.search(word);
        expect(results, isNotEmpty, reason: word);
        for (final r in results) {
          expect(r.score, lessThan(WebSource.offerScore), reason: word);
          expect(r.remembered, isFalse, reason: word);
        }
      }
    });

    test('the symbol named exactly comes first', () {
      final [first, ...] = EmojiSource(shipped).search('euro');

      expect(pasted(first), '€');
    });

    test('lists at most a few, so the rest are not pushed away', () {
      expect(
        EmojiSource(shipped).search('arrow'),
        hasLength(EmojiSource.symbolLimit),
      );
    });

    test('three letters must be a whole word; four may start one', () {
      final source = EmojiSource(shipped);

      expect(chars(source.search('yen')), contains('¥'));
      expect(source.search('pai'), isEmpty);
      expect(chars(source.search('pair')), contains('⇉'));
      expect(chars(source.search('degr')), contains('°'));
    });

    test('fewer than three letters, or more than one word, lists none', () {
      final source = EmojiSource(shipped);

      expect(source.search('eu'), isEmpty);
      expect(source.search('up'), isEmpty);
      expect(source.search('10 euro'), isEmpty);
      expect(source.search('euro sign'), isEmpty);
      expect(source.search(''), isEmpty);
    });

    test('a word with no colon lists no emoji that is not a symbol', () {
      expect(chars(EmojiSource(shipped).search('grinning')), isEmpty);
    });
  });

  test('neither an emoji\'s place nor the most use lifts it over the band '
      'above', () {
    const e = EmojiSource.emojiBands;
    const s = EmojiSource.symbolBands;
    const width = EmojiSource.symbolBandWidth;
    // After a colon, symbols follow the emoji in a band.
    final listed = shipped.entries.where((x) => x.isEmoji || x.isSymbol);
    final room = SearchEngine.maxUsageBonus;

    for (final gap in [
      e.whole - e.start,
      e.start - e.words,
      e.words - e.other,
    ]) {
      expect(gap, greaterThan(listed.length + room));
    }
    // Symbols without a colon: under the web offer, and Unicode's order
    // stays in its band. They are not remembered, so use adds nothing.
    final bands = [s.whole, s.first, s.word, s.keyword, s.start, s.other];
    expect(bands.first, lessThan(WebSource.offerScore));
    for (var i = 1; i < bands.length; i++) {
      expect(bands[i - 1] - bands[i], width);
    }
    expect(bands.last - width, greaterThanOrEqualTo(0));
    // The best emoji stays under a snippet's own keyword.
    expect(e.whole + 1 + room, lessThan(SnippetsSource.keywordScore));
  });

  test('a search looks only at entries with a word starting so', () {
    final source = EmojiSource(shipped);

    source.search(':thumbs');
    expect(shipped.lastLooked, lessThan(10));
    source.search('degree');
    expect(shipped.lastLooked, lessThan(10));
    // The longest word is the one looked up.
    source.search(':up thumbs');
    expect(shipped.lastLooked, lessThan(10));
  });
}
