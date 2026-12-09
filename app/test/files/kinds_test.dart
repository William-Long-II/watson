import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:watson/files/files_source.dart';

import '../support/fakes.dart';

void main() {
  final separator = Platform.pathSeparator;
  late FilesSource source;

  Future<void> fill({FileFinder? finder, int inOneGo = 20000}) async {
    source = FilesSource(
      FakeFileCatalog()
        ..files = [
          r'C:\d\report.pdf',
          r'C:\d\report.docx',
          r'C:\d\annual report.PDF',
          r'C:\d\reports\',
          r'C:\d\report.pdf.txt',
          r'C:\d\notes.pdf',
          r'C:\d\old.pdf\',
        ],
      finder: finder,
      inOneGo: inOneGo,
    );
    await source.scan(const [r'C:\d']);
  }

  List<String> titles(String query) => [
    for (final result in source.search(query)) result.title,
  ];

  group('a kind of file', () {
    test('after the words or before them', () async {
      await fill();
      expect(titles('f report .pdf'), ['report.pdf', 'annual report.PDF']);
      expect(titles('f .pdf report'), ['report.pdf', 'annual report.PDF']);
    });

    test('alone, every file of that kind, and no folder', () async {
      await fill();
      expect(titles('f .pdf').toSet(), {
        'report.pdf',
        'annual report.PDF',
        'notes.pdf',
      });
    });

    test('more than one kind', () async {
      await fill();
      expect(titles('f report .pdf .docx').toSet(), {
        'report.pdf',
        'report.docx',
        'annual report.PDF',
      });
    });

    test('a dot inside a word is part of the name', () async {
      await fill();
      expect(titles('f report.pdf'), contains('report.pdf.txt'));
      expect(titles('f report .txt'), ['report.pdf.txt']);
    });

    test('none of that kind', () async {
      await fill();
      expect(titles('f report .xlsx'), ['No file is called “report .xlsx”']);
    });
  });

  group('folders alone', () {
    test('with folder:', () async {
      await fill();
      expect(titles('f folder: report'), ['reports']);
      expect(titles('f report folder:'), ['reports']);
    });

    test('with a separator after a name', () async {
      await fill();
      expect(titles('f report$separator'), ['reports']);
    });

    test('a path is still walked', () async {
      await fill();
      final root = Platform.isWindows ? r'c:\d\' : '/d/';
      expect(titles('f $root'), isNot(['reports']));
      expect(titles('f ~$separator'), ['No file known in this folder']);
    });
  });

  test('a finder is told the kind and whether folders alone', () async {
    final finder = FakeFileFinder()
      ..files = [FileEntry(name: 'old report.pdf', folder: r'D:\x')];
    await fill(finder: finder);
    titles('f report .pdf');
    await source.answer();
    expect(finder.asked.last, ['report']);
    expect(finder.filters.last.$1, {'pdf'});
    expect(finder.filters.last.$2, isFalse);
    expect(titles('f report .pdf'), [
      'report.pdf',
      'old report.pdf',
      'annual report.PDF',
    ]);

    titles('f folder: report');
    await source.answer();
    expect(finder.filters.last.$1, isEmpty);
    expect(finder.filters.last.$2, isTrue);
  });

  test('a long list is looked through for the kind too', () async {
    await fill(inOneGo: 0);
    titles('f .pdf');
    await source.answer();
    expect(titles('f .pdf').toSet(), {
      'report.pdf',
      'annual report.PDF',
      'notes.pdf',
    });
  });
}
