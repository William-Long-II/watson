import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watson/clipboard/clipboard_history.dart';
import 'package:watson/search/result.dart';
import 'package:watson/ui/action_list.dart';
import 'package:watson/ui/theme.dart';
import 'package:watson/ui/words.dart';

void main() {
  const result = SearchResult(
    id: 'file:report.pdf',
    title: 'report.pdf',
    kind: ResultKind.file,
    action: OpenPath('/docs/report.pdf'),
    score: 0,
    more: [ShowInFolder('/docs/report.pdf'), CopyText('/docs/report.pdf')],
  );

  Future<({List<ResultAction> ran, List<bool> closed})> pumpList(
    WidgetTester tester, {
    SearchResult of = result,
  }) async {
    final ran = <ResultAction>[];
    final closed = <bool>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: watsonTheme(Palette.dark),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomRight,
            child: ActionList(
              result: of,
              onRun: ran.add,
              onClose: () => closed.add(true),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (ran: ran, closed: closed);
  }

  testWidgets('lists Enter first, then the others with their keys', (
    tester,
  ) async {
    await pumpList(tester);

    final labels = tester
        .widgetList<Text>(find.byType(Text))
        .map((text) => text.data)
        .toList();
    expect(
      labels,
      containsAllInOrder([
        'Open',
        'Enter',
        'Show in folder',
        '$mainKey+Enter',
        'Copy',
      ]),
    );
  });

  testWidgets('Enter runs the first, and ↓ moves to the next', (tester) async {
    final calls = await pumpList(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);

    expect(calls.ran, [isA<ShowInFolder>()]);
  });

  testWidgets('↑ from the first comes round to the last', (tester) async {
    final calls = await pumpList(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);

    expect(calls.ran, [isA<CopyText>()]);
  });

  testWidgets('typing narrows the list and Enter runs what is left', (
    tester,
  ) async {
    final calls = await pumpList(tester);

    await tester.enterText(find.byType(TextField), 'fold');
    await tester.pump();

    expect(find.text('Open'), findsNothing);
    expect(find.text('Show in folder'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(calls.ran, [isA<ShowInFolder>()]);
  });

  testWidgets('nothing matching says so, and Enter does nothing', (
    tester,
  ) async {
    final calls = await pumpList(tester);

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);

    expect(find.text('No actions match'), findsOneWidget);
    expect(calls.ran, isEmpty);
  });

  testWidgets('Esc, and ← with nothing typed, close it', (tester) async {
    final calls = await pumpList(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);

    expect(calls.closed, [true, true]);
    expect(calls.ran, isEmpty);
  });

  testWidgets('← inside what is typed moves the cursor instead', (
    tester,
  ) async {
    final calls = await pumpList(tester);

    await tester.enterText(find.byType(TextField), 'co');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);

    expect(calls.closed, isEmpty);
  });

  testWidgets('clicking an action runs it', (tester) async {
    final calls = await pumpList(tester);

    await tester.tap(find.text('Copy'));

    expect(calls.ran, [isA<CopyText>()]);
  });

  testWidgets('a result whose Enter does nothing lists only the others', (
    tester,
  ) async {
    await pumpList(
      tester,
      of: const SearchResult(
        id: 'x',
        title: 'x',
        kind: ResultKind.script,
        action: NoAction(),
        score: 0,
        more: [CopyText('x')],
      ),
    );

    expect(find.text('Enter'), findsNothing);
    expect(find.text('Copy'), findsOneWidget);
  });

  group('one that cannot be taken back', () {
    const trash = TrashPath('/docs/report.pdf');
    const risky = SearchResult(
      id: 'file:report.pdf',
      title: 'report.pdf',
      kind: ResultKind.file,
      action: OpenPath('/docs/report.pdf'),
      score: 0,
      more: [ShowInFolder('/docs/report.pdf'), trash],
    );

    Future<void> chooseTrash(WidgetTester tester) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
    }

    testWidgets('asks first, and runs on a second Enter', (tester) async {
      final semantics = tester.ensureSemantics();
      final calls = await pumpList(tester, of: risky);
      tester.takeAnnouncements();

      await chooseTrash(tester);
      expect(calls.ran, isEmpty);
      final question = tester.widget<Text>(find.text(trash.confirm));
      expect(question.style!.color, Palette.dark.warnText);
      expect(find.text(trash.label), findsNothing);
      expect(
        [for (final said in tester.takeAnnouncements()) said.message],
        ['${trash.label}, 3 of 3', trash.confirm],
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(calls.ran, [trash]);
      semantics.dispose();
    });

    testWidgets('choosing another row puts the question away', (tester) async {
      final calls = await pumpList(tester, of: risky);

      await chooseTrash(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      expect(calls.ran, isEmpty);
      expect(find.text(trash.confirm), findsOneWidget);
    });

    testWidgets('typing puts the question away', (tester) async {
      final calls = await pumpList(tester, of: risky);

      await chooseTrash(tester);
      await tester.enterText(find.byType(TextField), 'm');
      await tester.pump();
      expect(find.text(trash.label), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(calls.ran, isEmpty);
    });

    testWidgets('pointing at another row puts the question away', (
      tester,
    ) async {
      await pumpList(tester, of: risky);
      await chooseTrash(tester);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(find.text('Open')));
      await mouse.moveBy(const Offset(1, 0));
      await tester.pump();

      expect(find.text(trash.label), findsOneWidget);
    });

    testWidgets('a click asks too, and a second click runs it', (tester) async {
      final calls = await pumpList(tester, of: risky);

      await tester.tap(find.text(trash.label));
      await tester.pump();
      expect(calls.ran, isEmpty);

      await tester.tap(find.text(trash.confirm));
      expect(calls.ran, [trash]);
    });
  });

  testWidgets('Unpin that would delete asks, and one Enter leaves it pinned', (
    tester,
  ) async {
    final history = ClipboardHistory(now: () => DateTime(2026))..addText('old');
    final pinned = history.togglePin(history.entries.single)!;
    final unpin = PinCopy(pinned, drops: true);
    final calls = await pumpList(
      tester,
      of: SearchResult(
        id: 'clipboard:old',
        title: 'old',
        kind: ResultKind.clipboard,
        action: const PasteText('old'),
        score: 0,
        more: [unpin],
      ),
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(calls.ran, isEmpty);
    expect(find.text('Enter again to unpin and delete it'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(calls.ran, isEmpty);
    expect(pinned.pinned, isTrue);
  });

  testWidgets('tells a screen reader which action is chosen', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpList(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);

    expect(
      [for (final said in tester.takeAnnouncements()) said.message],
      ['Open, 1 of 3', 'Show in folder, 2 of 3'],
    );
    semantics.dispose();
  });

  testWidgets('one action used for Enter and Ctrl+Enter shows both keys', (
    tester,
  ) async {
    const copy = CopyText('x');
    await pumpList(
      tester,
      of: const SearchResult(
        id: 'x',
        title: 'x',
        kind: ResultKind.script,
        action: copy,
        score: 0,
        more: [copy],
      ),
    );

    expect(find.text('Enter'), findsOneWidget);
    expect(find.text('$mainKey+Enter'), findsOneWidget);
  });
}
