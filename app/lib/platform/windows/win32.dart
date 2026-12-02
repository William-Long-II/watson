/// The Win32 calls the app needs, bound by hand so it builds without
/// plugins.
library;

import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../platform.dart';

final _shell32 = DynamicLibrary.open('shell32.dll');
final _user32 = DynamicLibrary.open('user32.dll');
final _gdi32 = DynamicLibrary.open('gdi32.dll');
final _ole32 = DynamicLibrary.open('ole32.dll');

final _coInitializeEx = _ole32
    .lookupFunction<
      Int32 Function(Pointer<Void>, Uint32),
      int Function(Pointer<Void>, int)
    >('CoInitializeEx');
final _shGetFileInfo = _shell32
    .lookupFunction<
      IntPtr Function(Pointer<Utf16>, Uint32, Pointer<Uint8>, Uint32, Uint32),
      int Function(Pointer<Utf16>, int, Pointer<Uint8>, int, int)
    >('SHGetFileInfoW');
final _shGetImageList = _shell32
    .lookupFunction<
      Int32 Function(Int32, Pointer<Uint8>, Pointer<Pointer<IntPtr>>),
      int Function(int, Pointer<Uint8>, Pointer<Pointer<IntPtr>>)
    >('SHGetImageList');
final _shellExecute = _shell32
    .lookupFunction<
      IntPtr Function(
        IntPtr,
        Pointer<Utf16>,
        Pointer<Utf16>,
        Pointer<Utf16>,
        Pointer<Utf16>,
        Int32,
      ),
      int Function(
        int,
        Pointer<Utf16>,
        Pointer<Utf16>,
        Pointer<Utf16>,
        Pointer<Utf16>,
        int,
      )
    >('ShellExecuteW');
final _getIconInfo = _user32
    .lookupFunction<
      Int32 Function(IntPtr, Pointer<Uint8>),
      int Function(int, Pointer<Uint8>)
    >('GetIconInfo');
final _destroyIcon = _user32
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('DestroyIcon');
final _getDC = _user32
    .lookupFunction<IntPtr Function(IntPtr), int Function(int)>('GetDC');
final _releaseDC = _user32
    .lookupFunction<Int32 Function(IntPtr, IntPtr), int Function(int, int)>(
      'ReleaseDC',
    );
final _getDIBits = _gdi32
    .lookupFunction<
      Int32 Function(
        IntPtr,
        IntPtr,
        Uint32,
        Uint32,
        Pointer<Uint8>,
        Pointer<Uint8>,
        Uint32,
      ),
      int Function(int, int, int, int, Pointer<Uint8>, Pointer<Uint8>, int)
    >('GetDIBits');
final _deleteObject = _gdi32
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('DeleteObject');

typedef _GetIconNative = Int32 Function(
  Pointer<IntPtr>,
  Int32,
  Uint32,
  Pointer<IntPtr>,
);
typedef _GetIconDart = int Function(Pointer<IntPtr>, int, int, Pointer<IntPtr>);

/// Opens [path] the way double-clicking it in File Explorer would.
bool shellOpen(String path) {
  final verb = 'open'.toNativeUtf16();
  final file = path.toNativeUtf16();
  final result = _shellExecute(0, verb, file, nullptr, nullptr, 1);
  calloc.free(verb);
  calloc.free(file);
  return result > 32;
}

/// Reads icons from the shell's 48 px image list, which is what File
/// Explorer shows for a file. Use one reader per thread.
class ShellIconReader {
  ShellIconReader() {
    _coInitializeEx(nullptr, 2 /* COINIT_APARTMENTTHREADED */);
    // IID_IImageList {46EB5926-582E-4017-9FDF-E8998DAA0950}
    const iid = [
      0x26, 0x59, 0xEB, 0x46, 0x2E, 0x58, 0x17, 0x40, //
      0x9F, 0xDF, 0xE8, 0x99, 0x8D, 0xAA, 0x09, 0x50,
    ];
    final riid = calloc<Uint8>(16);
    riid.asTypedList(16).setAll(0, iid);
    final out = calloc<Pointer<IntPtr>>();
    final hr = _shGetImageList(2 /* SHIL_EXTRALARGE */, riid, out);
    if (hr == 0 && out.value != nullptr) {
      _imageList = out.value;
      // Slot 10 of IImageList's vtable is GetIcon.
      final vtable = Pointer<IntPtr>.fromAddress(_imageList!.value);
      _getIcon = Pointer<NativeFunction<_GetIconNative>>.fromAddress(vtable[10])
          .asFunction<_GetIconDart>();
    }
    calloc.free(riid);
    calloc.free(out);
  }

