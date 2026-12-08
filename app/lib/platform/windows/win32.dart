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
final _powrprof = DynamicLibrary.open('powrprof.dll');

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
final _shObjectProperties = _shell32
    .lookupFunction<
      Int32 Function(IntPtr, Uint32, Pointer<Utf16>, Pointer<Utf16>),
      int Function(int, int, Pointer<Utf16>, Pointer<Utf16>)
    >('SHObjectProperties');
final _shOpenWithDialog = _shell32
    .lookupFunction<
      Int32 Function(IntPtr, Pointer<Uint8>),
      int Function(int, Pointer<Uint8>)
    >('SHOpenWithDialog');
final _shFileOperation = _shell32
    .lookupFunction<
      Int32 Function(Pointer<Uint8>),
      int Function(Pointer<Uint8>)
    >('SHFileOperationW');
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

final _coCreateInstance = _ole32
    .lookupFunction<
      Int32 Function(
        Pointer<Uint8>,
        Pointer<Void>,
        Uint32,
        Pointer<Uint8>,
        Pointer<Pointer<IntPtr>>,
      ),
      int Function(
        Pointer<Uint8>,
        Pointer<Void>,
        int,
        Pointer<Uint8>,
        Pointer<Pointer<IntPtr>>,
      )
    >('CoCreateInstance');
final _coTaskMemFree = _ole32
    .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
      'CoTaskMemFree',
    );
final _shCreateItemFromParsingName = _shell32
    .lookupFunction<
      Int32 Function(
        Pointer<Utf16>,
        Pointer<Void>,
        Pointer<Uint8>,
        Pointer<Pointer<IntPtr>>,
      ),
      int Function(
        Pointer<Utf16>,
        Pointer<Void>,
        Pointer<Uint8>,
        Pointer<Pointer<IntPtr>>,
      )
    >('SHCreateItemFromParsingName');

final _shGetKnownFolderPath = _shell32
    .lookupFunction<
      Int32 Function(Pointer<Uint8>, Uint32, IntPtr, Pointer<Pointer<Utf16>>),
      int Function(Pointer<Uint8>, int, int, Pointer<Pointer<Utf16>>)
    >('SHGetKnownFolderPath');

const folderDesktop = 'B4BFCC3A-DB2C-424C-B029-7FE99A87C641';
const folderDocuments = 'FDD39AD0-238F-46AF-ADB4-6C85480369C7';
const folderDownloads = '374DE290-123F-4565-9164-39C4925E467B';

/// Where the folder with known-folder [id] is for this user, which
/// need not be under the profile: OneDrive moves Desktop and Documents.
String? knownFolder(String id) {
  final guid = _guid(id);
  final out = calloc<Pointer<Utf16>>();
  final hr = _shGetKnownFolderPath(guid, 0, 0, out);
  final path = hr == 0 ? out.value.toDartString() : null;
  _coTaskMemFree(out.value.cast());
  calloc.free(guid);
  calloc.free(out);
  return path;
}

/// A GUID such as `43826D1E-E718-42EE-BC55-A1E261C37BFE` in the byte
/// order COM expects. The caller frees it.
Pointer<Uint8> _guid(String text) {
  final hex = text.replaceAll('-', '');
  int byte(int i) => int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  // The first three fields are little-endian; the rest is in order.
  const order = [3, 2, 1, 0, 5, 4, 7, 6, 8, 9, 10, 11, 12, 13, 14, 15];
  final guid = calloc<Uint8>(16);
  for (var i = 0; i < 16; i++) {
    guid[i] = byte(order[i]);
  }
  return guid;
}

const _iidShellItem = '43826D1E-E718-42EE-BC55-A1E261C37BFE';
const _iidEnumShellItems = '70629033-E363-4A28-A567-0DB78006E6D7';
const _bhidEnumItems = '94F60519-2850-4924-AA5A-D15E84868039';
const _iidShellItemImageFactory = 'BCC18B79-BA16-442F-80C4-8A59C30C463B';
const _iidShellLink = '000214F9-0000-0000-C000-000000000046';
const _clsidShellLink = '00021401-0000-0000-C000-000000000046';
const _iidPersistFile = '0000010B-0000-0000-C000-000000000046';

/// The address of method [slot] in a COM object's vtable.
int _slot(Pointer<IntPtr> object, int slot) =>
    Pointer<IntPtr>.fromAddress(object.value)[slot];

