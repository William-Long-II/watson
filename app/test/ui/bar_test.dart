import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/snippets/snippet.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/settings.dart';
import 'package:watson/ui/action_list.dart';
import 'package:watson/ui/app.dart';
import 'package:watson/ui/bar.dart';
import 'package:watson/ui/hints.dart';
import 'package:watson/ui/preview.dart';
import 'package:watson/ui/settings/controls.dart';
import 'package:watson/ui/words.dart';

import '../support/fakes.dart';

void main() {
  Future<Fakes> pumpBar(
    WidgetTester tester, {
    List<String> apps = const ['Calc', 'Notepad', 'Paint'],
    bool hotkeyFree = true,
    List<String> files = const [],
    List<Snippet> snippets = const [],
    bool webOffer = true,
  }) async {
    // The real window is 720 x 468 logical pixels and never resizes.
    tester.view.physicalSize = const Size(720, 468);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final fakes = Fakes(apps: apps)..window.hotkeyFree = hotkeyFree;
    fakes.files.files = files;
    if (snippets.isNotEmpty || !webOffer) {
      fakes.settings.write(Settings(snippets: snippets, webOffer: webOffer));
    }
    final container = ProviderContainer(overrides: fakes.overrides);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const WatsonApp()),
    );
    await container.read(barControllerProvider.notifier).start();
    fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
    await tester.pumpAndSettle();
    return fakes;
  }

  // Titles are rich text, so the matched letters can be picked out.
  Finder title(String text) => find.text(text, findRichText: true);
  Finder row(String text) =>
      find.ancestor(of: title(text), matching: find.byType(ChoiceRow));
  Finder highlighted(String text) =>
      find.descendant(of: row(text), matching: find.text('Enter'));

  testWidgets('shows a progress line until the apps are found', (tester) async {
    final fakes = Fakes(apps: ['Calc']);
    final container = ProviderContainer(overrides: fakes.overrides);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const WatsonApp()),
    );

    expect(find.text('Finding your apps…'), findsOneWidget);
  });

  testWidgets('a snippet field is asked for in the bar, and Escape goes '
      'back to the search before it closes the bar', (tester) async {
    final fakes = await pumpBar(
      tester,
      snippets: const [
        Snippet(name: 'Reply', keyword: 're', text: 'Hi {input:Name}'),
      ],
    );
    await tester.enterText(find.byType(TextField), 're');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.text('Name'), findsWidgets);
    expect(find.text('Type a value for Reply'), findsOneWidget);
    expect(find.text('SNIPPET'), findsOneWidget);
    expect(find.byIcon(Icons.edit_rounded), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Ad');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextField, 're'), findsOneWidget);
    expect(title('Reply'), findsOneWidget);
    expect(fakes.window.hides, 0);
    expect(fakes.clipboard.copied, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(fakes.window.hides, 1);
  });

  group('Ctrl+Z does not bring back what was typed for a snippet field', () {
    const secret = Snippet(
      name: 'Login',
      keyword: 'li',
      text: '{input:User} {input:Password}',
    );

    // Typed key by key, as a person would, so each lands in the field's
    // undo history.
    Future<void> type(WidgetTester tester, String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump(const Duration(seconds: 1));
    }

    Future<void> undo(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    String field(WidgetTester tester) =>
        tester.widget<TextField>(find.byType(TextField)).controller!.text;

    Future<void> ask(WidgetTester tester) async {
      await type(tester, 'li');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await type(tester, 'ada');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
    }

    testWidgets('in the next field', (tester) async {
      await pumpBar(tester, snippets: const [secret]);
      await ask(tester);
      expect(find.text('Password'), findsWidgets);

      await undo(tester);

      expect(field(tester), isNot(contains('ada')));
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('after Escape', (tester) async {
      await pumpBar(tester, snippets: const [secret]);
      await ask(tester);
      await type(tester, 'hunter2');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(field(tester), 'li');

      await undo(tester);
      await undo(tester);

      expect(field(tester), isNot(contains('hunter2')));
      expect(field(tester), isNot(contains('ada')));
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('after pasting, with the bar open again', (tester) async {
      final fakes = await pumpBar(tester, snippets: const [secret]);
      await ask(tester);
      await type(tester, 'hunter2');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(fakes.clipboard.copied, ['ada hunter2']);
      fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
      await tester.pumpAndSettle();

      await undo(tester);
      await undo(tester);

      expect(field(tester), isNot(contains('hunter2')));
      expect(field(tester), isNot(contains('ada')));
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  testWidgets('the footer says Esc goes back while a snippet field is '
      'asked for', (tester) async {
    await pumpBar(
      tester,
      snippets: const [
        Snippet(name: 'Reply', keyword: 're', text: 'Hi {input:Name}'),
      ],
    );
    expect(find.text('Close'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 're');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.text('Back'), findsOneWidget);
    expect(find.text('Close'), findsNothing);
  });

  testWidgets('typing narrows the list', (tester) async {
    await pumpBar(tester);

    await tester.enterText(find.byType(TextField), 'note');
    await tester.pump();

    expect(title('Notepad'), findsOneWidget);
    expect(title('Calc'), findsNothing);
  });

  testWidgets('a query with no match says so and suggests what to try', (
    tester,
  ) async {
    await pumpBar(tester);

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump();

    expect(find.text('No matches for “zzz”'), findsOneWidget);
    expect(find.textContaining('Try part of the name'), findsOneWidget);
  });

  testWidgets('arrow keys move the highlight and Enter opens that app', (
    tester,
  ) async {
    final fakes = await pumpBar(tester);
    expect(highlighted('Calc'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(highlighted('Notepad'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    expect(fakes.opener.opened, ['C:\\apps\\Notepad.lnk']);
    expect(fakes.window.hides, 1);
  });

  testWidgets('Shift+Enter marks clipboard entries; Enter pastes them', (
    tester,
  ) async {
    final fakes = await pumpBar(tester);
    fakes.history
      ..addText('first')
      ..addText('second');
    await tester.enterText(find.byType(TextField), 'cb');
    await tester.pump();

    Future<void> shiftEnter() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
    }

    await shiftEnter();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await shiftEnter();
    expect(fakes.window.hides, 0);
    expect(find.textContaining('Marked 2'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(fakes.clipboard.copied, ['second\nfirst']);
  });

  testWidgets('with Ctrl held too, Shift+Enter still marks', (tester) async {
    final fakes = await pumpBar(tester);
    fakes.history.addText('only');
    await tester.enterText(find.byType(TextField), 'cb');
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    expect(find.textContaining('Marked 1'), findsOneWidget);
    expect(fakes.clipboard.copied, isEmpty);
  });

  testWidgets('with no row chosen, a screen reader is told how many '
      'there are', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpBar(tester, apps: [], webOffer: false);
    await tester.runAsync(() => pumpEventQueue());
    tester.takeAnnouncements();

    // With the web search not offered, a lone symbol is not chosen.
    for (final (word, said) in [
      ('euro', '1 result, none chosen'),
      ('pound', '2 results, none chosen'),
    ]) {
      await tester.enterText(find.byType(TextField), word);
      await tester.pumpAndSettle();
      expect([for (final a in tester.takeAnnouncements()) a.message], [said]);
    }
    semantics.dispose();
  });

  testWidgets('marking says so, by Shift+Enter or the action list', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final fakes = await pumpBar(tester);
    fakes.history.addText('only');
    await tester.enterText(find.byType(TextField), 'cb');
    await tester.pump();
    tester.takeAnnouncements();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect([for (final a in tester.takeAnnouncements()) a.message], ['Marked']);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'unmark');
    await tester.pump();
    tester.takeAnnouncements();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(
      [for (final a in tester.takeAnnouncements()) a.message],
      ['Unmarked'],
    );
    semantics.dispose();
  });

  testWidgets('Shift+Enter elsewhere is Enter', (tester) async {
    final fakes = await pumpBar(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(fakes.opener.opened, ['C:\\apps\\Calc.lnk']);
  });

  testWidgets('Up on an empty bar puts back what was typed before', (
    tester,
  ) async {
    final fakes = await pumpBar(tester);
    String typed() =>
        tester.widget<TextField>(find.byType(TextField)).controller!.text;
    Future<void> open(String query) async {
      await tester.enterText(find.byType(TextField), query);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
    }

    Future<void> up() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
    }

    Future<void> escape() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    }

    await open('note');
    await open('pai');
    await open('note');
    // Nothing found opens nothing, and a keyword only shows a list:
    // neither is kept.
    await open('zzz');
    await open('new no');
    expect(fakes.opener.opened, hasLength(3));
    await escape();
    expect(typed(), '');
    // Held down, Up only moves the highlight.
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(typed(), '');

    await up();
    expect(typed(), 'note');
    // Typed over, Up moves the highlight again.
    await tester.enterText(find.byType(TextField), 'p');
    await tester.pump();
    expect(highlighted('Paint'), findsOneWidget);
    await up();
    expect(typed(), 'p');
    expect(highlighted('Paint'), findsNothing);

    await escape();
    await up();
    expect(typed(), 'note');
    await up();
    expect(typed(), 'pai');
    expect(highlighted('Paint'), findsOneWidget);
    // Once each, and the oldest stays, highlight and all.
    await up();
    expect(typed(), 'pai');
    expect(highlighted('Paint'), findsOneWidget);
  });

  testWidgets('Restart is done only on a second Enter, and said so', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final fakes = await pumpBar(tester);
    await tester.enterText(find.byType(TextField), 'restart');
    await tester.pump();
    tester.takeAnnouncements();

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(fakes.system.ran, isEmpty);
    expect(fakes.window.hides, 0);
    expect(find.text('Enter again to restart'), findsOneWidget);
    expect([
      for (final a in tester.takeAnnouncements()) a.message,
    ], contains('Enter again to restart'));

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(fakes.window.hides, 1);
    expect(fakes.system.ran, [SystemCommand.restart]);
    semantics.dispose();
  });

  testWidgets('asked, a click asks too, and typing takes the question back', (
    tester,
  ) async {
    final fakes = await pumpBar(tester);
    await tester.enterText(find.byType(TextField), 'shut');
    await tester.pump();

    await tester.tap(title('Shut Down'));
    await tester.pump();
    expect(find.text('Enter again to shut down'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'shut d');
    await tester.pump();
    expect(find.text('Enter again to shut down'), findsNothing);

    // Asked anew, so not done.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(fakes.system.ran, isEmpty);
    await tester.tap(title('Shut Down'));
    await tester.pumpAndSettle();
    expect(fakes.system.ran, [SystemCommand.shutDown]);
  });

  testWidgets('Ctrl and a number asks first too', (tester) async {
    final fakes = await pumpBar(tester);
    await tester.enterText(find.byType(TextField), 'restart');
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.pump();
    expect(fakes.system.ran, isEmpty);
    // Said in place of the number, Ctrl still down.
    expect(find.text('Enter again to restart'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(fakes.system.ran, [SystemCommand.restart]);
  });

  testWidgets('Lock is done at once', (tester) async {
    final fakes = await pumpBar(tester);
    await tester.enterText(find.byType(TextField), 'lock');
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(fakes.system.ran, [SystemCommand.lock]);
  });

  testWidgets('a sound output is found by name as the bar opens', (
    tester,
  ) async {
    final fakes = await pumpBar(tester);
    // Plugged in while the bar was down.
    fakes.system.soundOutputs = const [
      SoundOutput(id: 'a', name: 'Speakers (Realtek)', inUse: true),
      SoundOutput(id: 'b', name: 'Headphones (WH-1000XM4)'),
    ];
    fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'headph');
    await tester.pump();

    expect(find.text('Sound output'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(fakes.system.used, ['b']);
  });

  testWidgets('Volume Up turns it up from where it stands', (tester) async {
    final fakes = await pumpBar(tester);
    fakes.system.levels[Level.volume] = 35;
    await tester.enterText(find.byType(TextField), 'volume up');
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(fakes.system.levels[Level.volume], 45);
  });

  testWidgets('Esc hides the bar and empties the field', (tester) async {
    final fakes = await pumpBar(tester);
    await tester.enterText(find.byType(TextField), 'note');
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();

    expect(fakes.window.hides, 1);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '',
    );
    expect(title('Calc'), findsOneWidget);
  });

  testWidgets('clicking a row opens it', (tester) async {
    final fakes = await pumpBar(tester);

    await tester.tap(title('Paint'));
    await tester.pump();

    expect(fakes.opener.opened, ['C:\\apps\\Paint.lnk']);
  });

  testWidgets('Ctrl and a number opens that row, shown while Ctrl is down', (
    tester,
  ) async {
    final fakes = await pumpBar(tester);
    expect(find.text('3'), findsNothing);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    for (final n in ['1', '2', '3']) {
      expect(find.text(n), findsOneWidget);
    }
    // In place of what Enter does: only the footer still names it.
    expect(find.text('Enter'), findsOneWidget);
    expect(find.text('4'), findsNothing);
    // More rows than there are.
    await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
    expect(fakes.opener.opened, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    expect(fakes.opener.opened.single, endsWith('Paint.lnk'));
    expect(find.text('3'), findsNothing);
  });

  testWidgets('AltGr and a number types, and opens nothing', (tester) async {
    final fakes = await pumpBar(tester);

    // How Windows gives AltGr.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altRight);
    await tester.pump();
    expect(find.text('2'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    expect(fakes.opener.opened, isEmpty);
  });

  testWidgets('the numbers are gone when the bar is next shown', (
    tester,
  ) async {
    final fakes = await pumpBar(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.digit1);
    await tester.pumpAndSettle();
    expect(fakes.window.hides, 1);

    // Ctrl was let go where the bar could not see it.
    fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
    await tester.pumpAndSettle();
    expect(find.text('2'), findsNothing);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.digit1);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  });

  testWidgets('Ctrl and 1 opens the first row in view, once scrolled', (
    tester,
  ) async {
    final fakes = await pumpBar(
      tester,
      apps: [for (var i = 10; i < 40; i++) 'App $i'],
    );
    for (var i = 0; i < 15; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    }
    await tester.pumpAndSettle();
    final list = tester.getRect(find.byType(ListView));
    final firstInView = [
      for (var i = 10; i < 40; i++)
        if (title('App $i').evaluate().isNotEmpty &&
            list.contains(tester.getCenter(title('App $i'))))
          'App $i',
    ].first;

    final scrolled = tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          ),
        )
        .position
        .pixels;
    expect(firstInView, isNot('App 10'));
    // Without a modifier a digit is only typed.
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    expect(fakes.opener.opened, isEmpty);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(
      tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            ),
          )
          .position
          .pixels,
      scrolled,
    );
    // The number sits on the row it opens.
    expect(
      tester.getCenter(find.text('1')).dy,
      closeTo(tester.getCenter(title(firstInView)).dy, 10),
    );
    // Scrolled, ten rows are half in view; only nine keys open them.
    expect(find.text('9'), findsOneWidget);
    expect(find.text('10'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.numpad1);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    expect(fakes.opener.opened.single, endsWith('$firstInView.lnk'));
  });

  testWidgets('scrolled with Ctrl down, the numbers move with the rows', (
    tester,
  ) async {
    final fakes = await pumpBar(
      tester,
      apps: [for (var i = 10; i < 40; i++) 'App $i'],
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    final list = find.descendant(
      of: find.byType(ListView),
      matching: find.byType(Scrollable),
    );
    // Padding, a heading and three rows scrolled past, and [hidden] of
    // the fourth, App 13: which row is numbered 1.
    Future<void> numberedOne(double hidden, String app) async {
      tester
          .state<ScrollableState>(list)
          .position
          .jumpTo(6 + 28 + 38 * 3 + hidden);
      await tester.pump();
      expect(
        tester.getCenter(find.text('1')).dy,
        closeTo(tester.getCenter(title(app)).dy, 10),
      );
    }

    // Less than half of it hidden, it counts; more, and it does not.
    await numberedOne(16, 'App 13');
    await numberedOne(25, 'App 14');
    await numberedOne(10, 'App 13');

    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(fakes.opener.opened.single, endsWith('App 13.lnk'));
  });

  testWidgets('arrowing past the last visible row scrolls it into view', (
    tester,
  ) async {
    await pumpBar(tester, apps: [for (var i = 10; i < 40; i++) 'App $i']);
    expect(title('App 30').hitTestable(), findsNothing);

    for (var i = 0; i < 20; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    }
    await tester.pump();

    expect(highlighted('App 30'), findsOneWidget);
  });

  testWidgets('groups rows under headings and marks the matched letters', (
    tester,
  ) async {
    await pumpBar(tester);
    expect(find.text('APPS'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'pad');
    await tester.pump();

    final text = tester.widget<RichText>(
      find
          .descendant(of: row('Notepad'), matching: find.byType(RichText))
          .first,
    );
    final spans = <TextSpan>[];
    text.text.visitChildren((span) {
      if (span is TextSpan && span.text != null) spans.add(span);
      return true;
    });
    expect(spans[1].style!.fontWeight, FontWeight.w600);
  });

  testWidgets('the up arrow on the first row comes round to the last', (
    tester,
  ) async {
    await pumpBar(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();

    expect(highlighted('Paint'), findsOneWidget);
  });

  testWidgets('the footer names the keys and the hotkey', (tester) async {
    await pumpBar(tester);

    expect(find.text('Move'), findsOneWidget);
    expect(find.text('Close'), findsOneWidget);
    expect(find.text(Hotkey.altSpace.label), findsOneWidget);
  });

  testWidgets('warns when the hotkey belongs to another app', (tester) async {
    await pumpBar(tester, hotkeyFree: false);

    expect(
      find.text('${Hotkey.altSpace.label} is used by another app'),
      findsOneWidget,
    );
  });

  group('the preview pane', () {
    Future<void> ctrlP(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    Future<void> escape(WidgetTester tester) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }

    Finder pane() => find.byType(PreviewPane);

    testWidgets('Ctrl+P shows a copied text in full at the right, and the '
        'list gives up the room', (tester) async {
      final semantics = tester.ensureSemantics();
      final fakes = await pumpBar(tester);
      fakes.history.addText('first line\nsecond line');
      await tester.enterText(find.byType(TextField), 'cb');
      await tester.pump();
      expect(find.text('Preview'), findsOneWidget);
      tester.takeAnnouncements();

      await ctrlP(tester);

      expect(find.text('first line\nsecond line'), findsOneWidget);
      expect(
        tester.getSize(find.byType(ListView)).width,
        720 - PreviewPane.width - 1,
      );
      expect(tester.getSize(find.byType(Scaffold)), const Size(720, 468));
      expect(find.text('Hide preview'), findsOneWidget);
      // Esc comes first, so it is the last hint clipped.
      expect(
        tester.getTopLeft(find.text('Back')).dx,
        lessThan(tester.getTopLeft(find.text('Hide preview')).dx),
      );
      expect([
        for (final a in tester.takeAnnouncements()) a.message,
      ], contains('Preview shown'));
      semantics.dispose();
    });

    // In view and not cut short: inside the hints, and drawn.
    void whole(WidgetTester tester, String label) {
      final hint = find.text(label);
      expect(hint.hitTestable(), findsOneWidget, reason: label);
      final room = tester.getRect(find.byType(Hints));
      final rect = tester.getRect(hint);
      expect(rect.left, greaterThanOrEqualTo(room.left), reason: label);
      expect(rect.right, lessThanOrEqualTo(room.right), reason: label);
    }

    for (final hotkeyFree in [true, false]) {
      testWidgets('on a file row the footer keeps Esc and the preview key '
          'whole, the pane open or shut'
          '${hotkeyFree ? '' : ', beside the hotkey warning'}', (tester) async {
        await pumpBar(
          tester,
          hotkeyFree: hotkeyFree,
          files: const [r'C:\Users\sam\Documents\report.pdf'],
        );
        await tester.enterText(find.byType(TextField), 'report');
        await tester.pump();
        whole(tester, 'Close');
        // Beside the warning, in the tests' wide letters, only Esc fits.
        if (hotkeyFree) whole(tester, 'Preview');

        await ctrlP(tester);
        whole(tester, 'Back');
        if (hotkeyFree) whole(tester, 'Hide preview');
        // Left out whole rather than cut short: the least needed go.
        expect(find.text('Move').hitTestable(), findsNothing);
      });
    }

    testWidgets('a very long title ends in "…" on one line, in the list '
        'beside the pane too', (tester) async {
      final name = '${'quarterly report ' * 20}final.pdf';
      await pumpBar(tester, files: ['C:\\Users\\sam\\Documents\\$name']);
      await tester.enterText(find.byType(TextField), 'final');
      await tester.pump();

      void fits() {
        final text = find.descendant(
          of: find.byType(ResultRow),
          matching: title(name),
        );
        final paragraph = tester.renderObject<RenderParagraph>(text.first);
        expect(paragraph.didExceedMaxLines, isTrue);
        expect(paragraph.maxLines, 1);
        expect(paragraph.overflow, TextOverflow.ellipsis);
        expect(
          tester.getRect(text.first).right,
          lessThanOrEqualTo(tester.getRect(find.byType(ListView)).right),
        );
        expect(tester.takeException(), isNull);
      }

      fits();
      await ctrlP(tester);
      fits();
    });

    testWidgets('stays open from row to row, saying when one has nothing '
        'to show, until Ctrl+P again', (tester) async {
      await pumpBar(tester);
      await tester.enterText(find.byType(TextField), 'calc');
      await tester.pump();
      // An app has nothing more to show, so the key is not offered.
      expect(find.text('Preview'), findsNothing);

      await ctrlP(tester);
      expect(find.text('Nothing to preview'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'paint');
      await tester.pumpAndSettle();
      expect(pane(), findsOneWidget);

      await ctrlP(tester);
      expect(pane(), findsNothing);
      expect(tester.getSize(find.byType(ListView)).width, 720);
    });

    testWidgets('follows the chosen row', (tester) async {
      final fakes = await pumpBar(tester);
      fakes.history.addText('older copy');
      fakes.history.addText('newer copy');
      await tester.enterText(find.byType(TextField), 'cb');
      await tester.pump();
      await ctrlP(tester);
      final shown = find.descendant(of: pane(), matching: find.byType(Text));
      expect(tester.widget<Text>(shown).data, 'newer copy');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(shown).data, 'older copy');
    });

    testWidgets('the bar going away while it is open puts it away', (
      tester,
    ) async {
      final fakes = await pumpBar(tester);
      await ctrlP(tester);
      expect(pane(), findsOneWidget);

      fakes.window.emit(const BarBlurred());
      await tester.pumpAndSettle();
      fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
      await tester.pumpAndSettle();

      expect(fakes.window.hides, 1);
      expect(pane(), findsNothing);
    });

    testWidgets('Escape puts it away before it closes the bar, and the bar '
        'opens again without it', (tester) async {
      final fakes = await pumpBar(tester);
      await ctrlP(tester);
      expect(find.text('Back'), findsOneWidget);

      await escape(tester);
      expect(pane(), findsNothing);
      expect(fakes.window.hides, 0);
      expect(find.text('Close'), findsOneWidget);

      await ctrlP(tester);
      await escape(tester);
      await escape(tester);
      expect(fakes.window.hides, 1);
      fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
      await tester.pumpAndSettle();
      expect(pane(), findsNothing);
    });
  });

  group('the action list', () {
    // The fake catalog splits paths at backslashes on every platform;
    // only the path a file is opened by follows the platform.
    const docs = r'C:\Users\sam\Documents';
    const files = ['$docs\\report.pdf', '$docs\\report notes.txt'];
    final reportPdf = endsWith('report.pdf');
    Finder list() => find.byType(ActionList);
    Finder field() => find.byType(TextField).first;
    TextField search(WidgetTester tester) =>
        tester.widget<TextField>(find.byType(TextField).first);

    Future<void> withCommand(
      WidgetTester tester,
      LogicalKeyboardKey key,
    ) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    Future<Fakes> openOn(WidgetTester tester, String query) async {
      final fakes = await pumpBar(tester, files: files);
      await tester.enterText(field(), query);
      await tester.pump();
      await withCommand(tester, LogicalKeyboardKey.keyK);
      expect(list(), findsOneWidget);
      return fakes;
    }

    testWidgets('Ctrl+K lists what a file can do, and runs the one chosen', (
      tester,
    ) async {
      final fakes = await openOn(tester, 'report pdf');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(fakes.opener.revealed, [reportPdf]);
      expect(fakes.opener.opened, isEmpty);
      expect(fakes.window.hides, 1);
      expect(list(), findsNothing);
    });

    testWidgets(
      'Esc goes back to the search field, which keeps what was typed',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final fakes = await openOn(tester, 'report pdf');

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        expect(list(), findsNothing);
        expect(fakes.window.hides, 0);
        expect(search(tester).controller!.text, 'report pdf');
        expect(search(tester).focusNode!.hasFocus, isTrue);
        expect(tester.takeAnnouncements().last.message, 'report.pdf, 1 of 1');
        semantics.dispose();
      },
    );

    testWidgets('choosing another row closes it', (tester) async {
      await openOn(tester, 'report');
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ActionList)),
      );

      container.read(barControllerProvider.notifier).move(1);
      await tester.pumpAndSettle();

      expect(list(), findsNothing);
    });

    testWidgets('the bar going away closes it', (tester) async {
      final fakes = await openOn(tester, 'report pdf');
      fakes.window.emit(const BarBlurred());
      await tester.pumpAndSettle();
      fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
      await tester.pumpAndSettle();

      expect(fakes.window.hides, 1);
      expect(list(), findsNothing);
    });

    testWidgets(
      'the bar going away closes it on the row first under Recent',
      // Linux offers nothing more for an app.
      skip: Platform.isLinux,
      (tester) async {
        final fakes = await pumpBar(tester);
        await tester.enterText(field(), 'calc');
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
        await tester.pumpAndSettle();

        // Nothing typed: Calc, opened last, is the row under Recent.
        await withCommand(tester, LogicalKeyboardKey.keyK);
        await tester.pumpAndSettle();
        expect(list(), findsOneWidget);
        fakes.window.emit(const BarBlurred());
        await tester.pumpAndSettle();
        fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
        await tester.pumpAndSettle();

        expect(list(), findsNothing);
      },
    );

    testWidgets('→ at the end of the field opens it, and the footer says so', (
      tester,
    ) async {
      await pumpBar(tester, files: files);
      await tester.enterText(field(), 'report pdf');
      await tester.pump();

      expect(find.text('$mainKey+K'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();

      expect(list(), findsOneWidget);
    });

    testWidgets('→ inside what is typed moves the cursor instead', (
      tester,
    ) async {
      await pumpBar(tester, files: files);
      await tester.enterText(field(), 'report pdf');
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();

      expect(list(), findsNothing);
      expect(search(tester).controller!.selection.baseOffset, 9);
    });

    testWidgets('Ctrl+Enter runs the first of the others', (tester) async {
      final fakes = await pumpBar(tester, files: files);
      await tester.enterText(field(), 'report pdf');
      await tester.pump();

      await withCommand(tester, LogicalKeyboardKey.enter);

      expect(fakes.opener.revealed, [reportPdf]);
      expect(fakes.opener.opened, isEmpty);
    });

    testWidgets(
      'Ctrl+Enter on an app shows its install folder',
      skip: !Platform.isWindows,
      (tester) async {
        final fakes = await pumpBar(tester);
        await tester.enterText(field(), 'notep');
        await tester.pump();

        await withCommand(tester, LogicalKeyboardKey.enter);

        expect(fakes.opener.installShown, [endsWith('Notepad.lnk')]);
        expect(fakes.opener.opened, isEmpty);
      },
    );

    testWidgets('deleting a clipboard entry says so, not its name', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final fakes = await pumpBar(tester);
      fakes.history
        ..addText('keep me')
        ..addText('secret');
      await tester.enterText(field(), 'cb');
      await tester.pump();
      await withCommand(tester, LogicalKeyboardKey.keyK);
      await tester.pumpAndSettle();
      // Delete is last; ↑ comes round to it.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      tester.takeAnnouncements();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      final said = [for (final a in tester.takeAnnouncements()) a.message];
      expect(said.first, 'Deleted');
      expect(said.where((words) => words.startsWith('secret')), isEmpty);
      expect(said.last, startsWith('keep me'));
      expect(fakes.history.entries.single.text, 'keep me');
      semantics.dispose();
    });

    testWidgets('Tab fills in a keyword and stays in the field', (
      tester,
    ) async {
      await pumpBar(tester);
      await tester.enterText(field(), 'new no');
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();

      final text = search(tester).controller!.value;
      expect(text.text, 'n ');
      expect(text.selection.baseOffset, 2);
      expect(search(tester).focusNode!.hasFocus, isTrue);

      // Only a path is gone up from.
      await tester.enterText(field(), 'g 1${Platform.pathSeparator}2');
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(search(tester).controller!.text, 'g 1${Platform.pathSeparator}2');
      expect(search(tester).focusNode!.hasFocus, isTrue);

      // A path of files goes up a folder.
      final s = Platform.pathSeparator;
      await tester.enterText(field(), 'f ${s}a$s');
      await tester.pump();
      await tester.enterText(field(), 'f ${s}a${s}b$s');
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(search(tester).controller!.text, 'f ${s}a$s');
    });

    testWidgets('Tab in the action list keeps it there', (tester) async {
      await openOn(tester, 'report');
      final filter = find.descendant(
        of: list(),
        matching: find.byType(TextField),
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();

      expect(list(), findsOneWidget);
      expect(tester.widget<TextField>(filter).focusNode!.hasFocus, isTrue);
    });

    testWidgets('a note is deleted only on a second Enter, and said so', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final fakes = await pumpBar(tester);
      fakes.notes.save(null, 'Secret plan');
      await tester.enterText(field(), 'n ');
      await tester.pump();
      // Below "New note".
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await withCommand(tester, LogicalKeyboardKey.keyK);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(fakes.notes.notes, hasLength(1));
      tester.takeAnnouncements();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(fakes.notes.notes, isEmpty);
      final said = [for (final a in tester.takeAnnouncements()) a.message];
      expect(said.first, 'Deleted');
      expect(said.where((words) => words.startsWith('Secret')), isEmpty);
      semantics.dispose();
    });

    testWidgets('a result with nothing more has no list', (tester) async {
      final fakes = await pumpBar(tester);
      await tester.enterText(field(), '2+3');
      await tester.pump();

      await withCommand(tester, LogicalKeyboardKey.keyK);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();

      expect(list(), findsNothing);
      expect(find.text('$mainKey+K'), findsNothing);
      // Ctrl+Enter on such a row is Enter.
      await withCommand(tester, LogicalKeyboardKey.enter);
      expect(fakes.clipboard.copied, ['5']);
    });
  });
}
