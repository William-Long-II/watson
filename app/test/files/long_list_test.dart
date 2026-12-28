import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/emoji/emoji_table.dart';
import 'package:watson/files/files_source.dart';
import 'package:watson/search/result.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/providers.dart';

import '../support/fakes.dart';

/// A list too long to look through in one go is looked through a part
/// at a time; these make any list count as long.
void main() {
  const docs = 'C:\\Users\\sam\\Documents';
  const files = [
    '$docs\\Annual report.pdf',
    '$docs\\report card.txt',
    '$docs\\Reports\\',
    '$docs\\repair bill.txt',
    '$docs\\notes.txt',
  ];

  late FakeFileCatalog catalog;
  late FilesSource source;

  Future<void> fill({int inOneGo = 0}) async {
    catalog = FakeFileCatalog()..files = files;
    source = FilesSource(catalog, inOneGo: inOneGo);
    await source.scan(const [docs]);
  }

  List<String> titles(String query) => [
    for (final result in source.search(query)) result.title,
  ];

  test('answers in full only once the list has been looked through', () async {
    await fill();

    expect(titles('report'), isEmpty);
    expect(source.waiting, isTrue);

    expect(await source.answer(), isTrue);
    expect(source.waiting, isFalse);
    final found = source.search('report');

    // Just as a short list answers at once.
    await fill(inOneGo: 100);
    final atOnce = source.search('report');
    expect(source.waiting, isFalse);
    expect([for (final r in found) r.title], [for (final r in atOnce) r.title]);
    expect([for (final r in found) r.score], [for (final r in atOnce) r.score]);
    expect(
      [for (final r in found) r.highlights],
      [for (final r in atOnce) r.highlights],
    );
    expect(found, hasLength(3));
  });

  test('a letter added shows at once what still fits', () async {
    await fill();
    source.search('rep');
    await source.answer();
    expect(titles('rep'), hasLength(4));

    // Before any look: those of the four that fit, and no others.
    final fitting = titles('rep')..remove('repair bill.txt');
    expect(titles('repo'), unorderedEquals(fitting));
    expect(source.waiting, isTrue);
    expect(source.search('repo').first.highlights, isNotEmpty);

    await source.answer();
    expect(titles('repo'), hasLength(3));
    expect(source.waiting, isFalse);
  });

  test('other words show nothing of the last answer', () async {
    await fill();
    source.search('rep');
    await source.answer();

    expect(titles('notes'), isEmpty);
    // Nor do the same letters asked of files alone.
    expect(titles('f rep'), ['Looking through 5 files…']);
  });

  test('files alone: says it is looking, then what it found', () async {
    await fill();

    final waiting = source.search('f report').single;
    expect(waiting.title, 'Looking through 5 files…');
    expect(waiting.exclusive, isTrue);
    expect(waiting.action, isA<NoAction>());

    await source.answer();
    expect(titles('f report'), hasLength(3));
    expect(source.search('f report').every((r) => r.exclusive), isTrue);

    source.search('f zebra');
    await source.answer();
    expect(titles('f zebra'), ['No file is called “zebra”']);
  });

  test('words asked for meanwhile have the say', () async {
    await fill();
    source.search('report');
    final first = source.answer();
    source.search('notes');
    final second = source.answer();

    expect(await first, isFalse);
    expect(await second, isTrue);
    expect(titles('notes'), ['notes.txt']);
    expect(source.waiting, isFalse);
  });

  test('a list that changed is looked through afresh', () async {
    await fill();
    source.search('report');
    await source.answer();
    expect(titles('report'), hasLength(3));

    catalog.files = ['$docs\\report card.txt'];
    final looking = () {
      source.search('notes');
      return source.answer();
    }();
    await source.scan(const [docs]);
    expect(await looking, isFalse);

    // What was found before is no longer trusted.
    expect(titles('report'), isEmpty);
    expect(source.waiting, isTrue);
    await source.answer();
    expect(titles('report'), ['report card.txt']);
  });

  test('one letter is not looked for, and nothing waits', () async {
    await fill();
    source.search('report');

    expect(titles('r'), isEmpty);
    expect(source.waiting, isFalse);
    expect(await source.answer(), isFalse);
  });

  test('keeps the best few of many, as a sort of them all would', () async {
    catalog = FakeFileCatalog()
      ..files = [for (var i = 0; i < 300; i++) '$docs\\note ${i % 7} $i.txt'];
    source = FilesSource(catalog, inOneGo: 0);
    await source.scan(const [docs]);
    source.search('f note');
    await source.answer();
    final long = titles('f note');

    source = FilesSource(catalog, inOneGo: 1000);
    await source.scan(const [docs]);

    expect(long, titles('f note'));
    expect(long, hasLength(FilesSource.listed));
  });

  test('a long look notes the path only of files good enough to list, '
      'so it stays quick', () async {
    final entries = [
      for (var i = 0; i < 20000; i++)
        _CountedEntry(name: 'report ${i.toString().padLeft(5, '0')}.txt'),
    ];
    source = FilesSource(_Listed(entries), inOneGo: 0);
    await source.scan(const [docs]);
    _CountedEntry.paths = 0;

    source.search('f report');
    expect(await source.answer(), isTrue);

    expect(source.search('f report'), hasLength(FilesSource.listed));
    // Every name fits; reading each one's path made a long look ten
    // times slower.
    expect(_CountedEntry.paths, lessThan(1000));
  });

  group('in the bar', () {
    late Fakes fakes;
    late ProviderContainer container;

    BarState state() => container.read(barControllerProvider);
    BarController controller() =>
        container.read(barControllerProvider.notifier);
    List<String> shown() => [for (final r in state().results) r.title];

    setUp(() async {
      // No symbols, so the files found later come last.
      fakes = Fakes(apps: ['Notepad', 'Notes'])
        ..files.files = ['$docs\\notes.txt', '$docs\\Notebooks\\']
        ..emoji = EmojiTable.empty;
      container = ProviderContainer(
        overrides: [
          ...fakes.overrides,
          filesSourceProvider.overrideWith(
            (ref) => FilesSource(fakes.files, inOneGo: 0),
          ),
        ],
      );
      addTearDown(container.dispose);
      await controller().start();
    });

    test('apps are listed at once and files when they are found', () async {
      controller().setQuery('note');
      final atOnce = shown();
      expect(atOnce, containsAll(['Notepad', 'Notes']));
      expect(atOnce, isNot(contains('notes.txt')));

      await pumpEventQueue();
      expect(shown(), [...atOnce, 'Notebooks', 'notes.txt']);
    });

    test('the highlight stays where it was moved to', () async {
      controller().setQuery('note');
      controller().move(1);

      await pumpEventQueue();
      expect(shown(), contains('notes.txt'));
      expect(state().selected, 1);
    });

    test('files found for words no longer typed are not shown', () async {
      controller().setQuery('note');
      controller().setQuery('notep');
      await pumpEventQueue();

      expect(state().query, 'notep');
      expect(shown(), ['Notepad']);
      expect(container.read(filesSourceProvider).waiting, isFalse);
    });
  });
}

/// Counts how often a path is made, which is the cost of comparing one.
class _CountedEntry extends FileEntry {
  _CountedEntry({required super.name}) : super(folder: r'C:\docs');

  static var paths = 0;

  @override
  String get path {
    paths++;
    return super.path;
  }
}

/// Gives back the very entries it was made with.
class _Listed implements FileCatalog {
  _Listed(this.entries);

  final List<FileEntry> entries;

  @override
  Future<List<FileEntry>> scan(List<String> folders) async => entries;

  @override
  Future<List<FileEntry>> look(
    List<String> paths,
    List<String> folders,
  ) async => const [];

  @override
  Future<List<FileEntry>?> recall(List<String> folders) async => null;

  @override
  void forget() {}
}
