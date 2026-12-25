import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watson/ui/hints.dart';

void main() {
  Future<void> pumpHints(
    WidgetTester tester,
    double width,
    List<Hint> hints,
  ) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            height: 30,
            child: Hints(hints: hints),
          ),
        ),
      ),
    );
  }

  Widget box(String name, double width) =>
      SizedBox(width: width, height: 10, child: Text(name));

  bool shown(String name) =>
      find.text(name).hitTestable().evaluate().isNotEmpty;

  testWidgets('all shown, left to right as given, when they fit', (
    tester,
  ) async {
    await pumpHints(tester, 300, [
      Hint(2, box('a', 100)),
      Hint(0, box('b', 100)),
      Hint(1, box('c', 100)),
    ]);

    expect([shown('a'), shown('b'), shown('c')], [true, true, true]);
    expect(tester.getTopLeft(find.text('a')).dx, 0);
    expect(tester.getTopLeft(find.text('b')).dx, 100);
    expect(tester.getTopLeft(find.text('c')).dx, 200);
    // Centred in the height.
    expect(tester.getTopLeft(find.text('a')).dy, 10);
  });

  testWidgets('those least needed are left out whole, and the rest close '
      'up in their order', (tester) async {
    await pumpHints(tester, 250, [
      Hint(2, box('a', 100)),
      Hint(0, box('b', 100)),
      Hint(1, box('c', 100)),
    ]);

    expect([shown('a'), shown('b'), shown('c')], [false, true, true]);
    expect(tester.getTopLeft(find.text('b')).dx, 0);
    expect(tester.getTopLeft(find.text('c')).dx, 100);
  });

  testWidgets('two long labels ahead of Esc no longer push it out', (
    tester,
  ) async {
    await pumpHints(tester, 260, [
      Hint(2, box('first long label', 160)),
      Hint(3, box('second long label', 160)),
      Hint(0, box('Esc Close', 70)),
    ]);

    expect(shown('Esc Close'), isTrue);
    expect(shown('first long label'), isTrue);
    expect(shown('second long label'), isFalse);
    expect(tester.getRect(find.text('Esc Close')).right, 230);
  });

  testWidgets('a narrower hint fills room a wider one left', (tester) async {
    await pumpHints(tester, 150, [
      Hint(0, box('a', 100)),
      Hint(1, box('b', 100)),
      Hint(2, box('c', 40)),
    ]);

    expect([shown('a'), shown('b'), shown('c')], [true, false, true]);
  });

  testWidgets('a hint left out is not read out', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpHints(tester, 100, [
      Hint(1, box('kept', 100)),
      Hint(2, box('dropped', 100)),
    ]);

    expect(find.bySemanticsLabel('kept'), findsOneWidget);
    expect(find.bySemanticsLabel('dropped'), findsNothing);
    semantics.dispose();
  });

  testWidgets('ranks given anew lay the hints out again', (tester) async {
    await pumpHints(tester, 100, [
      Hint(0, box('a', 100)),
      Hint(1, box('b', 100)),
    ]);
    expect(shown('a'), isTrue);

    await pumpHints(tester, 100, [
      Hint(1, box('a', 100)),
      Hint(0, box('b', 100)),
    ]);
    expect(shown('a'), isFalse);
    expect(shown('b'), isTrue);
  });
}
