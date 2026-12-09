import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/files/files_source.dart';
import 'package:watson/files/recent_files.dart';
import 'package:watson/platform/macos/spotlight.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/providers.dart';

import '../support/fakes.dart';

class _Recents implements RecentFiles {
  List<FileEntry>? files = [];
  int asked = 0;

  @override
  Future<List<FileEntry>?> recent(int limit) async {
    asked++;
    return files?.take(limit).toList();
  }
}

/// A shortcut whose link info gives [path] and [suffix], as Windows
/// writes one: with an item list before it, and in UTF-16 too if [wide].
Uint8List shortcut(String path, {String suffix = '', bool wide = false}) {
  final bytes = BytesBuilder();
  void u32(int value) => bytes.add(
    (ByteData(4)..setUint32(0, value, Endian.little)).buffer.asUint8List(),
  );
  final header = ByteData(0x4C)
    ..setUint32(0, 0x4C, Endian.little)
    ..setUint32(0x14, 1 | 2, Endian.little);
  bytes
    ..add(header.buffer.asUint8List())
    ..add([3, 0, 9, 9, 9]); // An item list of three bytes.
  List<int> ansi(String text) => [for (final u in text.codeUnits) u & 0xFF, 0];
  List<int> utf16(String text) => [
    for (final unit in [...text.codeUnits, 0]) ...[unit & 0xFF, unit >> 8],
  ];
  final parts = [
    ansi(path),
    ansi(suffix),
    if (wide) ...[utf16(path), utf16(suffix)],
  ];
  final head = wide ? 0x24 : 0x1C;
  final at = [head];
  for (final part in parts) {
    at.add(at.last + part.length);
  }
  u32(at.last);
  u32(head);
  u32(1); // A volume and a local path.
  u32(0);
  u32(at[0]); // Where the local path is.
  u32(0);
  u32(at[1]);
  if (wide) {
    u32(at[2]);
    u32(at[3]);
  }
  for (final part in parts) {
    bytes.add(part);
  }
  return bytes.toBytes();
}

