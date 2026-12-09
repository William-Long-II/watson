import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../files/file_catalog.dart';
import '../../files/files_source.dart';

/// Runs `mdfind` with [arguments] and gives the first [limit] paths it
/// prints, or null if it fails or takes too long.
typedef SpotlightRun = Future<List<String>?> Function(
  List<String> arguments,
  int limit,
);

/// Files in the user's own folder from Spotlight, through `mdfind`.
class SpotlightFinder implements FileFinder {
  SpotlightFinder({
    required this.home,
    this.run = runMdfind,
    this.isFolder = FileSystemEntity.isDirectorySync,
  });

  final String home;
  final SpotlightRun run;
  final bool Function(String path) isFolder;

  @override
  String get name => 'Spotlight';

  @override
  String get reach => 'your home folder';

  @override
  late final bool ready = File(mdfind).existsSync();

  @override
  Future<List<FileEntry>?> find(
    List<String> words,
    int limit, {
    Set<String> kinds = const {},
    bool folders = false,
  }) async {
    final asks = spotlightAsks(words, limit, kinds: kinds, folders: folders);
    if (asks.isEmpty) return const [];
    final answers = await Future.wait([
      for (final (query, most) in asks) run(['-onlyin', home, query], most),
    ]);
    if (answers.contains(null)) return null;
    final seen = <String>{};
    return readSpotlight(
      [
        for (final paths in answers)
          for (final path in paths!)
            if (seen.add(path)) path,
      ],
      home: home,
      isFolder: isFolder,
    );
  }
}

const mdfind = '/usr/bin/mdfind';

/// Spotlight's queries for [words] (query, how many): any that match,
/// and those that start with the first word, which a short word's many
/// matches might otherwise crowd out.
List<(String, int)> spotlightAsks(
  List<String> words,
  int limit, {
  Set<String> kinds = const {},
  bool folders = false,
}) {
  final plain = [
    for (final word in words)
      if (word.replaceAll(RegExp(r'["*\\]'), '') case final text
          when text.isNotEmpty)
        text,
  ];
  final filters = [
    if (kinds.isNotEmpty)
      '(${[for (final kind in kinds) 'kMDItemFSName == "*.$kind"c'].join(' || ')})',
    if (folders) 'kMDItemContentType == "public.folder"',
  ];
  String query(List<String> names) => [...names, ...filters].join(' && ');
  if (plain.isEmpty) {
    return filters.isEmpty ? const [] : [(query(const []), limit)];
  }
  final having = [for (final word in plain) 'kMDItemFSName == "*$word*"cd'];
  return [
    (query(having), limit),
    (
      query(['kMDItemFSName == "${plain.first}*"cd', ...having.skip(1)]),
      limit ~/ 3,
    ),
  ];
}

/// [paths] as files and folders, less what the walk leaves out and what
/// is in the hidden folders and Library under [home].
List<FileEntry> readSpotlight(
  List<String> paths, {
  required String home,
  required bool Function(String path) isFolder,
}) {
  final folders = <String, String>{};
  final found = <FileEntry>[];
  for (final path in paths) {
    if (!path.startsWith('$home/')) continue;
    final parts = path.substring(home.length + 1).split('/');
    if (parts.first == 'Library') continue;
    final folder = isFolder(path);
    final inside = parts.sublist(0, parts.length - 1);
    if (inside.any((part) => skippedName(part, isFolder: true))) continue;
    if (skippedName(parts.last, isFolder: folder)) continue;
    final at = path.lastIndexOf('/');
    final parent = path.substring(0, at);
    found.add(
      FileEntry(
        name: path.substring(at + 1),
        folder: folders.putIfAbsent(parent, () => parent),
        isFolder: folder,
      ),
    );
  }
  return found;
}

/// `mdfind`, stopped once it has printed [limit] paths or two seconds
/// have gone.
Future<List<String>?> runMdfind(List<String> arguments, int limit) async {
  final Process process;
  try {
    process = await Process.start(mdfind, arguments);
  } on ProcessException {
    return null;
  }
  unawaited(process.stderr.drain<void>());
  final paths = <String>[];
  final done = Completer<bool>();
  late final StreamSubscription<String> lines;
  lines = process.stdout
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen(
        (line) {
          if (line.isNotEmpty) paths.add(line);
          if (paths.length >= limit && !done.isCompleted) done.complete(true);
        },
        onDone: () {
          if (!done.isCompleted) done.complete(true);
        },
      );
  final finished = await done.future.timeout(
    const Duration(seconds: 2),
    onTimeout: () => false,
  );
  await lines.cancel();
  process.kill();
  if (!finished) return null;
  return paths.length > limit ? paths.sublist(0, limit) : paths;
}