void _release(Pointer<IntPtr> object) {
  Pointer<NativeFunction<Uint32 Function(Pointer<IntPtr>)>>.fromAddress(
    _slot(object, 2),
  ).asFunction<int Function(Pointer<IntPtr>)>()(object);
}

/// The shell item [path] names, asked for as interface [iid]; null when
/// there is no such item.
Pointer<IntPtr>? _shellItem(String path, String iid) {
  final name = path.toNativeUtf16();
  final riid = _guid(iid);
  final out = calloc<Pointer<IntPtr>>();
  final hr = _shCreateItemFromParsingName(name, nullptr, riid, out);
  final item = out.value;
  calloc.free(name);
  calloc.free(riid);
  calloc.free(out);
  return hr == 0 && item != nullptr ? item : null;
}

/// An app installed as a package, which is how Store apps arrive.
typedef PackagedApp = ({String name, String path});

/// Lists the packaged apps in the shell's Applications folder. Each
/// [PackagedApp.path] opens with [shellOpen] and has an icon.
///
/// The folder also lists every Start Menu shortcut; those are left to
/// the Start Menu scan, which knows their folders.
List<PackagedApp> packagedApps() {
  _coInitializeEx(nullptr, 2 /* COINIT_APARTMENTTHREADED */);
  final folder = _shellItem('shell:AppsFolder', _iidShellItem);
  if (folder == null) return const [];

  final apps = <PackagedApp>[];
  final handler = _guid(_bhidEnumItems);
  final riid = _guid(_iidEnumShellItems);
  final enumOut = calloc<Pointer<IntPtr>>();
  final itemOut = calloc<Pointer<IntPtr>>();
  final fetched = calloc<Uint32>();
  try {
    // IShellItem::BindToHandler is slot 3.
    final bind =
        Pointer<
              NativeFunction<
                Int32 Function(
                  Pointer<IntPtr>,
                  Pointer<Void>,
                  Pointer<Uint8>,
                  Pointer<Uint8>,
                  Pointer<Pointer<IntPtr>>,
                )
              >
            >.fromAddress(_slot(folder, 3))
            .asFunction<
              int Function(
                Pointer<IntPtr>,
                Pointer<Void>,
                Pointer<Uint8>,
                Pointer<Uint8>,
                Pointer<Pointer<IntPtr>>,
              )
            >();
    if (bind(folder, nullptr, handler, riid, enumOut) != 0) return apps;
    final items = enumOut.value;
    // IEnumShellItems::Next is slot 3.
    final next =
        Pointer<
              NativeFunction<
                Int32 Function(
                  Pointer<IntPtr>,
                  Uint32,
                  Pointer<Pointer<IntPtr>>,
                  Pointer<Uint32>,
                )
              >
            >.fromAddress(_slot(items, 3))
            .asFunction<
              int Function(
                Pointer<IntPtr>,
                int,
                Pointer<Pointer<IntPtr>>,
                Pointer<Uint32>,
              )
            >();
    while (next(items, 1, itemOut, fetched) == 0 && fetched.value == 1) {
      final item = itemOut.value;
      final name = _displayName(item, 0 /* SIGDN_NORMALDISPLAY */);
      final id = _displayName(
        item,
        0x80018001 /* SIGDN_PARENTRELATIVEPARSING */,
      );
      _release(item);
      // A packaged app's id is "PackageFamily!App". A name that is
      // still a resource reference never resolved to real words.
      if (name == null || id == null || !id.contains('!')) continue;
      if (name.isEmpty || name.startsWith('ms-resource:')) continue;
      apps.add((name: name, path: '$appsFolderPrefix$id'));
    }
    _release(items);
  } finally {
    _release(folder);
    calloc.free(handler);
    calloc.free(riid);
    calloc.free(enumOut);
    calloc.free(itemOut);
    calloc.free(fetched);
  }
  return apps;
}

/// What a path to an item of the Applications folder starts with.
const appsFolderPrefix = 'shell:AppsFolder\\';

/// IShellItem::GetDisplayName, slot 5.
String? _displayName(Pointer<IntPtr> item, int form) {
  final out = calloc<Pointer<Utf16>>();
  final hr =
      Pointer<
            NativeFunction<
              Int32 Function(Pointer<IntPtr>, Uint32, Pointer<Pointer<Utf16>>)
            >
          >.fromAddress(_slot(item, 5))
          .asFunction<
            int Function(Pointer<IntPtr>, int, Pointer<Pointer<Utf16>>)
          >()(item, form, out);
  final text = out.value;
  calloc.free(out);
  if (hr != 0 || text == nullptr) return null;
  final name = text.toDartString();
  _coTaskMemFree(text.cast());
  return name;
}