  Pointer<IntPtr>? _imageList;
  _GetIconDart? _getIcon;

  /// The icon for the file at [path], or null when the shell has none.
  IconPixels? read(String path) {
    final imageList = _imageList;
    final getIcon = _getIcon;
    if (imageList == null || getIcon == null) return null;

    // SHFILEINFOW is 696 bytes; iIcon is the int after the 8-byte hIcon.
    final info = calloc<Uint8>(696);
    final file = path.toNativeUtf16();
    final found = _shGetFileInfo(
      file,
      0,
      info,
      696,
      0x4000 /* SHGFI_SYSICONINDEX */,
    );
    final index = (info + 8).cast<Int32>().value;
    calloc.free(file);
    calloc.free(info);
    if (found == 0) return null;

    final iconOut = calloc<IntPtr>();
    final hr = getIcon(imageList, index, 1 /* ILD_TRANSPARENT */, iconOut);
    final icon = iconOut.value;
    calloc.free(iconOut);
    if (hr != 0 || icon == 0) return null;

    try {
      return _pixels(icon);
    } finally {
      _destroyIcon(icon);
    }
  }

  IconPixels? _pixels(int icon) {
    // ICONINFO: hbmMask at byte 16, hbmColor at byte 24.
    final iconInfo = calloc<Uint8>(32);
    if (_getIconInfo(icon, iconInfo) == 0) {
      calloc.free(iconInfo);
      return null;
    }
    final mask = (iconInfo + 16).cast<IntPtr>().value;
    final color = (iconInfo + 24).cast<IntPtr>().value;
    calloc.free(iconInfo);

    final dc = _getDC(0);
    final header = calloc<Uint8>(40 + 12);
    Pointer<Uint8>? bits;
    try {
      if (color == 0) return null;
      final fields = header.cast<Int32>();
      fields[0] = 40;
      // With no buffer, GetDIBits fills in the bitmap's size.
      if (_getDIBits(dc, color, 0, 0, nullptr, header, 0) == 0) return null;
      final width = fields[1];
      final height = fields[2].abs();
      if (width <= 0 || height <= 0 || width > 512 || height > 512) return null;

      fields[0] = 40;
      fields[1] = width;
      fields[2] = -height; // top-down rows
      (header + 12).cast<Uint16>().value = 1;
      (header + 14).cast<Uint16>().value = 32;
      fields[4] = 0; // BI_RGB
      final length = width * height * 4;
      bits = calloc<Uint8>(length);
      if (_getDIBits(dc, color, 0, height, bits, header, 0) == 0) return null;

      final bytes = Uint8List.fromList(bits.asTypedList(length));
      _premultiply(bytes);
      return IconPixels(bytes, width, height);
    } finally {
      if (bits != null) calloc.free(bits);
      calloc.free(header);
      _releaseDC(0, dc);
      if (color != 0) _deleteObject(color);
      if (mask != 0) _deleteObject(mask);
    }
  }

  static void _premultiply(Uint8List bgra) {
    var anyAlpha = false;
    for (var i = 3; i < bgra.length; i += 4) {
      if (bgra[i] != 0) {
        anyAlpha = true;
        break;
      }
    }
    for (var i = 0; i < bgra.length; i += 4) {
      // Icons older than Windows XP carry no alpha channel at all.
      if (!anyAlpha) {
        bgra[i + 3] = 255;
        continue;
      }
      final a = bgra[i + 3];
      if (a == 255) continue;
      bgra[i] = bgra[i] * a ~/ 255;
      bgra[i + 1] = bgra[i + 1] * a ~/ 255;
      bgra[i + 2] = bgra[i + 2] * a ~/ 255;
    }
  }
}
