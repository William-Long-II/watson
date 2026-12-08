import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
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
