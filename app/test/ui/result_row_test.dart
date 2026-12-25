import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watson/search/result.dart';
import 'package:watson/ui/bar.dart';
import 'package:watson/ui/preview.dart';
import 'package:watson/ui/theme.dart';

void main() {
  final title = 'A title far too long for any row ' * 12;

  Future<void> pumpRow(
    WidgetTester tester, {
    required ResultKind kind,
    required double width,
    bool selected = false,
    int? number,
    String? asking,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: watsonTheme(Palette.dark),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: ResultRow(
                result: SearchResult(
                  id: 'long',
                  title: title,
                  subtitle: 'and a subtitle after it',
                  kind: kind,
                  // A script may name its action at length.
                  action: CopyText('x', label: 'Copy it ' * 10),
                  score: 0,
                ),
                icon: null,
                selected: selected,
                number: number,
                asking: asking,
                onHover: () {},
                onTap: () {},
              ),
            ),
          ),
        ),
      ),
    );
  }

  // The real window is 720 wide; beside the pane the list has less.
  const widths = {
    'full': 720.0,
    'beside the pane': 720 - PreviewPane.width - 1,
  };
  final states =
      <String, Future<void> Function(WidgetTester, ResultKind, double)>{
        'plain': (t, k, w) => pumpRow(t, kind: k, width: w),
        'chosen': (t, k, w) => pumpRow(t, kind: k, width: w, selected: true),
        'numbered': (t, k, w) => pumpRow(t, kind: k, width: w, number: 3),
        'asking': (t, k, w) => pumpRow(
          t,
          kind: k,
          width: w,
          selected: true,
          asking: 'Press Enter again',
        ),
      };

  for (final kind in ResultKind.values) {
    for (final MapEntry(key: where, value: width) in widths.entries) {
      for (final MapEntry(key: state, value: pump) in states.entries) {
        testWidgets('a very long title ends in "…" on one line: '
            '${kind.name}, $state, $where', (tester) async {
          await pump(tester, kind, width);

          expect(tester.takeException(), isNull);
          final text = find.byWidgetPredicate(
            (w) =>
                w is RichText &&
                w.text.toPlainText() == title &&
                w.maxLines == 1,
          );
          expect(text, findsOneWidget);
          final paragraph = tester.renderObject<RenderParagraph>(text);
          expect(paragraph.overflow, TextOverflow.ellipsis);
          expect(paragraph.didExceedMaxLines, isTrue);
          expect(
            tester.getRect(text).right,
            lessThanOrEqualTo(tester.getRect(find.byType(ResultRow)).right),
          );
        });
      }
    }
  }
}