typedef _GetIconNative = Int32 Function(
  Pointer<IntPtr>,
  Int32,
  Uint32,
  Pointer<IntPtr>,
);
typedef _GetIconDart = int Function(Pointer<IntPtr>, int, int, Pointer<IntPtr>);

/// Opens [path] the way double-clicking it in File Explorer would, or
/// with another of its shell verbs, such as `runas`.
bool shellOpen(String path, {String verb = 'open'}) {
  final verbText = verb.toNativeUtf16();
  final file = path.toNativeUtf16();
  final result = _shellExecute(0, verbText, file, nullptr, nullptr, 1);
  calloc.free(verbText);
  calloc.free(file);
  return result > 32;
}

/// The file the shortcut at [lnk] points to; null when it points to
/// none, as an installer's own shortcuts may not.
String? shortcutTarget(String lnk) {
  _coInitializeEx(nullptr, 2 /* COINIT_APARTMENTTHREADED */);
  final clsid = _guid(_clsidShellLink);
  final iidLink = _guid(_iidShellLink);
  final iidFile = _guid(_iidPersistFile);
  final out = calloc<Pointer<IntPtr>>();
  final path = lnk.toNativeUtf16();
  const size = 1024;
  final buffer = calloc<Uint16>(size);
  Pointer<IntPtr>? link;
  Pointer<IntPtr>? file;
  try {
    if (_coCreateInstance(clsid, nullptr, 1 /* INPROC */, iidLink, out) != 0) {
      return null;
    }
    link = out.value;
    // IUnknown::QueryInterface is slot 0.
    final ask =
        Pointer<
              NativeFunction<
                Int32 Function(
                  Pointer<IntPtr>,
                  Pointer<Uint8>,
                  Pointer<Pointer<IntPtr>>,
                )
              >
            >.fromAddress(_slot(link, 0))
            .asFunction<
              int Function(
                Pointer<IntPtr>,
                Pointer<Uint8>,
                Pointer<Pointer<IntPtr>>,
              )
            >();
    if (ask(link, iidFile, out) != 0) return null;
    file = out.value;
    // IPersistFile::Load is slot 5.
    final load =
        Pointer<
              NativeFunction<
                Int32 Function(Pointer<IntPtr>, Pointer<Utf16>, Uint32)
              >
            >.fromAddress(_slot(file, 5))
            .asFunction<int Function(Pointer<IntPtr>, Pointer<Utf16>, int)>();
    if (load(file, path, 0 /* STGM_READ */) != 0) return null;
    // IShellLinkW::GetPath is slot 3.
    final getPath =
        Pointer<
              NativeFunction<
                Int32 Function(
                  Pointer<IntPtr>,
                  Pointer<Uint16>,
                  Int32,
                  Pointer<Void>,
                  Uint32,
                )
              >
            >.fromAddress(_slot(link, 3))
            .asFunction<
              int Function(
                Pointer<IntPtr>,
                Pointer<Uint16>,
                int,
                Pointer<Void>,
                int,
              )
            >();
    if (getPath(link, buffer, size, nullptr, 0) != 0) return null;
    final target = buffer.cast<Utf16>().toDartString();
    return target.isEmpty ? null : target;
  } finally {
    if (file != null) _release(file);
    if (link != null) _release(link);
    calloc.free(clsid);
    calloc.free(iidLink);
    calloc.free(iidFile);
    calloc.free(out);
    calloc.free(path);
    calloc.free(buffer);
  }
}

/// Shows File Explorer's Properties for [path], on a thread of the
/// shell's own, and returns.
bool shellProperties(String path) {
  _coInitializeEx(nullptr, 2 /* COINIT_APARTMENTTHREADED */);
  final file = path.toNativeUtf16();
  final shown = _shObjectProperties(0, 2 /* SHOP_FILEPATH */, file, nullptr);
  calloc.free(file);
  return shown != 0;
}

/// Asks which app should open [path], then opens it with that app.
/// Waits for the answer, so run it away from the window's thread.
void shellOpenWith(String path) {
  _coInitializeEx(nullptr, 2 /* COINIT_APARTMENTTHREADED */);
  final file = path.toNativeUtf16();
  // OPENASINFO: the file, no class, then the flags.
  final info = calloc<Uint8>(24);
  info.cast<IntPtr>().value = file.address;
  // OAIF_ALLOW_REGISTRATION and OAIF_EXEC: offer "always use this
  // app", unticked, and open the file with the one chosen.
  (info + 16).cast<Uint32>().value = 0x1 | 0x4;
  _shOpenWithDialog(0, info);
  calloc.free(info);
  calloc.free(file);
}

