import 'dart:collection';
import 'dart:io';
import 'dart:isolate';

import 'files_source.dart';

/// Reads the folders themselves, away from the UI thread, and keeps
/// what it found in [kept] for the next time Watson starts.
class DiskFileCatalog implements FileCatalog {
  DiskFileCatalog({this.kept});

  final File? kept;

  @override
  Future<List<FileEntry>> scan(List<String> folders) {
    final kept = this.kept;
    return Isolate.run(() {
      final found = walkFolders(folders);
      if (kept != null) writeFileIndex(kept, folders, found);
      return found;
    });
  }

  @override
  Future<List<FileEntry>> look(List<String> paths, List<String> folders) =>
      Isolate.run(() => lookAt(paths, folders));

  @override
  Future<List<FileEntry>?> recall(List<String> folders) async {
    final kept = this.kept;
    if (kept == null) return null;
    return Isolate.run(() => readFileIndex(kept, folders));
  }

  @override
  void forget() {
    try {
      kept?.deleteSync();
    } on FileSystemException {
      // Never written.
    }
  }
}

/// How deep below a chosen folder files are found.
const _deepest = 6;

/// Folders that hold a great many files nobody opens by name.
const _skippedFolders = {'node_modules', '__pycache__'};

/// Files the OS and Office leave about, and shortcuts, which the apps
/// list already covers.
const _skippedFiles = {'desktop.ini', 'thumbs.db'};

/// Whether a file or folder called [name] is left out of what is found.
bool skippedName(String name, {required bool isFolder}) {
  if (name.startsWith('.') || name.startsWith(r'$') || name.startsWith('~')) {
    return true;
  }
  final key = name.toLowerCase();
  if (isFolder) return _skippedFolders.contains(key);
  return _skippedFiles.contains(key) ||
      key.endsWith('.lnk') ||
      key.endsWith('.tmp');
}

/// Whether any of [folders], the names of the folders a file is in, is
/// one whose files are left out of what is found.
bool inSkippedFolder(Iterable<String> folders) =>
    folders.any((folder) => skippedName(folder, isFolder: true));

/// Everything in [roots], to [maxDepth] folders down and no more than
/// [limit] entries. Nearer the top comes first, so it is the deepest
/// that a limit leaves out. Links are not followed.
List<FileEntry> walkFolders(
  List<String> roots, {
  int maxDepth = _deepest,
  int limit = fileLimit,
}) {
  final found = <FileEntry>[];
  _walk(
    [for (final root in roots) (_trimmed(root), 1)],
    found,
    maxDepth,
    limit,
  );
  return found;
}

/// "C:\Users\me\" and "C:\Users\me" are one folder; "C:\" keeps its
/// separator.
String _trimmed(String root) =>
    root.length > 3 && root.endsWith(Platform.pathSeparator)
    ? root.substring(0, root.length - 1)
    : root;

/// Adds to [found] what is in each folder of [from], which comes with
/// how deep its own contents are.
void _walk(
  List<(String, int)> from,
  List<FileEntry> found,
  int maxDepth,
  int limit,
) {
  final separator = Platform.pathSeparator;
  final seen = <String>{};
  final waiting = Queue<(String, int)>.of(from);
  while (waiting.isNotEmpty) {
    final (folder, depth) = waiting.removeFirst();
    // One listed folder may be inside another.
    if (!seen.add(folder.toLowerCase())) continue;
    final List<FileSystemEntity> children;
    try {
      children = Directory(folder).listSync(followLinks: false);
    } on FileSystemException {
      // Gone, or not ours to read; the rest still index.
      continue;
    }
    for (final child in children) {
      final isFolder = child is Directory;
      if (!isFolder && child is! File) continue;
      final path = child.path;
      final name = path.substring(path.lastIndexOf(separator) + 1);
      if (skippedName(name, isFolder: isFolder)) continue;
      if (found.length >= limit) return;
      found.add(FileEntry(name: name, folder: folder, isFolder: isFolder));
      if (isFolder && depth < maxDepth) waiting.add((path, depth + 1));
    }
  }
}

