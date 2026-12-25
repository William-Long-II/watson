/// Whether a file is kept only online, by OneDrive, iCloud or another
/// cloud folder, so that reading it would download it.
library;

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// Whether the file or folder at [path] is kept only online: reading it
/// would download it first. False when that cannot be told, and on
/// Linux, which has no such files of its own.
bool isOnlineOnly(String path) {
  try {
    if (Platform.isWindows) {
      bool online(String path) =>
          isWindowsOnlineOnly(windowsAttributes(path) ?? 0);
      // A link's own attributes are not its target's, but reading it
      // reads the target.
      return online(path) || online(File(path).resolveSymbolicLinksSync());
    }
    if (Platform.isMacOS) {
      final flags = macFlags(path);
      return flags != null && flags & macDataless != 0;
    }
  } on FileSystemException {
    // Gone.
  } on ArgumentError {
    // A call this system does not have.
  }
  return false;
}

/// FILE_ATTRIBUTE_OFFLINE, FILE_ATTRIBUTE_RECALL_ON_OPEN and
/// FILE_ATTRIBUTE_RECALL_ON_DATA_ACCESS: OneDrive marks a file kept only
/// online with the last.
const _windowsOnline = 0x1000 | 0x40000 | 0x400000;

/// Whether Windows file [attributes] mark a file kept only online.
bool isWindowsOnlineOnly(int attributes) => attributes & _windowsOnline != 0;

/// SF_DATALESS: a file iCloud keeps only online, its contents not on
/// this Mac.
const macDataless = 0x40000000;

/// The Windows attributes of [path]; null when it is not there.
int? windowsAttributes(String path) {
  final name = _long(path).toNativeUtf16();
  try {
    final attributes = _getFileAttributes(name);
    return attributes == 0xFFFFFFFF ? null : attributes;
  } finally {
    calloc.free(name);
  }
}

/// [path] with the `\\?\` prefix Windows needs to look up a path of
/// 260 characters or more.
String _long(String path) {
  final full = path.replaceAll('/', r'\');
  if (full.length < 260 || full.startsWith(r'\\?\')) return full;
  return full.startsWith(r'\\')
      ? '\\\\?\\UNC\\${full.substring(2)}'
      : '\\\\?\\$full';
}

final _getFileAttributes = DynamicLibrary.open('kernel32.dll')
    .lookupFunction<
      Uint32 Function(Pointer<Utf16>),
      int Function(Pointer<Utf16>)
    >('GetFileAttributesW');

/// The flags (st_flags, as `chflags` sets them) of [path] on a Mac;
/// null when it is not there.
int? macFlags(String path) {
  final name = path.toNativeUtf8();
  final stat = calloc<Uint8>(_macStatSize);
  try {
    if (_macStat(name, stat) != 0) return null;
    return stat.cast<Uint32>()[_macFlagsAt ~/ 4];
  } finally {
    calloc.free(name);
    calloc.free(stat);
  }
}

/// The size of a Mac's struct stat (with 64-bit inode numbers), and
/// where st_flags is in it: after the device, mode, links, inode,
/// owner, group, special device, four times, size, blocks and block
/// size.
const _macStatSize = 144;
const _macFlagsAt = 116;

typedef _StatNative = Int32 Function(Pointer<Utf8>, Pointer<Uint8>);
typedef _Stat = int Function(Pointer<Utf8>, Pointer<Uint8>);

final _macStat = () {
  final system = DynamicLibrary.process();
  // An Intel Mac names the stat with 64-bit inode numbers so; on Apple
  // silicon it is the only one, under its plain name.
  try {
    return system.lookupFunction<_StatNative, _Stat>(r'stat$INODE64');
  } on ArgumentError {
    return system.lookupFunction<_StatNative, _Stat>('stat');
  }
}();
