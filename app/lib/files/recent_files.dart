import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'files_source.dart';

/// Files the OS records as opened lately.
abstract interface class RecentFiles {
  /// The newest first, no more than [limit], of those still there; null
  /// when the record could not be read.
  Future<List<FileEntry>?> recent(int limit);
}

/// [RecentFiles] from the paths [paths] reads, newest first.
class OsRecentFiles implements RecentFiles {
  OsRecentFiles(this.paths);

  final Future<List<String>> Function() paths;

  @override
  Future<List<FileEntry>?> recent(int limit) async {
    final List<String> newest;
    try {
      newest = await paths();
    } on Object {
      return null;
    }
    return Isolate.run(() => recentEntries(newest, limit));
  }
}

/// [paths] that are still there, once each, as files and folders.
List<FileEntry> recentEntries(List<String> paths, int limit) {
  final seen = <String>{};
  final found = <FileEntry>[];
  for (final path in paths) {
    if (found.length >= limit) break;
    if (!seen.add(Platform.isLinux ? path : path.toLowerCase())) continue;
    final type = FileSystemEntity.typeSync(path);
    if (type == FileSystemEntityType.notFound) continue;
    final at = path.lastIndexOf(Platform.pathSeparator);
    if (at < 0 || at == path.length - 1) continue;
    found.add(
      FileEntry(
        name: path.substring(at + 1),
        folder: at == 0 ? path.substring(0, 1) : path.substring(0, at),
        isFolder: type == FileSystemEntityType.directory,
      ),
    );
  }
  return found;
}

/// The shortcuts Windows leaves in Recent, newest first.
Future<List<String>> windowsRecent(String folder) => Isolate.run(() {
  // One may go, or be locked, while the rest are read.
  T? unless<T>(T Function() read) {
    try {
      return read();
    } on FileSystemException {
      return null;
    }
  }

  final links = [
    for (final file in Directory(folder).listSync())
      if (file is File && file.path.toLowerCase().endsWith('.lnk'))
        if (unless(file.lastModifiedSync) case final at?) (file, at),
  ]..sort((a, b) => b.$2.compareTo(a.$2));
  return [
    for (final (link, _) in links.take(_mostRead))
      if (unless(link.readAsBytesSync) case final bytes?) ?readShortcut(bytes),
  ];
});

/// More than are listed, as some have gone since.
const _mostRead = 200;

/// Where a shortcut (`.lnk`) on a local disk leads, or null.
String? readShortcut(Uint8List bytes) {
  try {
    final data = ByteData.sublistView(bytes);
    if (data.getUint32(0, Endian.little) != 0x4C) return null;
    final flags = data.getUint32(0x14, Endian.little);
    var at = 0x4C;
    if (flags & 1 != 0) at += 2 + data.getUint16(at, Endian.little);
    if (flags & 2 == 0) return null;
    final header = data.getUint32(at + 4, Endian.little);
    if (data.getUint32(at + 8, Endian.little) & 1 == 0) return null;
    // Newer shortcuts may give the path in UTF-16 too, which says more.
    final wide = header >= 0x24 ? data.getUint32(at + 28, Endian.little) : 0;
    final wideSuffix = header >= 0x24
        ? data.getUint32(at + 32, Endian.little)
        : 0;
    if (wide != 0 && wideSuffix != 0) {
      return _utf16(bytes, at + wide) + _utf16(bytes, at + wideSuffix);
    }
    return _ansi(bytes, at + data.getUint32(at + 16, Endian.little)) +
        _ansi(bytes, at + data.getUint32(at + 24, Endian.little));
  } on RangeError {
    return null;
  }
}

String _ansi(Uint8List bytes, int from) {
  final end = bytes.indexOf(0, from);
  if (end < 0) throw RangeError('unended');
  return systemEncoding.decode(bytes.sublist(from, end));
}

String _utf16(Uint8List bytes, int from) {
  final units = <int>[];
  for (var at = from; ; at += 2) {
    final unit = bytes[at] | bytes[at + 1] << 8;
    if (unit == 0) return String.fromCharCodes(units);
    units.add(unit);
  }
}

/// The files in `recently-used.xbel`, newest first.
Future<List<String>> linuxRecent(String file) =>
    Isolate.run(() => readXbel(File(file).readAsStringSync()));

/// The local files bookmarked in [xbel], latest used or changed first.
List<String> readXbel(String xbel) {
  final found = <(String, DateTime)>[];
  for (final tag in RegExp(r'<bookmark\s[^>]*>').allMatches(xbel)) {
    final at = {
      for (final pair in RegExp(r'(\w+)="([^"]*)"').allMatches(tag[0]!))
        pair[1]!: _unescape(pair[2]!),
    };
    final href = Uri.tryParse(at['href'] ?? '');
    if (href == null || href.scheme != 'file') continue;
    // A host or a `#` is no path on this machine.
    if (href.host.isNotEmpty || href.hasFragment || href.hasQuery) continue;
    final times = [
      for (final name in ['added', 'modified', 'visited'])
        ?DateTime.tryParse(at[name] ?? ''),
    ];
    if (times.isEmpty) continue;
    found.add((
      href.toFilePath(windows: false),
      times.reduce((a, b) => a.isAfter(b) ? a : b),
    ));
  }
  found.sort((a, b) => b.$2.compareTo(a.$2));
  return [for (final (path, _) in found) path];
}

/// [text] as it was before XML escaped it.
String _unescape(String text) => text.replaceAllMapped(
  RegExp(r'&(?:#x([0-9a-f]+)|#(\d+)|(\w+));', caseSensitive: false),
  (m) => m[1] != null
      ? String.fromCharCode(int.parse(m[1]!, radix: 16))
      : m[2] != null
      ? String.fromCharCode(int.parse(m[2]!))
      : const {
              'amp': '&',
              'lt': '<',
              'gt': '>',
              'quot': '"',
              'apos': "'",
            }[m[3]!] ??
            m[0]!,
);