/// How many folders down from one of [roots] [path] is, 1 for what is
/// in a root itself. Null when a walk of the roots would not reach it.
/// Its own name is not judged: that depends on what it is.
int? depthUnder(String path, List<String> roots, {int maxDepth = _deepest}) {
  final separator = Platform.pathSeparator;
  final lower = path.toLowerCase();
  int? least;
  for (final root in roots) {
    final top = _trimmed(root).toLowerCase();
    final start = top.endsWith(separator) ? top.length : top.length + 1;
    if (lower.length <= start || !lower.startsWith(top)) continue;
    if (start > top.length && lower[top.length] != separator) continue;
    final parts = path.substring(start).split(separator);
    if (parts.length > maxDepth || parts.last.isEmpty) continue;
    var hidden = false;
    for (var i = 0; i < parts.length - 1 && !hidden; i++) {
      hidden = parts[i].isEmpty || skippedName(parts[i], isFolder: true);
    }
    if (hidden) continue;
    if (least == null || parts.length < least) least = parts.length;
  }
  return least;
}

/// What is at [paths] now, with what is in those that are folders: the
/// part of a walk of [roots] that a change at [paths] would alter.
List<FileEntry> lookAt(
  List<String> paths,
  List<String> roots, {
  int maxDepth = _deepest,
  int limit = fileLimit,
}) {
  final separator = Platform.pathSeparator;
  final found = <FileEntry>[];
  final inside = <(String, int)>[];
  for (final path in paths) {
    final depth = depthUnder(path, roots, maxDepth: maxDepth);
    if (depth == null) continue;
    final type = FileSystemEntity.typeSync(path, followLinks: false);
    final isFolder = type == FileSystemEntityType.directory;
    if (!isFolder && type != FileSystemEntityType.file) continue;
    final slash = path.lastIndexOf(separator);
    final name = path.substring(slash + 1);
    if (skippedName(name, isFolder: isFolder)) continue;
    var folder = path.substring(0, slash);
    // "C:" is the drive's current folder; "C:\" is its top.
    if (!folder.contains(separator)) folder = '$folder$separator';
    found.add(FileEntry(name: name, folder: folder, isFolder: isFolder));
    if (isFolder && depth < maxDepth) inside.add((path, depth + 1));
  }
  _walk(inside, found, maxDepth, limit);
  return found;
}

const _indexHeader = 'watson-files 1';

/// Writes [entries], found in [roots], to [file]. Entries in one
/// folder are expected one after another, as a walk leaves them.
void writeFileIndex(File file, List<String> roots, List<FileEntry> entries) {
  final out = StringBuffer()..writeln(_indexHeader);
  for (final root in roots) {
    out.writeln('R$root');
  }
  String? folder;
  for (final entry in entries) {
    // Lines are what keep one name from the next.
    if (entry.name.contains('\n') || entry.folder.contains('\n')) continue;
    if (entry.folder != folder) {
      folder = entry.folder;
      out.writeln('D$folder');
    }
    out.writeln('${entry.isFolder ? 'd' : 'f'}${entry.name}');
  }
  try {
    final fresh = File('${file.path}.new')
      ..createSync(recursive: true)
      ..writeAsStringSync(out.toString(), flush: true);
    fresh.renameSync(file.path);
  } on FileSystemException {
    // Not kept this time; the next start looks for itself.
  }
}

/// What [writeFileIndex] kept in [file], or null when that was for
/// other folders than [roots] or cannot be read.
List<FileEntry>? readFileIndex(File file, List<String> roots) {
  final List<String> lines;
  try {
    lines = file.readAsStringSync().split('\n');
  } on FileSystemException {
    return null;
  } on FormatException {
    return null;
  }
  if (lines.first != _indexHeader) return null;
  final kept = <String>[];
  final found = <FileEntry>[];
  String? folder;
  for (final line in lines.skip(1)) {
    if (line.isEmpty) continue;
    final rest = line.substring(1);
    final kind = line[0];
    if (kind == 'R') {
      kept.add(rest);
    } else if (kind == 'D') {
      folder = rest;
    } else if ((kind == 'd' || kind == 'f') && folder != null) {
      found.add(FileEntry(name: rest, folder: folder, isFolder: kind == 'd'));
    } else {
      return null;
    }
  }
  if (kept.length != roots.length) return null;
  for (var i = 0; i < kept.length; i++) {
    if (kept[i] != roots[i]) return null;
  }
  return found;
}
