import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/search/keywords.dart';
import 'package:watson/search/result.dart';
import 'package:watson/snippets/snippet.dart';
import 'package:watson/snippets/snippets_source.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/settings.dart';

import '../support/fakes.dart';

void main() {
  // A Saturday.
  final now = DateTime(2026, 3, 7, 9, 5, 30);

  group('expandSnippet', () {
    String expand(String template, {String? clipboard}) =>
        expandSnippet(template, now: now, clipboard: clipboard);

    test('plain text is unchanged', () {
      expect(expand('hello\nworld'), 'hello\nworld');
    });

    test('date and time have plain defaults', () {
      expect(expand('{date} {time}'), '2026-03-07 09:05');
    });

    test('date and time take a format', () {
      expect(
        expand('{date:%d/%m/%Y} at {time:%H:%M:%S}'),
        '07/03/2026 at 09:05:30',
      );
      expect(expand('{date:%A, %B %-d}'), 'Saturday, March 7');
      expect(expand('{date:%a %b %e %y}'), 'Sat Mar  7 26');
      expect(expand('{time:%-I:%M %p}'), '9:05 AM');
      expect(expand('{date:100%%}'), '100%');
    });

    test('afternoon and midnight on a twelve-hour clock', () {
      String at(int hour) =>
          expandSnippet('{time:%I %p}', now: DateTime(2026, 3, 7, hour));
      expect(at(0), '12 AM');
      expect(at(12), '12 PM');
      expect(at(15), '03 PM');
    });

    test('a format that is not understood is left as typed', () {
      expect(expand('{date:%Q}'), '{date:%Q}');
      expect(expand('{time:}'), '{time:}');
      expect(expand('{date:%}'), '{date:%}');
    });

    test('the clipboard is put in, or nothing when it is empty', () {
      expect(expand('see {clipboard}!', clipboard: 'abc'), 'see abc!');
      expect(expand('[{clipboard}]'), '[]');
    });

    test('what the clipboard holds is not expanded again', () {
      expect(expand('{clipboard}', clipboard: '{date}'), '{date}');
    });

    test('other braces are left alone', () {
      expect(expand('{foo} {} {clipboard:x}'), '{foo} {} {clipboard:x}');
      expect(
        expand('fn main() { println!("{}", x); }'),
        'fn main() { println!("{}", x); }',
      );
      expect(expand('{"a": 1}'), '{"a": 1}');
      expect(expand('a {date'), 'a {date');
    });

    test('a variable inside other braces still expands', () {
      expect(expand('{ {date}'), '{ 2026-03-07');
      expect(expand('{{clipboard}}', clipboard: 'x'), '{x}');
    });

    test('only a template with {clipboard} needs the clipboard', () {
      expect(snippetUsesClipboard('x {clipboard} y'), isTrue);
      expect(snippetUsesClipboard('x {date} y'), isFalse);
    });
  });

  group('Snippet', () {
    const signature = Snippet(name: 'Signature', keyword: 'sig', text: 'Bye');

    test('says what is wrong with it', () {
      String? problem(Snippet snippet) =>
          snippet.problem([signature], reserved: const Keywords().all);
      expect(problem(const Snippet(name: '', text: 'x')), contains('name'));
      expect(problem(const Snippet(name: 'A', text: ' \n')), contains('text'));
      expect(
        problem(const Snippet(name: 'A', keyword: 'a b', text: 'x')),
        contains('space'),
      );
      expect(
        problem(const Snippet(name: 'A', keyword: 'cb', text: 'x')),
        contains('already means'),
      );
      expect(
        problem(const Snippet(name: 'signature', text: 'x')),
        contains('already called'),
      );
      expect(
        problem(const Snippet(name: 'A', keyword: 'sig', text: 'x')),
        contains('already the keyword'),
      );
      expect(problem(const Snippet(name: 'A', text: 'x')), isNull);
    });

    test('survives being saved, and a bad entry is dropped', () {
      final settings = Settings.fromJson({
        'snippets': [
          signature.toJson(),
          {'name': 'No text'},
          'nonsense',
        ],
      });
      expect(settings.snippets, [signature]);
      expect(Settings.fromJson(settings.toJson()).snippets, [signature]);
    });
  });

  group('SnippetsSource', () {
    final source = SnippetsSource(const [
      Snippet(name: 'Email signature', keyword: 'sig', text: 'Kind regards'),
      Snippet(name: 'Home address', text: '1 High Street\nSpringfield'),
    ]);

    List<String> titles(String query) => [
      for (final result in source.search(query)) result.title,
    ];

    test('says nothing before the user types', () {
      expect(source.search(''), isEmpty);
    });

    test('a keyword typed whole puts its snippet above any app', () {
      final result = source.search('SIG').single;
      expect(result.title, 'Email signature');
      expect(result.score, SnippetsSource.keywordScore);
      expect(result.exclusive, isFalse);
      expect((result.action as PasteSnippet).template, 'Kind regards');
    });

    test('a snippet is found by its name, not by scattered letters', () {
      final result = source.search('addr').single;
      expect(result.title, 'Home address');
      expect(result.highlights, [5, 6, 7, 8]);
      expect(result.subtitle, '1 High Street Springfield');
      expect(source.search('hmad'), isEmpty);
    });

    test('sn lists them all, in order, and nothing else', () {
      final results = source.search('sn');
      expect(titles('sn'), ['Email signature', 'Home address']);
      expect(results.every((r) => r.exclusive), isTrue);
      expect(results[0].subtitle, 'sig · Kind regards');
      expect(results[0].score, greaterThan(results[1].score));
    });

    test('words after sn filter by name, keyword or text', () {
      expect(titles('sn home'), ['Home address']);
      expect(titles('sn sig'), ['Email signature']);
      expect(titles('sn springfield'), ['Home address']);
      expect(titles('snow'), isEmpty);
    });

    test('says so when there is nothing to list', () {
      final none = source.search('sn zebra').single;
      expect(none.title, 'No snippet contains “zebra”');
      expect(none.action, isA<NoAction>());

      final empty = SnippetsSource(const []).search('sn').single;
      expect(empty.title, 'No snippets yet');
    });
  });

  group('in the bar', () {
    late Fakes fakes;
    late ProviderContainer container;

    BarState state() => container.read(barControllerProvider);
    BarController controller() =>
        container.read(barControllerProvider.notifier);

    Future<void> start(List<Snippet> snippets) async {
      fakes = Fakes(apps: ['Signal'], now: () => now)
        ..settings.write(Settings(webOffer: false, snippets: snippets));
      container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      await controller().start();
    }

    test('Enter fills in the variables, then copies and pastes', () async {
      await start(const [
        Snippet(name: 'Stamp', keyword: 'st', text: '{date} re: {clipboard}'),
      ]);
      fakes.clipboard.text = 'invoice 42';
      controller().setQuery('st');
      expect(state().results.first.title, 'Stamp');

      await controller().openSelected();

      expect(fakes.clipboard.copied, ['2026-03-07 re: invoice 42']);
      expect(fakes.window.hides, 1);
      expect(fakes.window.pastes, 1);
    });

    test('an app that matches as well comes first', () async {
      await start(const [Snippet(name: 'Signal', text: 'x')]);
      controller().setQuery('sig');
      expect(
        [for (final r in state().results.take(2)) r.kind],
        [ResultKind.app, ResultKind.snippet],
      );
    });

    test('"Snippets" is found by name and shows the list', () async {
      await start(const [Snippet(name: 'Address', text: 'x')]);
      controller().setQuery('snipp');
      expect(state().results.first.title, 'Snippets');

      await controller().openSelected();

      expect(state().query, 'sn ');
      expect(state().results.single.title, 'Address');
    });
  });
}
