// Measures the file index on folders of your own: how long a walk
// takes, how much it finds, how much lies past its limits, and what
// keeping it costs. Prints numbers only, never a name.
//
//     dart run tool/measure_index.dart [folder ...]
//
// With no folders, the usual ones under your home folder are walked.
import 'dart:io';

import 'package:watson/files/file_catalog.dart';
import 'package:watson/files/files_source.dart';

void main(List<String> arguments) {
  final home =
      Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'] ?? '';
  final separator = Platform.pathSeparator;
  final roots = arguments.isNotEmpty
      ? arguments
      : [
          for (final name in ['Desktop', 'Documents', 'Downloads'])
            if (Directory('$home$separator$name').existsSync())
              '$home$separator$name',
        ];
  stdout.writeln('folders: ${roots.length}');

  List<FileEntry> timed(String what, List<FileEntry> Function() walk) {
    final clock = Stopwatch()..start();
    final found = walk();
    stdout.writeln(
      '$what: ${found.length} entries in ${clock.elapsedMilliseconds} ms',
    );
    return found;
  }

  // The first walk reads the disk; the second, what the OS remembers.
  timed('walk as shipped, cold', () => walkFolders(roots));
  final shipped = timed('walk as shipped, warm', () => walkFolders(roots));
  final deep = timed(
    'walk with no limits (40 deep)',
    () => walkFolders(roots, maxDepth: 40, limit: 1 << 30),
  );
  timed(
    'walk six deep, no limit on entries',
    () => walkFolders(roots, limit: 1 << 30),
  );

  // How deep things lie, counted from the folders walked.
  final depths = <int, int>{};
  for (final entry in deep) {
    var depth = 0;
    for (final root in roots) {
      if (entry.folder.length >= root.length &&
          entry.folder.toLowerCase().startsWith(root.toLowerCase())) {
        depth =
            separator.allMatches(entry.folder.substring(root.length)).length +
            1;
        break;
      }
    }
    depths[depth] = (depths[depth] ?? 0) + 1;
  }
  var running = 0;
  for (final depth in depths.keys.toList()..sort()) {
    running += depths[depth]!;
    stdout.writeln(
      '  depth $depth: ${depths[depth]} (to here ${running * 100 ~/ deep.length}%)',
    );
  }

  final kept = File(
    '${Directory.systemTemp.createTempSync('watson-measure').path}'
    '${separator}files.txt',
  );
  var clock = Stopwatch()..start();
  writeFileIndex(kept, roots, shipped);
  stdout.writeln(
    'kept index: ${kept.lengthSync() ~/ 1024} KB, '
    'written in ${clock.elapsedMilliseconds} ms',
  );
  clock = Stopwatch()..start();
  final read = readFileIndex(kept, roots);
  stdout.writeln(
    'kept index read: ${read?.length} entries in ${clock.elapsedMilliseconds} ms',
  );
  kept.parent.deleteSync(recursive: true);

  searches(roots);
}

/// How a search goes for lists of several sizes: how long until the
/// answer, the longest the UI is held up on the way, and the memory
/// the list takes.
Future<void> searches(List<String> roots) async {
  for (final size in [20000, 100000, 250000, 500000]) {
    final before = ProcessInfo.currentRss;
    final entries = walkFolders(roots, limit: size);
    if (entries.length < size) {
      stdout.writeln('no ${size ~/ 1000}k: only ${entries.length} entries');
      break;
    }
    final source = FilesSource(_Found(entries));
    await source.scan(roots);
    final mb = (ProcessInfo.currentRss - before) / (1024 * 1024);
    stdout.writeln(
      '${size ~/ 1000}k entries, about ${mb.toStringAsFixed(0)} MB:',
    );
    for (final query in ['re', 'report', 'f report 2024']) {
      // Something else that wants a turn, as keys and frames do: the
      // longest it is kept waiting is the longest the UI is held up.
      var longest = 0;
      var running = true;
      final gap = Stopwatch()..start();
      Future<void> tick() async {
        while (running) {
          await Future<void>.delayed(Duration.zero);
          if (gap.elapsedMicroseconds > longest) {
            longest = gap.elapsedMicroseconds;
          }
          gap.reset();
        }
      }

      final ticking = tick();
      await Future<void>.delayed(Duration.zero);
      gap.reset();
      longest = 0;
      final clock = Stopwatch()..start();
      final rows = source.search(query).length;
      final atOnce = clock.elapsedMicroseconds;
      if (source.waiting) await source.answer();
      final whole = clock.elapsedMicroseconds;
      final found = source.search(query).length;
      running = false;
      await ticking;
      stdout.writeln(
        '  ${query.length} letters: $found rows in '
        '${(whole / 1000).toStringAsFixed(1)} ms '
        '($rows at once, in ${(atOnce / 1000).toStringAsFixed(2)} ms); '
        'UI held up at most ${(longest / 1000).toStringAsFixed(1)} ms',
      );
    }
  }
}

class _Found implements FileCatalog {
  _Found(this._entries);
  final List<FileEntry> _entries;

  @override
  Future<List<FileEntry>> scan(List<String> folders) async => _entries;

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
