import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watson/ui/app.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/snippets/snippet.dart';
import 'package:watson/snippets/typed_snippets.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/providers.dart';
import 'package:watson/state/settings.dart';
import 'package:watson/state/settings_file.dart';
import 'package:watson/state/settings_sync.dart';
import 'package:watson/ui/settings/controls.dart';

import '../support/fakes.dart';

const sig = Snippet(name: 'Signature', keyword: 'sig', text: 'Best, Sam');
const sig2 = Snippet(name: 'Long signature', keyword: 'sig2', text: 'Sam X');
const addr = Snippet(name: 'Address', keyword: 'addr', text: '1 High St');

void main() {
  group('TypedSnippets', () {
    /// Types [text] one character at a time and gives every match.
    List<TypedMatch> type(TypedSnippets typed, String text) => [
      for (final rune in text.runes) ?typed.type(String.fromCharCode(rune)),
    ];

    test('a prefix and keyword typed in full is matched, with how many '
        'characters to take back', () {
      final typed = TypedSnippets(prefix: ';', snippets: [sig, addr]);
      final matches = type(typed, 'Thanks ;sig');
      expect(matches, hasLength(1));
      expect(matches.single.snippet, sig);
      expect(matches.single.erase, 4);
      expect(matches.single.after, '');
    });

    test('a keyword without its prefix, or with another, is not matched', () {
      final typed = TypedSnippets(prefix: ';', snippets: [sig]);
      expect(type(typed, 'design sig :sig'), isEmpty);
    });

    test('a longer prefix is taken back with the keyword', () {
      final typed = TypedSnippets(prefix: '//', snippets: [sig]);
      expect(type(typed, ';sig'), isEmpty);
      expect(type(typed, '//sig').single.erase, 5);
    });

    test('matching is exact, so capitals do not match a keyword', () {
      final typed = TypedSnippets(prefix: ';', snippets: [sig]);
      expect(type(typed, ';SIG ;Sig'), isEmpty);
    });

    test('when one keyword starts another, the next character decides', () {
      final typed = TypedSnippets(prefix: ';', snippets: [sig, sig2]);
      expect(type(typed, ';sig'), isEmpty);
      final shorter = type(typed, ' ').single;
      expect(shorter.snippet, sig);
      // The space was typed after the keyword, and is typed again.
      expect(shorter.erase, 5);
      expect(shorter.after, ' ');

      final longer = type(typed, ';sig2').single;
      expect(longer.snippet, sig2);
      expect(longer.erase, 5);
      expect(longer.after, '');
    });

    test('the character that decides can start the next keyword', () {
      final typed = TypedSnippets(prefix: ';', snippets: [sig, sig2]);
      expect(type(typed, ';sig;sig '), hasLength(2));
    });

    test('of two keywords typed at once, the longer is matched', () {
      const x = Snippet(name: 'X', keyword: 'x', text: 'ex');
      const ax = Snippet(name: 'AX', keyword: 'a;x', text: 'a and ex');
      final typed = TypedSnippets(prefix: ';', snippets: [x, ax]);
      final match = type(typed, ';a;x').single;
      expect(match.snippet, ax);
      expect(match.erase, 4);
    });

    test('Backspace takes back the last character typed', () {
      final typed = TypedSnippets(prefix: ';', snippets: [sig]);
      type(typed, ';six');
      typed.back();
      expect(type(typed, 'g').single.snippet, sig);
    });

    test('Backspace after a keyword another starts with expands neither', () {
      final typed = TypedSnippets(prefix: ';', snippets: [sig, sig2]);
      type(typed, ';sig');
      typed.back();
      expect(type(typed, ' '), isEmpty);
    });

    test('a reset forgets what was typed before it', () {
      final typed = TypedSnippets(prefix: ';', snippets: [sig, sig2]);
      type(typed, ';si');
      typed.reset();
      expect(typed.kept, 0);
      expect(type(typed, 'g'), isEmpty);

      // Nor is a keyword waiting on the next character expanded.
      type(typed, ';sig');
      typed.reset();
      expect(type(typed, ' '), isEmpty);
    });

    test('no more is kept than the longest prefix and keyword', () {
      final typed = TypedSnippets(prefix: ';', snippets: [sig, addr]);
      type(typed, 'A long sentence typed in another app, with no keyword');
      expect(typed.kept, 5);
      typed.reset();
      expect(typed.kept, 0);
    });

    test('after a match nothing typed is kept', () {
      final typed = TypedSnippets(prefix: ';', snippets: [sig]);
      type(typed, ';sig');
      expect(typed.kept, 0);
    });

    test('with no keyword to watch for, nothing is kept or matched', () {
      final typed = TypedSnippets(
        prefix: ';',
        snippets: const [Snippet(name: 'Plain', text: 'hello')],
      );
      expect(typed.watching, isFalse);
      expect(type(typed, ';'), isEmpty);
      expect(typed.kept, 0);
    });

    test('a snippet that asks for something is not matched, as there is no '
        'bar to ask in', () {
      const asks = Snippet(
        name: 'Reply',
        keyword: 're',
        text: 'Hello {input:Name}',
      );
      expect(typesItself(asks), isFalse);
      expect(typesItself(sig), isTrue);
      final typed = TypedSnippets(prefix: ';', snippets: [asks]);
      expect(typed.watching, isFalse);
      expect(type(typed, ';re'), isEmpty);
    });

    test('a character outside the first plane counts as one', () {
      const smile = Snippet(name: 'Smile', keyword: 'ok', text: '🙂');
      final typed = TypedSnippets(prefix: '👉', snippets: [smile]);
      expect(type(typed, '👉ok').single.erase, 3);
    });
  });

  group('snippetPrefixProblem', () {
    test('a mark of up to three characters can be used', () {
      for (final prefix in [';', '//', ';;;', '!', '\\']) {
        expect(snippetPrefixProblem(prefix), isNull, reason: prefix);
      }
    });

    test('empty, long, spaced, letters or digits cannot', () {
      for (final prefix in ['', ';;;;', '; ', 'x', ';1', 'é']) {
        expect(snippetPrefixProblem(prefix), isNotNull, reason: prefix);
      }
    });
  });

  group('Settings', () {
    test('expanding as you type is off by default, with ; as the prefix', () {
      expect(const Settings().typedSnippets, isFalse);
      expect(const Settings().snippetPrefix, ';');
    });

    test('both are kept, and a prefix that cannot be used is not', () {
      final read = Settings.fromJson(
        const Settings(typedSnippets: true, snippetPrefix: '//').toJson(),
      );
      expect(read.typedSnippets, isTrue);
      expect(read.snippetPrefix, '//');
      expect(
        Settings.fromJson({'snippetPrefix': 'abc'}).snippetPrefix,
        defaultSnippetPrefix,
      );
    });

    test('the switch is for each computer: not synced, and not taken from '
        'an imported file', () {
      expect(SettingsSync.private, contains('typedSnippets'));
      expect(SettingsSync.private, isNot(contains('snippetPrefix')));
      final text = SettingsFile.write(
        const Settings(typedSnippets: true, snippetPrefix: '//'),
      );
      final read = SettingsFile.read(
        text,
        current: const Settings(),
        folderExists: (_) => true,
        onMac: false,
      );
      expect(read.typedSnippets, isFalse);
      expect(read.snippetPrefix, '//');
    });
  });

  group('typing in another app', () {
    late ProviderContainer container;

    Future<Fakes> start({
      bool on = true,
      List<Snippet> snippets = const [sig, sig2],
    }) async {
      final fakes = Fakes(now: () => DateTime(2026, 3, 7, 9, 5))
        ..keyWatch = FakeKeyWatch();
      fakes.settings.write(
        Settings(webOffer: false, snippets: snippets, typedSnippets: on),
      );
      container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      await container.read(barControllerProvider.notifier).start();
      return fakes;
    }

    test('the keyboard is not watched until the switch is turned on', () async {
      final fakes = await start(on: false);
      expect(fakes.keyWatch!.watching, isFalse);
      fakes.keyWatch!.type(';sig ');
      await pumpEventQueue();
      expect(fakes.keyWatch!.replaced, isEmpty);

      container.read(settingsProvider.notifier).setTypedSnippets(true);
      expect(fakes.keyWatch!.watching, isTrue);
      container.read(settingsProvider.notifier).setTypedSnippets(false);
      expect(fakes.keyWatch!.watching, isFalse);
    });

    test('nor while no snippet has a keyword to watch for', () async {
      final fakes = await start(
        snippets: const [Snippet(name: 'Plain', text: 'hello')],
      );
      expect(fakes.keyWatch!.watching, isFalse);
      container.read(settingsProvider.notifier).setSnippets([sig]);
      expect(fakes.keyWatch!.watching, isTrue);
    });

    test('a keyword typed after the prefix is replaced by its snippet, '
        'answering the key that finished it', () async {
      final fakes = await start(snippets: const [sig]);
      fakes.keyWatch!.type('Hi ;sig');
      await pumpEventQueue();
      expect(fakes.keyWatch!.replaced, [
        (after: 7, erase: 4, text: 'Best, Sam'),
      ]);
    });

    test('the character that told two keywords apart is typed again after '
        'the snippet', () async {
      final fakes = await start();
      fakes.keyWatch!.type(';sig.');
      await pumpEventQueue();
      expect(fakes.keyWatch!.replaced.single.text, 'Best, Sam.');
      expect(fakes.keyWatch!.replaced.single.erase, 5);
    });

    test('variables are filled in as in the bar', () async {
      final fakes = await start(
        snippets: const [
          Snippet(name: 'Dated', keyword: 'd', text: '{date} {clipboard}'),
        ],
      );
      fakes.clipboard.text = 'copied';
      fakes.keyWatch!.type(';d');
      await pumpEventQueue();
      expect(fakes.keyWatch!.replaced.single.text, '2026-03-07 copied');
    });

    test(
      'a clipboard that cannot be read is left out, as in the bar',
      () async {
        final fakes = await start(
          snippets: const [
            Snippet(name: 'Dated', keyword: 'd', text: '{date} {clipboard}'),
          ],
        );
        fakes.clipboard.readFails = true;
        fakes.keyWatch!.type(';d');
        await pumpEventQueue();
        expect(fakes.keyWatch!.replaced.single.text, '2026-03-07 ');
      },
    );

    test('a keyword is not replaced once the switch is turned off while the '
        'clipboard is read', () async {
      final fakes = await start(
        snippets: const [
          Snippet(name: 'Pasted', keyword: 'p', text: '{clipboard}'),
        ],
      );
      final hold = fakes.clipboard.readHold = Completer<void>();
      fakes.keyWatch!.type(';p');
      await pumpEventQueue();
      container.read(settingsProvider.notifier).setTypedSnippets(false);
      hold.complete();
      await pumpEventQueue();
      expect(fakes.keyWatch!.replaced, isEmpty);
    });

    test('the keyboard is no longer watched once Watson closes', () async {
      final fakes = await start();
      expect(fakes.keyWatch!.watching, isTrue);
      container.dispose();
      expect(fakes.keyWatch!.asked.last, isFalse);
      expect(fakes.keyWatch!.watching, isFalse);
    });

    test(
      'a watch that cannot start is told of, until it is turned off',
      () async {
        final fakes = Fakes()..keyWatch = (FakeKeyWatch()..starts = false);
        fakes.settings.write(
          const Settings(webOffer: false, snippets: [sig], typedSnippets: true),
        );
        container = ProviderContainer(overrides: fakes.overrides);
        addTearDown(container.dispose);
        await container.read(barControllerProvider.notifier).start();
        await pumpEventQueue();
        final typer = container.read(snippetTyperProvider)!;
        expect(typer.failed.value, isTrue);
        container.read(settingsProvider.notifier).setTypedSnippets(false);
        await pumpEventQueue();
        expect(typer.failed.value, isFalse);
      },
    );

    test('a reset from the runner stops a keyword typed across it', () async {
      final fakes = await start(snippets: const [sig]);
      fakes.keyWatch!.type(';si');
      fakes.keyWatch!.reset();
      fakes.keyWatch!.type('g');
      fakes.keyWatch!.back();
      fakes.keyWatch!.type('g');
      await pumpEventQueue();
      expect(fakes.keyWatch!.replaced, isEmpty);
    });

    test('a changed prefix is watched for at once', () async {
      final fakes = await start(snippets: const [sig]);
      container.read(settingsProvider.notifier).setSnippetPrefix('//');
      fakes.keyWatch!.type(';sig //sig');
      await pumpEventQueue();
      expect(fakes.keyWatch!.replaced.single.erase, 5);
    });
  });

  group('Settings page', () {
    late ProviderContainer container;

    Future<Fakes> pumpSnippets(
      WidgetTester tester, {
      bool canWatch = true,
    }) async {
      tester.view.physicalSize = const Size(720, 468);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final fakes = Fakes()..keyWatch = canWatch ? FakeKeyWatch() : null;
      container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const WatsonApp(),
        ),
      );
      await container.read(barControllerProvider.notifier).start();
      fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.comma);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Snippets'));
      await tester.pumpAndSettle();
      return fakes;
    }

    final typingSwitch = find.byWidgetPredicate(
      (widget) =>
          widget is SettingsSwitch &&
          widget.label == 'Expand snippets as you type them',
    );

    testWidgets('the switch turns expanding on and off', (tester) async {
      final fakes = await pumpSnippets(tester);
      expect(typingSwitch, findsOneWidget);
      await tester.tap(typingSwitch);
      await tester.pumpAndSettle();
      expect(fakes.settings.read().typedSnippets, isTrue);
      expect(
        find.text('Give a snippet a keyword below to start.'),
        findsOneWidget,
      );
      await tester.tap(typingSwitch);
      await tester.pumpAndSettle();
      expect(fakes.settings.read().typedSnippets, isFalse);
    });

    testWidgets('the prefix is taken once it can be used', (tester) async {
      final fakes = await pumpSnippets(tester);
      final prefix = find.descendant(
        of: find.ancestor(
          of: find.text('Prefix'),
          matching: find.byType(SettingsRow),
        ),
        matching: find.byType(TextField),
      );
      await tester.enterText(prefix, 'ab');
      await tester.pumpAndSettle();
      expect(
        find.text('Use a mark such as ; or // rather than letters or digits.'),
        findsOneWidget,
      );
      expect(fakes.settings.read().snippetPrefix, ';');
      await tester.enterText(prefix, '//');
      await tester.pumpAndSettle();
      expect(fakes.settings.read().snippetPrefix, '//');
      expect(find.text('Typed before a keyword, as in //sig.'), findsOneWidget);
    });

    testWidgets('a snippet that asks for something says it expands from the '
        'bar alone', (tester) async {
      await pumpSnippets(tester);
      container.read(settingsProvider.notifier)
        ..setSnippets([
          sig,
          const Snippet(name: 'Reply', keyword: 're', text: 'Hi {input:Name}'),
        ])
        ..setTypedSnippets(true);
      await tester.pumpAndSettle();
      final remark = find.text(
        'Asks for something first, so it expands from the bar alone.',
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('snippet-Reply')),
          matching: remark,
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('snippet-Signature')),
          matching: remark,
        ),
        findsNothing,
      );
    });

    testWidgets('when the keyboard cannot be watched, the switch says so', (
      tester,
    ) async {
      final fakes = await pumpSnippets(tester);
      fakes.keyWatch!.starts = false;
      container.read(settingsProvider.notifier)
        ..setSnippets([sig])
        ..setTypedSnippets(true);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Watson could not watch the keyboard. Turn this off and on again '
          'to try once more.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('where the keyboard cannot be watched there is no switch', (
      tester,
    ) async {
      await pumpSnippets(tester, canWatch: false);
      expect(typingSwitch, findsNothing);
      expect(find.text('Prefix'), findsNothing);
    });
  });
}
