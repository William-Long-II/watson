import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watson/clipboard/clipboard_history.dart';
import 'package:watson/notes/note_store.dart';
import 'package:watson/search/result.dart';
import 'package:watson/ui/preview.dart';
import 'package:watson/ui/theme.dart';

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('watson_preview'));
  tearDown(() => folder.deleteSync(recursive: true));

  SearchResult row(
    ResultKind kind,
    ResultAction action, {
    List<ResultAction> more = const [],
    String? picturePath,
  }) => SearchResult(
    id: 'row',
    title: 'Row',
    kind: kind,
    action: action,
    score: 0,
    more: more,
    picturePath: picturePath,
  );

  SearchResult copied(ClipboardEntry entry, {String? picturePath}) => row(
    ResultKind.clipboard,
    const NoAction(),
    more: [ForgetCopy(entry)],
    picturePath: picturePath,
  );

  group('what a row previews', () {
    final now = DateTime(2026, 12, 25);

    test('a copied text in full, not the one line its row shows', () {
      final entry = ClipboardEntry.text('line one\nline two', now);
      final preview = previewOf(copied(entry));
      expect((preview! as TextPreview).text, 'line one\nline two');
    });

    test('copied files by their paths, and a copied picture by its '
        'file', () {
      final files = ClipboardEntry.files(const ['/a/b.txt', '/a/c.txt'], now);
      expect((previewOf(copied(files))! as PathsPreview).paths, [
        '/a/b.txt',
        '/a/c.txt',
      ]);
      final image = ClipboardEntry.image('x.png', 4, 4, now);
      expect(
        (previewOf(copied(image, picturePath: '/kept/x.png'))!
                as PicturePreview)
            .path,
        '/kept/x.png',
      );
    });

    test('a note by its whole text, but not the row that starts one', () {
      final note = Note(
        file: 'Plan.md',
        text: '# Plan\nStep one',
        modified: now,
      );
      final saved = row(ResultKind.note, EditNote(note: note));
      expect((previewOf(saved)! as TextPreview).text, '# Plan\nStep one');
      expect(previewOf(row(ResultKind.note, const EditNote())), isNull);
    });

    test('a file by its path; an app, a search and "nothing copied" '
        'have nothing', () {
      final file = row(ResultKind.file, const OpenPath('/docs/a.txt'));
      expect((previewOf(file)! as FilePreview).path, '/docs/a.txt');
      expect(previewOf(row(ResultKind.app, const OpenPath('/a.lnk'))), isNull);
      expect(
        previewOf(row(ResultKind.web, const OpenUrl('u', label: 'Search'))),
        isNull,
      );
      expect(previewOf(row(ResultKind.clipboard, const NoAction())), isNull);
    });
  });

  group('reading the start of a file', () {
    test('gives text, with Windows line ends made plain', () async {
      final file = File('${folder.path}/a.txt')..writeAsStringSync('a\r\nb');
      expect(await readTextStart(file.path), 'a\nb');
    });

    test('gives nothing for a file with a zero byte, or not UTF-8', () async {
      final binary = File('${folder.path}/a.bin')
        ..writeAsBytesSync([0x50, 0x4B, 0, 4]);
      final latin = File('${folder.path}/b.txt')
        ..writeAsBytesSync([0x63, 0x61, 0x66, 0xE9, 0x20, 0x61]);
      expect(await readTextStart(binary.path), isNull);
      expect(await readTextStart(latin.path), isNull);
    });

    test('reads no more than the start, even when that cuts a character '
        'in two', () async {
      // "é" is two bytes, so one falls at the very end of what is read.
      final text = '${'a' * (previewBytes - 1)}é and more';
      final file = File('${folder.path}/long.txt')..writeAsStringSync(text);
      expect(await readTextStart(file.path), 'a' * (previewBytes - 1));
    });
  });

  group('the pane', () {
    /// Shows [result] and waits, for real, until [shown] is there: the
    /// file is read off the test's fake clock, at the disk's pace.
    Future<void> pumpPane(
      WidgetTester tester,
      SearchResult? result,
      Finder shown,
    ) async {
      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            theme: watsonTheme(Palette.dark),
            home: Scaffold(body: PreviewPane(result: result)),
          ),
        );
        for (var i = 0; i < 250 && shown.evaluate().isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      });
      expect(shown, findsOneWidget);
    }

    testWidgets('shows the text in a file', (tester) async {
      final file = File('${folder.path}/todo.txt')
        ..writeAsStringSync('milk\neggs');
      await pumpPane(
        tester,
        row(ResultKind.file, OpenPath(file.path)),
        find.text('milk\neggs'),
      );
    });

    testWidgets('lists what a folder holds', (tester) async {
      File('${folder.path}/b.txt').writeAsStringSync('');
      Directory('${folder.path}/A').createSync();
      await pumpPane(
        tester,
        row(ResultKind.file, OpenPath(folder.path)),
        find.text('A\nb.txt'),
      );
    });

    testWidgets('draws a picture file as a picture', (tester) async {
      await pumpPane(
        tester,
        row(ResultKind.file, OpenPath('${folder.path}/shot.PNG')),
        find.byType(Image),
      );
      final image = tester.widget<Image>(find.byType(Image));
      expect((image.image as ResizeImage).imageProvider, isA<FileImage>());
    });

    testWidgets('says there is nothing to preview for a file it cannot '
        'show, one gone, or no row', (tester) async {
      final nothing = find.text('Nothing to preview');
      final binary = File('${folder.path}/a.bin')..writeAsBytesSync([1, 0, 2]);
      await pumpPane(
        tester,
        row(ResultKind.file, OpenPath(binary.path)),
        nothing,
      );
      await pumpPane(
        tester,
        row(ResultKind.file, OpenPath('${folder.path}/gone.txt')),
        nothing,
      );
      await pumpPane(tester, null, nothing);
    });
  });
}