/// Moves [path] to the Recycle Bin, warning first if it is too big
/// for the bin and would be deleted for good, and saying so if it
/// cannot be moved. Takes as long as the move does, so run it away
/// from the window's thread.
bool recycle(String path) {
  // Two nulls end the list of paths; toNativeUtf16 adds the second.
  final from = (path + String.fromCharCode(0)).toNativeUtf16();
  // SHFILEOPSTRUCTW as laid out for 64 bits.
  final op = calloc<Uint8>(56);
  (op + 8).cast<Uint32>().value = 3; // FO_DELETE
  (op + 16).cast<IntPtr>().value = from.address;
  // FOF_SILENT, FOF_NOCONFIRMATION, FOF_ALLOWUNDO and
  // FOF_WANTNUKEWARNING: the action list has already asked.
  (op + 32).cast<Uint16>().value = 0x4 | 0x10 | 0x40 | 0x4000;
  final failed = _shFileOperation(op);
  final aborted = (op + 36).cast<Int32>().value;
  calloc.free(op);
  calloc.free(from);
  return failed == 0 && aborted == 0;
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
    // Packaged apps are not files, so the image list cannot find them.
    if (path.startsWith(appsFolderPrefix)) return _itemImage(path);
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

  /// The 48 px picture the shell draws for the item at [path].
  IconPixels? _itemImage(String path) {
    final factory = _shellItem(path, _iidShellItemImageFactory);
    if (factory == null) return null;
    final out = calloc<IntPtr>();
    // IShellItemImageFactory::GetImage is slot 3. Its SIZE argument is
    // passed by value, which on x64 is one 64-bit integer: cx, then cy.
    final hr =
        Pointer<
              NativeFunction<
                Int32 Function(Pointer<IntPtr>, Int64, Int32, Pointer<IntPtr>)
              >
            >.fromAddress(_slot(factory, 3))
            .asFunction<
              int Function(Pointer<IntPtr>, int, int, Pointer<IntPtr>)
            >()(factory, 48 | (48 << 32), 0, out);
    final bitmap = out.value;
    calloc.free(out);
    _release(factory);
    if (hr != 0 || bitmap == 0) return null;
    // Unlike an icon's colour bitmap, this one is already premultiplied.
    return _bitmapPixels(bitmap, premultiplied: true);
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
    if (mask != 0) _deleteObject(mask);
    if (color == 0) return null;
    return _bitmapPixels(color, premultiplied: false);
  }

  /// Copies [bitmap] out as top-down BGRA and deletes it.
  IconPixels? _bitmapPixels(int bitmap, {required bool premultiplied}) {
    final color = bitmap;
    final dc = _getDC(0);
    final header = calloc<Uint8>(40 + 12);
    Pointer<Uint8>? bits;
    try {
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
      if (!premultiplied) _premultiply(bytes);
      return IconPixels(bytes, width, height);
    } finally {
      if (bits != null) calloc.free(bits);
      calloc.free(header);
      _releaseDC(0, dc);
      _deleteObject(color);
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

final _lockWorkStation = _user32
    .lookupFunction<Int32 Function(), int Function()>('LockWorkStation');
final _setSuspendState = _powrprof
    .lookupFunction<
      Uint8 Function(Uint8, Uint8, Uint8),
      int Function(int, int, int)
    >('SetSuspendState');
final _shEmptyRecycleBin = _shell32
    .lookupFunction<
      Int32 Function(IntPtr, Pointer<Utf16>, Uint32),
      int Function(int, Pointer<Utf16>, int)
    >('SHEmptyRecycleBinW');

/// Locks the screen, as Windows+L does.
void lockScreen() => _lockWorkStation();

/// Sleeps, and returns on waking. Where hibernation is turned on,
/// Windows hibernates instead.
void suspend() => _setSuspendState(0, 0, 0);

/// Empties the Recycle Bin of every drive, asking nothing: the bar
/// has asked already.
void emptyRecycleBin() {
  // No question, no progress window and no sound: the bar has gone.
  const quietly = 0x1 | 0x2 | 0x4;
  _shEmptyRecycleBin(0, nullptr, quietly);
}