void main() {
  group('a shortcut', () {
    test('leads to the path its link info gives', () {
      expect(
        readShortcut(shortcut(r'C:\docs\report.pdf')),
        r'C:\docs\report.pdf',
      );
    });

    test('with the path split between base and suffix', () {
      expect(
        readShortcut(shortcut(r'C:\docs\', suffix: 'report.pdf')),
        r'C:\docs\report.pdf',
      );
      expect(
        readShortcut(shortcut(r'C:\docs\', suffix: 'Résumé.pdf', wide: true)),
        r'C:\docs\Résumé.pdf',
      );
    });

    test('in the code page where UTF-16 offsets are none', () {
      final bytes = shortcut(r'C:\docs\report.pdf', wide: true);
      ByteData.sublistView(bytes)
        ..setUint32(0x4C + 5 + 28, 0, Endian.little)
        ..setUint32(0x4C + 5 + 32, 0, Endian.little);
      expect(readShortcut(bytes), r'C:\docs\report.pdf');
    });

    test('in UTF-16 where it gives it so', () {
      expect(
        readShortcut(shortcut(r'C:\docs\Résumé ☂.pdf', wide: true)),
        r'C:\docs\Résumé ☂.pdf',
      );
    });

    test('nowhere when it is not one, is cut short, or is to a share', () {
      expect(readShortcut(Uint8List(10)), isNull);
      final whole = shortcut(r'C:\docs\report.pdf');
      expect(readShortcut(whole.sublist(0, whole.length - 3)), isNull);
      final shared = Uint8List.fromList(whole);
      shared[0x4C + 5 + 8] = 2; // A network path, not a local one.
      expect(readShortcut(shared), isNull);
    });

    test('made by Windows, leads where it was made to', () async {
      final folder = Directory.systemTemp.createTempSync('watson');
      addTearDown(() => folder.deleteSync(recursive: true));
      final target = File('${folder.path}\\report é.txt')
        ..writeAsStringSync('x');
      final link = '${folder.path}\\report.lnk';
      final made = await Process.run('powershell', [
        '-NoProfile',
        '-Command',
        '\$s = (New-Object -ComObject WScript.Shell).CreateShortcut("$link"); '
            '\$s.TargetPath = "${target.path}"; \$s.Save()',
      ]);
      expect(made.exitCode, 0, reason: '${made.stderr}');
      expect(
        readShortcut(File(link).readAsBytesSync())?.toLowerCase(),
        target.resolveSymbolicLinksSync().toLowerCase(),
      );
    }, skip: Platform.isWindows ? null : 'shortcuts are made on Windows');
  });

  test('recently-used.xbel, latest used or changed first', () {
    const xbel = '''
<?xml version="1.0" encoding="UTF-8"?>
<xbel version="1.0">
  <bookmark href="file:///home/sam/old.txt" added="2026-01-01T10:00:00Z" modified="2026-01-02T10:00:00Z" visited="2026-01-02T10:00:00Z">
  </bookmark>
  <bookmark href="file:///home/sam/a%20b&amp;c.pdf" added="2026-01-01T10:00:00Z" modified="2026-01-01T10:00:00Z" visited="2026-03-01T10:00:00.123456Z"/>
  <bookmark href="https://example.com/x" added="2026-05-01T10:00:00Z"/>
  <bookmark href="file:///home/sam/undated.txt"/>
</xbel>''';
    expect(readXbel(xbel), ['/home/sam/a b&c.pdf', '/home/sam/old.txt']);
  });

  test("recently-used.xbel, as GLib escapes it, and others' paths", () {
    const xbel = '''
<bookmark href="file:///home/sam/Sam&#39;s%20CV.pdf" added="2026-01-03T10:00:00Z"/>
<bookmark href="file:///home/sam/&lt;x&gt;&apos;&#x41;.txt" added="2026-01-02T10:00:00Z"/>
<bookmark href="file://server/share/x.txt" added="2026-01-04T10:00:00Z"/>
<bookmark href="file:///home/sam/a.txt#part" added="2026-01-05T10:00:00Z"/>''';
    expect(readXbel(xbel), ["/home/sam/Sam's CV.pdf", "/home/sam/<x>'A.txt"]);
  });

  group("the Mac's last used", () {
    test('is read from what mdfind gives', () {
      expect(
        lastUsed(
          '/a/b c.txt   kMDItemLastUsedDate = 2026-01-02 03:04:05 +0000',
        ),
        ('/a/b c.txt', DateTime.utc(2026, 1, 2, 3, 4, 5)),
      );
      expect(lastUsed('/a/b.txt   kMDItemLastUsedDate = (null)'), (
        '/a/b.txt',
        null,
      ));
      expect(lastUsed('/a/b.txt'), ('/a/b.txt', null));
    });

    test('orders the files newest first, less Library', () async {
      List<String>? asked;
      final paths = await macRecent(
        '/Users/sam',
        run: (arguments, limit, keep) async {
          asked = arguments;
          return [
            '/Users/sam/old.txt   kMDItemLastUsedDate = 2026-01-01 00:00:00 +0000',
            '/Users/sam/new.txt   kMDItemLastUsedDate = 2026-02-01 00:00:00 +0000',
            '/Users/sam/never.txt   kMDItemLastUsedDate = (null)',
          ].where(keep).toList()..add('/Users/sam/Library/x.txt');
        },
      );
      expect(paths.take(3), [
        '/Users/sam/new.txt',
        '/Users/sam/old.txt',
        '/Users/sam/never.txt',
      ]);
      expect(asked, contains(r'kMDItemLastUsedDate >= $time.today(-30)'));
      expect(asked!.first, '-0');
    });

    test('is not read when mdfind fails, or there is no home', () async {
      await expectLater(
        macRecent('/Users/sam', run: (_, _, _) async => null),
        throwsA(isA<FileSystemException>()),
      );
      await expectLater(
        macRecent('', run: (_, _, _) async => fail('not to be asked')),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('reads all of a month, to keep the newest', () async {
      int? most;
      await macRecent(
        '/Users/sam',
        run: (arguments, limit, keep) async {
          most = limit;
          return const [];
        },
      );
      expect(most, greaterThanOrEqualTo(5000));
    });
  });

  test('what is still there, once each, as files and folders', () {
    final folder = Directory.systemTemp.createTempSync('watson');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}${Platform.pathSeparator}a.txt')
      ..writeAsStringSync('x');
    final inner = Directory('${folder.path}${Platform.pathSeparator}inner')
      ..createSync();
    final gone = '${folder.path}${Platform.pathSeparator}gone.txt';
    final found = recentEntries([gone, file.path, inner.path, file.path], 9);
    expect(
      [for (final f in found) (f.path, f.isFolder)],
      [(file.path, false), (inner.path, true)],
    );
    expect(recentEntries([file.path, inner.path], 1), hasLength(1));
  });

  test('a record that cannot be read is no recent file', () async {
    final recents = OsRecentFiles(
      () async => throw const FileSystemException(),
    );
    expect(await recents.recent(9), isNull);
  });

  group('f with nothing after it', () {
    late FilesSource source;
    late _Recents recents;

    setUp(() async {
      recents = _Recents()
        ..files = [
          FileEntry(name: 'newest.txt', folder: r'C:\d'),
          FileEntry(name: 'older.pdf', folder: r'C:\e'),
        ];
      source = FilesSource(
        FakeFileCatalog()..files = [r'C:\d\report.pdf'],
        recents: recents,
      );
      await source.scan(const [r'C:\d']);
    });

    List<String> titles(String query) => [
      for (final result in source.search(query)) result.title,
    ];

    test('lists the files opened lately, newest first', () async {
      expect(titles('f '), ['Looking for files opened lately…']);
      expect(source.waiting, isTrue);
      expect(await source.answer(), isTrue);
      final rows = source.search('f ');
      expect([for (final r in rows) r.title], ['newest.txt', 'older.pdf']);
      expect(rows.first.score, greaterThan(rows.last.score));
      expect(source.waiting, isFalse);
    });

    test('shows them as they were while they are read again', () async {
      titles('f ');
      await source.answer();
      titles('f ');
      expect(recents.asked, 1);
    });

    test('what was read stands when they cannot be read again', () async {
      source = FilesSource(
        FakeFileCatalog(),
        recents: recents,
        recentFor: Duration.zero,
      );
      titles('f ');
      await source.answer();
      recents.files = null;
      source.search('f ');
      expect(await source.answer(), isTrue);
      expect(recents.asked, 2);
      expect(titles('f '), ['newest.txt', 'older.pdf']);

      final fresh = FilesSource(FakeFileCatalog(), recents: recents);
      fresh.search('f ');
      await fresh.answer();
      expect(
        [for (final r in fresh.search('f ')) r.title],
        ['No file opened lately'],
      );
    });

    test("a kind of file opened lately gives that kind's icon", () async {
      recents.files = [FileEntry(name: 'x.xlsx', folder: r'C:\e')];
      titles('f ');
      await source.answer();
      expect(source.iconPaths, contains(recents.files!.single.path));
    });

    test('says so when there are none', () async {
      recents.files = [];
      titles('f ');
      await source.answer();
      expect(titles('f '), ['No file opened lately']);
    });

    test('words, kinds and folders are looked for as before', () async {
      expect(titles('f report'), ['report.pdf']);
      expect(titles('f .pdf'), ['report.pdf']);
      expect(recents.asked, 0);
    });
  });

  test('the bar lists them when f is typed alone', () async {
    final fakes = Fakes();
    final recents = _Recents()
      ..files = [FileEntry(name: 'recent.txt', folder: r'C:\d')];
    final container = ProviderContainer(
      overrides: [
        ...fakes.overrides,
        recentFilesProvider.overrideWithValue(recents),
      ],
    );
    addTearDown(container.dispose);
    final bar = container.read(barControllerProvider.notifier);
    await bar.start();
    bar.setQuery('f ');
    await pumpEventQueue();
    expect(
      [for (final r in container.read(barControllerProvider).results) r.title],
      ['recent.txt'],
    );
  });
}
