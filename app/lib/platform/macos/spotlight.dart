import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../files/file_catalog.dart';
import '../../files/files_source.dart';

/// Runs `mdfind` with [arguments] and gives the first [limit] paths it
/// prints that [keep] keeps, or null if it fails.
typedef SpotlightRun = Future<List<String>?> Function(
  List<String> arguments,
  int limit,
  bool Function(String path) keep,
);

/// Files in the user's own folder from Spotlight, through `mdfind`.
class SpotlightFinder implements FileFinder {
  SpotlightFinder({
    required String home,
    this.run = runMdfind,
    this.isFolder = FileSystemEntity.isDirectorySync,
  }) : home = home.endsWith('/') ? home.substring(0, home.length - 1) : home;

  final String home;
  final SpotlightRun run;
  final bool Function(String path) isFolder;

  @override
  String get name => 'Spotlight';

  @override
  String get reach => 'in your home folder';

  @override
  late final bool ready = home.isNotEmpty && File(mdfind).existsSync();

  @override
  Future<List<FileEntry>?> find(
    List<String> words,
    int limit, {
    Set<String> kinds = const {},
    bool folders = false,
  }) async {
    final asks = spotlightAsks(words, limit, kinds: kinds, folders: folders);
    bool keep(String path) => spotlightKeeps(path, home);
    final answers = await Future.wait([
      for (final (query, most) in asks)
        run(['-0', '-onlyin', home, query], most, keep),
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

/// Files in [home] used in the last month, newest first.
Future<List<String>> macRecent(
  String home, {
  SpotlightRun run = runMdfind,
}) async {
  if (home.isEmpty) throw const FileSystemException('no home folder');
  final records = await run(
    [
      '-0',
      '-onlyin',
      home,
      '-attr',
      'kMDItemLastUsedDate',
      r'kMDItemLastUsedDate >= $time.today(-30)',
    ],
    _mostRecent,
    (record) => spotlightKeeps(lastUsed(record).$1, home),
  );
  if (records == null) throw const FileSystemException('mdfind failed');
  final used = [for (final record in records) lastUsed(record)]
    ..sort((a, b) => (b.$2 ?? _never).compareTo(a.$2 ?? _never));
  return [for (final (path, _) in used) path];
}

/// All a month's are read, as they come in no order, to keep the newest.
const _mostRecent = 5000;
final _never = DateTime.utc(1970);

/// The path and date in what `mdfind -attr kMDItemLastUsedDate` gives
/// for a file: `/a/b.txt   kMDItemLastUsedDate = 2026-01-02 03:04:05 +0000`.
(String, DateTime?) lastUsed(String record) {
  final match = RegExp(
    r'^(.*?)\s+kMDItemLastUsedDate = (.*)$',
    dotAll: true,
  ).firstMatch(record);
  if (match == null) return (record, null);
  return (
    match[1]!,
    DateTime.tryParse(
      match[2]!.trim().replaceFirst(RegExp(r' (?=[+-]\d{4}$)'), ''),
    ),
  );
}

/// Spotlight's queries for [words] (query, how many): names that hold
/// every word, and those that start with the first, which a short word's
/// many matches might otherwise crowd out.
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

/// Where iCloud Drive keeps its files, under the home folder.
const _iCloud = 'Library/Mobile Documents/com~apple~CloudDocs/';

/// The folders and name of [path] below [home], or null if it is not
/// there, is in Library or a hidden folder, or has a name left out.
List<String>? _below(String path, String home) {
  if (!path.startsWith('$home/')) return null;
  var rest = path.substring(home.length + 1);
  if (rest.startsWith(_iCloud)) {
    rest = rest.substring(_iCloud.length);
  } else if (rest.startsWith('Library/')) {
    return null;
  }
  final parts = rest.split('/');
  for (var i = 0; i < parts.length - 1; i++) {
    if (skippedName(parts[i], isFolder: true)) return null;
  }
  final name = parts.last;
  // Left out whether it is a file or a folder: `.x`, `~x`.
  if (name.isEmpty ||
      skippedName(name, isFolder: false) && skippedName(name, isFolder: true)) {
    return null;
  }
  return parts;
}

/// Whether [path] can be shown, as far as its name tells.
bool spotlightKeeps(String path, String home) => _below(path, home) != null;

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
    final parts = _below(path, home);
    if (parts == null) continue;
    final folder = isFolder(path);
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

/// `mdfind`, stopped once it has printed [limit] paths [keep] keeps, or
/// after two seconds with what it had. Null if it fails, or prints
/// nothing in that time.
Future<List<String>?> runMdfind(
  List<String> arguments,
  int limit,
  bool Function(String path) keep, {
  String command = mdfind,
}) async {
  final Process process;
  try {
    process = await Process.start(command, arguments);
  } on ProcessException {
    return null;
  }
  unawaited(process.stderr.drain<void>());
  final paths = <String>[];
  final done = Completer<bool>();
  late final StreamSubscription<String> lines;
  // Paths end in NUL, as `-0` asks: a name may hold a line break.
  var partial = '';
  lines = process.stdout
      .transform(const Utf8Decoder(allowMalformed: true))
      .listen(
        (text) {
          final ended = (partial + text).split('\x00');
          partial = ended.removeLast();
          for (final path in ended) {
            if (path.isNotEmpty && paths.length < limit && keep(path)) {
              paths.add(path);
            }
          }
          if (paths.length >= limit && !done.isCompleted) done.complete(false);
        },
        onDone: () {
          if (!done.isCompleted) done.complete(true);
        },
      );
  final ended = await done.future.timeout(
    const Duration(seconds: 2),
    onTimeout: () => false,
  );
  await lines.cancel();
  if (ended) return await process.exitCode == 0 ? paths : null;
  process.kill();
  return paths.isNotEmpty ? paths : null;
}
