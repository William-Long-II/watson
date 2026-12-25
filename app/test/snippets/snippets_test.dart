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

    test('an input is what was typed for its name, wherever it is used', () {
      expect(
        expandSnippet(
          'Dear {input:Name}, re {input:Topic}. Thanks, {input: Name }',
          now: now,
          inputs: const {'Name': 'Ada', 'Topic': 'tea'},
        ),
        'Dear Ada, re tea. Thanks, Ada',
      );
    });

    test('an input not given is nothing, and one with no name is left', () {
      expect(expand('[{input:Name}]'), '[]');
      expect(expand('{input:} {input: }'), '{input:} {input: }');
    });

    test('what is typed for an input is not expanded again', () {
      expect(
        expandSnippet(
          '{input:X}',
          now: now,
          inputs: const {'X': '{date} {input:X}'},
        ),
        '{date} {input:X}',
      );
    });

    test('each input name is asked once, in the order first used', () {
      expect(snippetInputs('{input:B} {date} {input:A} {input: B } {input:}'), [
        'B',
        'A',
      ]);
      expect(snippetInputs('{date} {clipboard} {foo}'), isEmpty);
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

    test('a long text is cut for its row, never inside an emoji', () {
      final long = SnippetsSource([
        Snippet(name: 'Long', text: '${'a' * 78}😀 and more'),
      ]);
      expect(long.search('long').single.subtitle, '${'a' * 78}…');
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
      // Nothing was typed, and the text is in Settings already.
      expect(fakes.clipboard.concealed, [false]);
      expect(fakes.window.hides, 1);
      expect(fakes.window.pastes, 1);
    });

    test('asks for each input in the bar, a name used twice once, then '
        'pastes', () async {
      await start(const [
        Snippet(
          name: 'Reply',
          keyword: 're',
          text: 'Hi {input:Name}, about {input:Topic}. Bye {input:Name}',
        ),
      ]);
      controller().setQuery('re');
      await controller().openSelected();

      expect(fakes.window.hides, 0);
      expect(state().filling?.field, 'Name');
      expect(state().query, '');
      final first = state().results.single;
      expect(first.title, 'Name');
      expect(first.subtitle, 'Type a value for Reply · 1 of 2');
      expect(first.action.label, 'Next');

      controller().setQuery('Ada');
      await controller().openSelected();
      expect(state().filling?.field, 'Topic');
      expect(state().query, '');
      expect(state().results.single.action.label, 'Paste');
      expect(fakes.clipboard.copied, isEmpty);

      controller().setQuery('the bill');
      await controller().openSelected();

      expect(fakes.clipboard.copied, ['Hi Ada, about the bill. Bye Ada']);
      // So no clipboard history keeps what was typed.
      expect(fakes.clipboard.concealed, [true]);
      expect(fakes.window.hides, 1);
      expect(fakes.window.pastes, 1);
      expect(state().filling, isNull);
    });

    test(
      'stopping partway pastes nothing and goes back to the search',
      () async {
        await start(const [
          Snippet(name: 'Reply', keyword: 're', text: '{input:A} {input:B}'),
        ]);
        controller().setQuery('re');
        await controller().openSelected();
        controller().setQuery('first');
        await controller().openSelected();

        expect(controller().stopFilling(), isTrue);

        expect(state().filling, isNull);
        expect(state().query, 're');
        expect(state().results.first.title, 'Reply');
        expect(fakes.clipboard.copied, isEmpty);
        expect(fakes.window.hides, 0);
        // Asked again, it starts from the first field.
        await controller().openSelected();
        expect(state().filling?.field, 'A');
        // With nothing being filled in, there is nothing to stop.
        controller().stopFilling();
        expect(controller().stopFilling(), isFalse);
      },
    );

    test('what is typed for a field is not put back by Up', () async {
      await start(const [
        Snippet(name: 'Secret', keyword: 'pw', text: '{input:Password}'),
      ]);
      controller().setQuery('pw');
      await controller().openSelected();
      expect(controller().recallEarlier(), isFalse);
      controller().setQuery('hunter2');
      await controller().openSelected();
      expect(fakes.clipboard.copied, ['hunter2']);

      expect(controller().recallEarlier(), isTrue);
      expect(state().query, 'pw');
      expect(controller().recallEarlier(), isTrue);
      expect(state().query, 'pw');
    });

    test('stopping partway highlights the snippet again, not the row '
        'that comes first', () async {
      await start(const [
        Snippet(name: 'Signature', keyword: 'sg', text: 'From {input:Name}'),
      ]);
      controller().setQuery('sig');
      // Used far more than the snippet, so Signal stays first even
      // after choosing Signature counts as a use.
      final signal = state().results.first.id;
      for (var i = 0; i < 30; i++) {
        fakes.usage.record(signal, typed: 'sig');
      }
      controller().setQuery('sig');
      expect(state().results.first.title, 'Signal');
      controller().select(
        state().results.indexWhere((row) => row.title == 'Signature'),
      );
      expect(state().selectedResult?.title, 'Signature');
      await controller().openSelected();
      expect(state().filling, isNotNull);

      controller().stopFilling();

      expect(state().query, 'sig');
      expect(state().results.first.title, 'Signal');
      expect(state().selectedResult?.title, 'Signature');
    });

    test('closing the bar partway forgets the fields', () async {
      await start(const [
        Snippet(name: 'Reply', keyword: 're', text: '{input:A}'),
      ]);
      controller().setQuery('re');
      await controller().openSelected();
      await controller().dismiss();

      expect(state().filling, isNull);
      controller().setQuery('re');
      expect(state().results.first.title, 'Reply');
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
