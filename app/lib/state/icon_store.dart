import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../platform/platform.dart';

/// The icons from the last run, kept in one file so the next launch can
/// draw them before asking the OS again.
///
/// With no [file] nothing is kept, which is what tests want.
class IconStore {
  IconStore({this.file});

  final File? file;

  // "WICN", then a format version. Everything is little-endian.
  static const _magic = 0x4E434957;
  static const _version = 1;

  /// The saved icons by path. Empty when there is no file or it cannot
  /// be read: the cache is only ever a copy of what the OS can give.
  Future<Map<String, IconPixels>> read() async {
    final file = this.file;
    if (file == null) return {};
    try {
      return _decode(await file.readAsBytes());
    } on FileSystemException {
      return {};
    } on FormatException {
      return {};
    } on RangeError {
      return {};
    }
  }

  /// Replaces the file with [icons].
  Future<void> write(Map<String, IconPixels> icons) async {
    final file = this.file;
    if (file == null) return;
    try {
      await file.parent.create(recursive: true);
      // Written beside the file and renamed, so a crash part-way leaves
      // the old one whole.
      final temp = File('${file.path}.tmp');
      await temp.writeAsBytes(_encode(icons), flush: true);
      await temp.rename(file.path);
    } on FileSystemException {
      // The next launch reads the icons from the OS again.
    }
  }

  static Uint8List _encode(Map<String, IconPixels> icons) {
    final out = BytesBuilder(copy: false);
    void u32(int value) => out.add(
      Uint8List(4)..buffer.asByteData().setUint32(0, value, Endian.little),
    );

    u32(_magic);
    u32(_version);
    u32(icons.length);
    for (final MapEntry(key: path, value: icon) in icons.entries) {
      final name = utf8.encode(path);
      u32(name.length);
      out.add(name);
      u32(icon.width);
      u32(icon.height);
      u32(icon.bytes.length);
      out.add(icon.bytes);
    }
    return out.takeBytes();
  }

  static Map<String, IconPixels> _decode(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    var at = 0;
    int u32() {
      final value = data.getUint32(at, Endian.little);
      at += 4;
      return value;
    }

    Uint8List take(int length) {
      final view = Uint8List.sublistView(bytes, at, at + length);
      at += length;
      return view;
    }

    if (u32() != _magic || u32() != _version) {
      throw const FormatException('not an icon cache');
    }
    final count = u32();
    final icons = <String, IconPixels>{};
    for (var i = 0; i < count; i++) {
      final path = utf8.decode(take(u32()));
      final width = u32();
      final height = u32();
      final pixels = take(u32());
      if (pixels.length != width * height * 4) {
        throw const FormatException('icon size does not match its pixels');
      }
      icons[path] = IconPixels(pixels, width, height);
    }
    return icons;
  }
}
