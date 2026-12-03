import 'dart:collection';
import 'dart:io';
import 'dart:isolate';

import 'files_source.dart';

/// Reads the folders themselves, away from the UI thread.
class DiskFileCatalog implements FileCatalog {
  @override
  Future<List<FileEntry>> scan(List<String> folders) =>
      Isolate.run(() => walkFolders(folders));
}

/// Folders that hold a great many files nobody opens by name.
const _skippedFolders = {'node_modules', '__pycache__'};

/// Files the OS and Office leave about, and shortcuts, which the apps
/// list already covers.
const _skippedFiles = {'desktop.ini', 'thumbs.db'};

bool _skipped(String name, {required bool isFolder}) {
  if (name.startsWith('.') || name.startsWith(r'$') || name.startsWith('~')) {
    return true;
  }
  final key = name.toLowerCase();
  if (isFolder) return _skippedFolders.contains(key);
  return _skippedFiles.contains(key) ||
      key.endsWith('.lnk') ||
      key.endsWith('.tmp');
}

/// Everything in [roots], to [maxDepth] folders down and no more than
/// [limit] entries. Nearer the top comes first, so it is the deepest
/// that a limit leaves out. Links are not followed.
List<FileEntry> walkFolders(
  List<String> roots, {
  int maxDepth = 6,
  int limit = 100000,
}) {
  final separator = Platform.pathSeparator;
  final found = <FileEntry>[];
  final seen = <String>{};
  final waiting = Queue<(String, int)>();
  for (final root in roots) {
    // "C:\Users\me\" and "C:\Users\me" are one folder; "C:\" keeps its
    // separator.
    final trimmed = root.length > 3 && root.endsWith(separator)
        ? root.substring(0, root.length - 1)
        : root;
    waiting.add((trimmed, 1));
  }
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
      if (_skipped(name, isFolder: isFolder)) continue;
      if (found.length >= limit) return found;
      found.add(FileEntry(name: name, folder: folder, isFolder: isFolder));
      if (isFolder && depth < maxDepth) waiting.add((path, depth + 1));
    }
  }
  return found;
}
