import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/ui/action_list.dart';
import 'package:watson/ui/app.dart';
import 'package:watson/ui/words.dart';

import '../support/fakes.dart';

void main() {
  Future<Fakes> pumpBar(
    WidgetTester tester, {
    List<String> apps = const ['Calc', 'Notepad', 'Paint'],
    bool hotkeyFree = true,
    List<String> files = const [],
  }) async {
    // The real window is 720 x 468 logical pixels and never resizes.
    tester.view.physicalSize = const Size(720, 468);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final fakes = Fakes(apps: apps)..window.hotkeyFree = hotkeyFree;
    fakes.files.files = files;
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
      find.ancestor(of: title(text), matching: find.byType(Row)).first;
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

  group('the action list', () {
    const report = r'C:\Users\sam\Documents\report.pdf';
    Finder list() => find.byType(ActionList);

    Future<void> commandK(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    testWidgets(
      'Ctrl+K lists what a file can do, and runs the one chosen',
      skip: !Platform.isWindows,
      (tester) async {
        final fakes = await pumpBar(tester, files: [report]);
        await tester.enterText(find.byType(TextField).first, 'report');
        await tester.pump();

        await commandK(tester);
        expect(list(), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        expect(fakes.opener.revealed, [report]);
        expect(fakes.opener.opened, isEmpty);
        expect(fakes.window.hides, 1);
        expect(list(), findsNothing);
      },
    );

    testWidgets(
      'Esc goes back to the search field, which keeps what was typed',
      skip: !Platform.isWindows,
      (tester) async {
        final fakes = await pumpBar(tester, files: [report]);
        await tester.enterText(find.byType(TextField).first, 'report');
        await tester.pump();
        await commandK(tester);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        expect(list(), findsNothing);
        expect(fakes.window.hides, 0);
        final search = tester.widget<TextField>(find.byType(TextField));
        expect(search.controller!.text, 'report');
        expect(search.focusNode!.hasFocus, isTrue);
      },
    );

    testWidgets(
      '→ at the end of the field opens it, and the footer says so',
      skip: !Platform.isWindows,
      (tester) async {
        await pumpBar(tester, files: [report]);
        await tester.enterText(find.byType(TextField).first, 'report');
        await tester.pump();

        expect(find.text('$mainKey+K'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();

        expect(list(), findsOneWidget);
      },
    );

    testWidgets(
      'Ctrl+Enter runs the first of the others',
      skip: !Platform.isWindows,
      (tester) async {
        final fakes = await pumpBar(tester, files: [report]);
        await tester.enterText(find.byType(TextField).first, 'report');
        await tester.pump();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();

        expect(fakes.opener.revealed, [report]);
      },
    );

    testWidgets('a result with nothing more has no list', (tester) async {
      final fakes = await pumpBar(tester);
      await tester.enterText(find.byType(TextField), 'calc');
      await tester.pump();

      await commandK(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();

      expect(list(), findsNothing);
      expect(find.text('$mainKey+K'), findsNothing);
      // Ctrl+Enter on such a row is Enter.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(fakes.opener.opened, hasLength(1));
    });
  });
}
