import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/files/file_catalog.dart';
import 'package:watson/files/files_source.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/platform/windows/everything.dart';
import 'package:watson/search/result.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/icons.dart';
import 'package:watson/state/providers.dart';

import '../support/fakes.dart';

/// A reply as Everything sends one: name, folder and attributes each.
Uint8List reply(List<(String, String, int, int)> items, {int asked = 0x103}) {
  final head = BytesBuilder();
  final body = BytesBuilder();
  void u32(BytesBuilder to, int value) => to.add(
    (ByteData(4)..setUint32(0, value, Endian.little)).buffer.asUint8List(),
  );
  void text(String value) {
    u32(body, value.length);
    for (final unit in [...value.codeUnits, 0]) {
      body.add([unit & 0xFF, unit >> 8]);
    }
  }

  final start = 20 + items.length * 8;
  for (final value in [items.length, items.length, 0, asked, 14]) {
    u32(head, value);
  }
  for (final (name, folder, flags, attributes) in items) {
    u32(head, flags);
    u32(head, start + body.length);
    text(name);
    text(folder);
    u32(body, attributes);
  }
  return (head..add(body.toBytes())).toBytes();
}

void main() {
  group('a query for Everything', () {
    test('quotes each word, so none is an operator', () {
      expect(everythingQuery(['annual', 'report']), '"annual" "report"');
      expect(everythingQuery(['!x|y', 'a*b?']), '"!x|y" "ab"');
      expect(everythingQuery(['"', 'pdf']), '"pdf"');
    });
  });

  test('in the bar, what it finds is listed', () async {
    final fakes = Fakes()
      ..finder = (FakeFileFinder()
        ..files = [FileEntry(name: 'report.pdf', folder: r'D:')]);
    final container = ProviderContainer(overrides: fakes.overrides);
    addTearDown(container.dispose);
    final controller = container.read(barControllerProvider.notifier);
    await controller.start();

    controller.setQuery('f report');
    await pumpEventQueue();

    expect(
      [
        for (final row in container.read(barControllerProvider).results)
          row.title,
      ],
      ['report.pdf'],
    );
  });

  test('in the bar, a kind only it finds has its icon read', () async {
    final found = FileEntry(name: 'drawing.xcf', folder: r'D:');
    final fakes = Fakes()..finder = (FakeFileFinder()..files = [found]);
    fakes.icons.icons[found.path] = IconPixels(
      Uint8List.fromList([9, 9, 9, 255]),
      1,
      1,
    );
    final container = ProviderContainer(overrides: fakes.overrides);
    addTearDown(container.dispose);
    final controller = container.read(barControllerProvider.notifier);
    await controller.start();
    await pumpEventQueue();

    controller.setQuery('f drawing');
    await pumpEventQueue();

    expect(fakes.icons.asked.last, [found.path]);
    await untilIcon(container, found.path);
    expect(container.read(iconsProvider).keys, contains(found.path));
  });

  test('in the bar, a rescan that ends during a long look still lists '
      'what it finds', () async {
    final finder = FakeFileFinder()
      ..files = [FileEntry(name: 'report.pdf', folder: r'D:')];
    final fakes = Fakes()
      ..finder = finder
      ..files.files = [r'C:\Users\sam\Documents\notes.txt'];
    final container = ProviderContainer(
      overrides: [
        ...fakes.overrides,
        filesSourceProvider.overrideWith(
          (ref) => FilesSource(fakes.files, inOneGo: 0, finder: finder),
        ),
      ],
    );
    addTearDown(container.dispose);
    final controller = container.read(barControllerProvider.notifier);
    await controller.start();
    fakes.window.emit(const BarShown(nativeMs: 3, tookFocus: true));
    List<String> shown() => [
      for (final row in container.read(barControllerProvider).results)
        row.title,
    ];

    final asking = finder.hold = Completer<void>();
    final scanning = fakes.files.hold = Completer<void>();
    controller.setQuery('f report');
    await pumpEventQueue();
    expect(shown(), ['Asking Everything…']);
    final rescan = controller.scanFiles();
    await pumpEventQueue();

    // The list is replaced after the finder answers, before the walk
    // has been looked through.
    finder.hold = fakes.files.hold = null;
    asking.complete();
    scanning.complete();
    await rescan;
    await pumpEventQueue();

    expect(shown(), ['report.pdf']);
  });

  test('a kind of file, or folders alone, is asked for too', () {
    expect(everythingAsks(['report'], 300, kinds: {'pdf', 'docx'}), [
      ('"report" ext:pdf;docx', 14, 300),
      ('startwith:"report" ext:pdf;docx', 1, 100),
    ]);
    expect(
      everythingAsks(['report'], 300, folders: true).first.$1,
      '"report" folder:',
    );
    // A kind alone has no first word to start with.
    expect(everythingAsks([], 300, kinds: {'pdf'}), [('ext:pdf', 14, 300)]);
    expect(everythingAsks(['"'], 300), isEmpty);
  });

  group("Everything's reply", () {
    test('is files and folders, as the walk would find them', () {
      final found = readEverythingReply(
        reply([
          ('report.pdf', r'C:\Users\sam\Documents', 0, 0x20),
          ('Projects', r'D:\work', 0x1, 0x10),
          ('boot.ini', 'C:', 0, 0),
        ]),
      );
      expect(
        [for (final f in found) (f.path, f.isFolder)],
        [
          (r'C:\Users\sam\Documents\report.pdf', false),
          (r'D:\work\Projects', true),
          (r'C:\boot.ini', false),
        ],
      );
    }, testOn: 'windows');

    test('leaves out drives and hidden and system files', () {
      final found = readEverythingReply(
        reply([
          ('C:', '', 0x2, 0),
          ('hidden.txt', r'C:\a', 0, 0x2),
          ('pagefile.sys', 'C:', 0, 0x4),
          ('kept.txt', r'C:\a', 0, 0x20),
        ]),
      );
      expect([for (final f in found) f.name], ['kept.txt']);
    });

    test('leaves out the names and folders the walk leaves out', () {
      const names = [
        'report.pdf',
        'Word.lnk',
        'old.TMP',
        'Thumbs.db',
        'desktop.ini',
        r'~$report.docx',
        '.git',
        r'$Recycle.Bin',
        'node_modules',
        '__pycache__',
        'node_modules_old',
        'Projects',
      ];
      final items = [
        for (final name in names) ...[
          (name, r'C:\a', 0, 0),
          (name, r'C:\a', 0x1, 0),
          ('inside.txt', 'C:\\a\\$name\\b', 0, 0),
        ],
      ];
      final found = readEverythingReply(reply(items));
      expect(
        [for (final f in found) (f.name, f.folder, f.isFolder)],
        [
          for (final (name, folder, flags, _) in items)
            if (!skippedName(name, isFolder: flags & 0x1 != 0) &&
                !folder.split('\\').any((f) => skippedName(f, isFolder: true)))
              (name, folder, flags & 0x1 != 0),
        ],
      );
      // Those Everything kept before and the walk does not are gone.
      final files = [
        for (final f in found)
          if (!f.isFolder) (f.folder, f.name),
      ];
      expect(files, isNot(contains((r'C:\a', 'Thumbs.db'))));
      expect(files, isNot(contains((r'C:\a', 'old.TMP'))));
      expect(files, isNot(contains((r'C:\a\.git\b', 'inside.txt'))));
      expect(files, contains((r'C:\a\node_modules_old\b', 'inside.txt')));
    });

    test('folders beside each other share one string', () {
      final found = readEverythingReply(
        reply([('a', r'C:\x', 0, 0), ('b', r'C:\x', 0, 0)]),
      );
      expect(identical(found[0].folder, found[1].folder), isTrue);
    });

    test('a reply cut short or garbled is nothing, not an error', () {
      Uint8List changed(int at, int value) {
        final bytes = reply([('a', 'C:', 0, 0)]);
        ByteData.sublistView(bytes).setUint32(at, value, Endian.little);
        return bytes;
      }

      // More items than it holds; an item past its end; a name longer.
      expect(readEverythingReply(changed(4, 5)), isEmpty);
      expect(readEverythingReply(changed(24, 4000)), isEmpty);
      expect(readEverythingReply(changed(28, 4000)), isEmpty);
    });

    test('anything else is nothing', () {
      expect(readEverythingReply(Uint8List(4)), isEmpty);
      expect(
        readEverythingReply(reply([('a', 'C:', 0, 0)], asked: 0x3)),
        isEmpty,
      );
      final cut = reply([('a', 'C:', 0, 0), ('b', 'C:', 0, 0)]);
      expect(
        [
          for (final f in readEverythingReply(cut.sublist(0, cut.length - 6)))
            f.name,
        ],
        ['a'],
      );
    });
  });

  group('FilesSource with a finder', () {
    late FakeFileFinder finder;
    late FilesSource source;

    setUp(() async {
      finder = FakeFileFinder();
      source = FilesSource(
        FakeFileCatalog()..files = [r'C:\walked\report walked.txt'],
        finder: finder,
      );
      await source.scan(const [r'C:\walked']);
    });

    List<String> titles(String query) => [
      for (final result in source.search(query)) result.title,
    ];

    test('asks it, and ranks what it found', () async {
      finder.files = [
        FileEntry(name: 'old report.txt', folder: r'D:\a'),
        FileEntry(name: 'Report.pdf', folder: r'D:\b'),
        FileEntry(name: 'unrelated.txt', folder: r'D:\c'),
      ];
      // The walk's at once, while it is asked.
      expect(titles('f report'), ['report walked.txt']);
      expect(source.waiting, isTrue);
      expect(await source.answer(), isTrue);
      expect(finder.asked, [
        ['report'],
      ]);
      expect(titles('f report'), [
        'Report.pdf',
        'report walked.txt',
        'old report.txt',
      ]);

      // A letter more narrows what was found, until it is asked again.
      expect(titles('f reports'), ['Asking Everything…']);
      expect(titles('f report.p'), ['Report.pdf']);
    });

    test('the same words asked again a moment later are not asked of it '
        'again', () async {
      finder.files = [FileEntry(name: 'report.pdf', folder: r'D:\b')];
      titles('f report');
      await source.answer();
      expect(titles('f report'), ['report.pdf', 'report walked.txt']);
      expect(source.waiting, isFalse);
      expect(finder.asked, hasLength(1));
    });

    test('the same words asked again later show what it found, then what '
        'it finds now', () async {
      source = FilesSource(
        FakeFileCatalog()..files = [r'C:\walked\report walked.txt'],
        finder: finder,
        freshFor: Duration.zero,
      );
      await source.scan(const [r'C:\walked']);
      finder.files = [FileEntry(name: 'report.pdf', folder: r'D:\b')];
      titles('f report');
      await source.answer();

      // One binned, one new, and the walk's list as it was.
      finder.files = [FileEntry(name: 'report new.pdf', folder: r'D:\b')];
      expect(titles('f report'), ['report.pdf', 'report walked.txt']);
      expect(source.waiting, isTrue);
      expect(await source.answer(), isTrue);
      expect(finder.asked, hasLength(2));
      expect(titles('f report'), ['report new.pdf', 'report walked.txt']);
    });

    test('under apps too, beside the walk', () async {
      finder.files = [
        FileEntry(name: 'report.pdf', folder: r'D:\b'),
        // Found both ways, shown once.
        FileEntry(name: 'report walked.txt', folder: r'C:\WALKED'),
      ];
      expect(titles('report'), ['report walked.txt']);
      await source.answer();
      expect(titles('report'), [
        'report.pdf',
        'report walked.txt',
        // Linux keeps names that differ only in case apart.
        if (Platform.isLinux) 'report walked.txt',
      ]);
    });

    test('the walk, while it is not running', () async {
      finder.running = false;
      expect(titles('f report'), ['report walked.txt']);
      expect(finder.asked, isEmpty);
    });

    test('the walk for a while, when it does not answer', () async {
      finder.files = null;
      titles('f report');
      expect(await source.answer(), isTrue);
      expect(titles('f report'), ['report walked.txt']);
      expect(titles('f walked'), ['report walked.txt']);
      expect(finder.asked, hasLength(1));
    });

    test('what one way found is not taken for the other', () async {
      finder.files = [FileEntry(name: 'report.pdf', folder: r'D:\b')];
      titles('f report');
      await source.answer();
      finder.running = false;
      expect(titles('f report'), ['report walked.txt']);
      finder.running = true;
      expect(titles('f report'), ['report walked.txt']);
      expect(source.waiting, isTrue);
    });

    test('a long walk is left to it, not looked through at once', () async {
      source = FilesSource(
        FakeFileCatalog()..files = [r'C:\walked\report walked.txt'],
        finder: finder,
        inOneGo: 0,
      );
      await source.scan(const [r'C:\walked']);
      expect(titles('f report'), ['Asking Everything…']);
    });

    test('a long walk is looked through once it has answered', () async {
      source = FilesSource(
        FakeFileCatalog()..files = [r'C:\walked\report walked.txt'],
        finder: finder
          ..files = [FileEntry(name: 'report.pdf', folder: r'D:\b')],
        inOneGo: 0,
      );
      await source.scan(const [r'C:\walked']);
      titles('f report');
      expect(await source.answer(), isTrue);
      // On a share it does not index, say: the walk still knows it.
      expect(titles('f report'), ['report.pdf', 'report walked.txt']);
    });

    test('names that differ only in case are one file, but on Linux', () async {
      finder.files = [
        FileEntry(name: 'Report.txt', folder: '/d'),
        FileEntry(name: 'report.txt', folder: '/d'),
      ];
      titles('f report');
      await source.answer();
      final cased = titles('f report').where((t) => t.endsWith('rt.txt'));
      expect(cased, hasLength(Platform.isLinux ? 2 : 1));
    });

    test('a row from it opens the file', () async {
      finder.files = [FileEntry(name: 'report.pdf', folder: r'D:\b')];
      source.search('f report');
      await source.answer();
      final row = source.search('f report').first;
      expect(
        (row.action as OpenPath).path,
        FileEntry(name: 'report.pdf', folder: r'D:\b').path,
      );
    });
  });

  test('asks a window that answers as Everything does', () async {
    final name = standInName('StandIn');
    final served = Isolate.run(() => _standIn(name, 'answers'));
    final finder = EverythingFinder(windows: [name]);
    for (var i = 0; i < 200 && !finder.ready; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(finder.ready, isTrue);

    // Nothing left to ask for, so it is not asked.
    expect(await finder.find(['"*'], 300), isEmpty);

    final found = await finder.find(['annual', 'report'], 300);

    expect(
      [for (final f in found!) f.path],
      [r'C:\Users\sam\Annual report.pdf'],
    );
    expect(await served, [
      ('"annual" "report"', 300, 0x103, 14),
      ('startwith:"annual" "report"', 100, 0x103, 1),
    ]);
    expect(
      EverythingFinder(windows: const ['WatsonNoSuchWindow']).ready,
      isFalse,
    );
  }, skip: Platform.isWindows ? false : 'Everything is on Windows only');

  test('nothing from one still reading its index', () async {
    final name = standInName('Loading');
    final served = Isolate.run(() => _standIn(name, 'loading'));
    final finder = EverythingFinder(windows: [name]);
    for (var i = 0; i < 200 && !finder.ready; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(await finder.find(['report'], 300), isNull);
    expect(await served, isNull);
  }, skip: Platform.isWindows ? false : 'Everything is on Windows only');

  test('nothing from one that takes the query and never answers', () async {
    final name = standInName('Silent');
    final served = Isolate.run(() => _standIn(name, 'silent'));
    final finder = EverythingFinder(windows: [name]);
    for (var i = 0; i < 200 && !finder.ready; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    final asked = Stopwatch()..start();
    expect(await finder.find(['report'], 300), isNull);
    expect(asked.elapsed, lessThan(const Duration(seconds: 3)));
    // Given up on after the first, so the second is not sent.
    expect(await served, hasLength(1));
  }, skip: Platform.isWindows ? false : 'Everything is on Windows only');
}

/// A stand-in's window class, of this test run alone: a window is found
/// by its class from any program, so another test run going on at the
/// same time would otherwise be asked, or ask this run's stand-in.
String standInName(String kind) => 'WatsonEverything$kind$pid';

final _user32 = DynamicLibrary.open('user32.dll');
final _register = _user32
    .lookupFunction<
      Uint16 Function(Pointer<Uint8>),
      int Function(Pointer<Uint8>)
    >('RegisterClassExW');
final _create = _user32
    .lookupFunction<
      IntPtr Function(
        Uint32,
        Pointer<Utf16>,
        Pointer<Utf16>,
        Uint32,
        Int32,
        Int32,
        Int32,
        Int32,
        IntPtr,
        IntPtr,
        IntPtr,
        Pointer<Void>,
      ),
      int Function(
        int,
        Pointer<Utf16>,
        Pointer<Utf16>,
        int,
        int,
        int,
        int,
        int,
        int,
        int,
        int,
        Pointer<Void>,
      )
    >('CreateWindowExW');
final _destroy = _user32
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('DestroyWindow');
final _default = _user32
    .lookupFunction<
      IntPtr Function(IntPtr, Uint32, IntPtr, IntPtr),
      int Function(int, int, int, int)
    >('DefWindowProcW');
final _send = _user32
    .lookupFunction<
      IntPtr Function(
        IntPtr,
        Uint32,
        IntPtr,
        IntPtr,
        Uint32,
        Uint32,
        Pointer<IntPtr>,
      ),
      int Function(int, int, int, int, int, int, Pointer<IntPtr>)
    >('SendMessageTimeoutW');
final _peek = _user32
    .lookupFunction<
      Int32 Function(Pointer<Uint8>, IntPtr, Uint32, Uint32, Uint32),
      int Function(Pointer<Uint8>, int, int, int, int)
    >('PeekMessageW');
final _dispatch = _user32
    .lookupFunction<
      IntPtr Function(Pointer<Uint8>),
      int Function(Pointer<Uint8>)
    >('DispatchMessageW');

/// What the stand-in was asked: words, limit, fields and order.
final _asked = <(String, int, int, int)>[];
int _firstId = 0;
int _standInWindow = 0;
String _mode = 'answers';

int _serve(int window, int message, int wParam, int lParam) {
  if (message == 0x400 && wParam == 401) return _mode == 'loading' ? 0 : 1;
  if (message != 0x4A) return _default(window, message, wParam, lParam);
  final copy = Pointer<Uint8>.fromAddress(lParam);
  if (copy.cast<IntPtr>().value != 18) return 0;
  final query = Pointer<Uint32>.fromAddress((copy + 16).cast<IntPtr>().value);
  _asked.add((
    (query + 7).cast<Utf16>().toDartString(),
    query[4],
    query[5],
    query[6],
  ));
  if (_mode == 'silent') return 1;
  final answer = reply([('Annual report.pdf', r'C:\Users\sam', 0, 0x20)]);
  // A late answer to the ask before this one, which is not this one's.
  if (_asked.length == 1) _firstId = query[1];
  if (_asked.length == 2) {
    _reply(query[0], _firstId, reply([('stale.txt', r'C:\old', 0, 0)]));
  }
  _reply(query[0], query[1], answer);
  return 1;
}

void _reply(int to, int id, Uint8List answer) {
  final bytes = calloc<Uint8>(answer.length)
    ..asTypedList(answer.length).setAll(0, answer);
  final back = calloc<Uint8>(24);
  back.cast<IntPtr>().value = id;
  (back + 8).cast<Uint32>().value = answer.length;
  (back + 16).cast<IntPtr>().value = bytes.address;
  final result = calloc<IntPtr>();
  _send(to, 0x4A, _standInWindow, back.address, 2, 1000, result);
  calloc
    ..free(result)
    ..free(back)
    ..free(bytes);
}

/// A hidden window of class [name] that answers one query, as
/// Everything would, and says what it was asked.
List<(String, int, int, int)>? _standIn(String name, String mode) {
  _mode = mode;
  final proc =
      NativeCallable<
        IntPtr Function(IntPtr, Uint32, IntPtr, IntPtr)
      >.isolateLocal(_serve, exceptionalReturn: 0);
  final kind = name.toNativeUtf16();
  final type = calloc<Uint8>(80);
  type.cast<Uint32>().value = 80;
  (type + 8).cast<IntPtr>().value = proc.nativeFunction.address;
  (type + 64).cast<IntPtr>().value = kind.address;
  _register(type);
  _standInWindow = _create(0, kind, nullptr, 0, 0, 0, 0, 0, 0, 0, 0, nullptr);
  final message = calloc<Uint8>(64);
  final until = DateTime.now().add(
    Duration(
      seconds: switch (mode) {
        'answers' => 5,
        'silent' => 2,
        _ => 1,
      },
    ),
  );
  while (_asked.length < 2 && DateTime.now().isBefore(until)) {
    while (_peek(message, 0, 0, 0, 1) != 0) {
      _dispatch(message);
    }
  }
  _destroy(_standInWindow);
  proc.close();
  calloc
    ..free(message)
    ..free(type)
    ..free(kind);
  return _asked.isEmpty ? null : _asked;
}
