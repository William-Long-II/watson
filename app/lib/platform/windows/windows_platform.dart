import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../apps/apps_source.dart';
import '../platform.dart';
import 'win32.dart';

/// The bar window owned by `windows/runner/flutter_window.cpp`.
class WindowsBarWindow implements BarWindow {
  WindowsBarWindow() {
    _channel.setMethodCallHandler(_onCall);
  }

  static const _channel = MethodChannel('watson/window');
  final _events = StreamController<BarWindowEvent>.broadcast();

  @override
  Stream<BarWindowEvent> get events => _events.stream;

  Future<void> _onCall(MethodCall call) async {
    switch (call.method) {
      case 'shown':
        final args = (call.arguments as Map).cast<String, Object?>();
        _events.add(
          BarShown(
            nativeMs: args['nativeMs']! as double,
            tookFocus: args['foreground']! as bool,
          ),
        );
      case 'blur':
        _events.add(const BarBlurred());
      case 'hotkey':
        _events.add(const BarHotkeyWhileOpen());
      case 'settings':
        _events.add(const SettingsRequested());
      case 'clipboard':
        _events.add(ClipboardCopied(call.arguments as String));
      case 'clipboardFiles':
        _events.add(
          ClipboardFilesCopied((call.arguments as List).cast<String>()),
        );
      case 'clipboardImage':
        final image = await _clipboardImage(call.arguments as Map);
        if (image != null) _events.add(image);
    }
  }

  @override
  Future<bool> setHotkey(Hotkey? hotkey) async {
    // Key 0 gives up the current hotkey and takes no other.
    final ok = await _channel.invokeMethod<bool>('setHotkey', {
      'modifiers': hotkey == null ? 0 : _modifiers(hotkey),
      'key': hotkey == null ? 0 : _virtualKey(hotkey.key),
    });
    return ok ?? false;
  }

  /// Win32 `MOD_ALT`, `MOD_CONTROL` and `MOD_SHIFT`.
  static int _modifiers(Hotkey hotkey) =>
      (hotkey.alt ? 0x1 : 0) |
      (hotkey.ctrl ? 0x2 : 0) |
      (hotkey.shift ? 0x4 : 0);

  /// The Win32 virtual-key code. Letters and digits are their own
  /// character codes; F1 is 0x70.
  static int _virtualKey(String key) {
    if (key == 'Space') return 0x20;
    if (key.length == 1) return key.codeUnitAt(0);
    return 0x6F + int.parse(key.substring(1));
  }

  @override
  Future<void> hide() async {
    // The window keeps showing its last frame while hidden, so draw the
    // cleared bar first or the next show opens on the old query.
    await WidgetsBinding.instance.endOfFrame;
    await _channel.invokeMethod<void>('hide');
  }

  @override
  Future<void> setBorderColor(int rgb) =>
      _channel.invokeMethod<void>('setBorderColor', rgb);

  @override
  Future<void> startDrag() => _channel.invokeMethod<void>('startDrag');

  @override
  Future<void> setClipboardKinds({
    required bool text,
    required bool images,
    required bool files,
  }) => _channel.invokeMethod<void>('setClipboardKinds', {
    'text': text,
    'images': images,
    'files': files,
  });

  @override
  Future<void> paste() async {
    // The window getting the keyboard back needs a moment to take it,
    // or the keys arrive while nothing has focus and are dropped.
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await _channel.invokeMethod<void>('paste');
  }

  @override
  Future<void> quit() => _channel.invokeMethod<void>('quit');
}

/// The `Run` registry entry, which the runner reads and writes.
class WindowsSignInLaunch implements SignInLaunch {
  static const _channel = MethodChannel('watson/window');

  @override
  Future<bool> isEnabled() async =>
      await _channel.invokeMethod<bool>('getStartAtSignIn') ?? false;

  @override
  Future<void> setEnabled(bool enabled) =>
      _channel.invokeMethod<void>('setStartAtSignIn', enabled);
}

/// Text goes through Flutter's own clipboard channel, which needs no
/// plugin; pictures and files through the runner.
class SystemClipboard implements TextClipboard {
  static const _channel = MethodChannel('watson/window');

  @override
  Future<void> copy(String text) =>
      Clipboard.setData(ClipboardData(text: text));

  @override
  Future<String?> read() async =>
      (await Clipboard.getData(Clipboard.kTextPlain))?.text;

  @override
  Future<void> copyImage(String pngPath) async {
    final png = await File(pngPath).readAsBytes();
    final image = await _decodeImage(png);
    final rgba = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    final width = image.width;
    final height = image.height;
    image.dispose();
    if (rgba == null) return;
    // Both forms: every app reads the bitmap, and those that read the
    // PNG keep its transparency.
    await _channel.invokeMethod<void>('copyImage', {
      'dib': _dibFromRgba(rgba.buffer.asUint8List(), width, height),
      'png': png,
    });
  }

  @override
  Future<void> copyFiles(List<String> paths) =>
      _channel.invokeMethod<void>('copyFiles', paths);
}

Future<ui.Image> _decodeImage(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

/// The picture the runner found on the clipboard, as a PNG. It sends
/// the PNG an app offered, or failing that a device-independent bitmap.
Future<ClipboardImageCopied?> _clipboardImage(
  Map<Object?, Object?> found,
) async {
  try {
    final png = found['png'];
    if (png is Uint8List) {
      // The size is in the header chunk every PNG starts with.
      if (png.length < 24) return null;
      final header = ByteData.sublistView(png);
      return ClipboardImageCopied(
        png,
        header.getUint32(16),
        header.getUint32(20),
      );
    }
    final dib = found['dib'];
    if (dib is! Uint8List || dib.length < 40) return null;
    final image = await _decodeImage(_bmpFromDib(dib));
    final encoded = await image.toByteData(format: ui.ImageByteFormat.png);
    final copied = encoded == null
        ? null
        : ClipboardImageCopied(
            encoded.buffer.asUint8List(),
            image.width,
            image.height,
          );
    image.dispose();
    return copied;
  } on Exception {
    // Not a picture this build can read; it is simply not remembered.
    return null;
  }
}

/// A .bmp file is a bitmap from the clipboard after a 14-byte header
/// that says where its pixels start.
Uint8List _bmpFromDib(Uint8List dib) {
  final info = ByteData.sublistView(dib);
  final headerSize = info.getUint32(0, Endian.little);
  final bitCount = info.getUint16(14, Endian.little);
  final compression = info.getUint32(16, Endian.little);
  var colors = info.getUint32(32, Endian.little);
  if (colors == 0 && bitCount <= 8) colors = 1 << bitCount;
  // The original 40-byte header keeps its colour masks after it.
  final masks = headerSize != 40
      ? 0
      : switch (compression) {
          3 => 12,
          6 => 16,
          _ => 0,
        };
  final file = Uint8List(14 + dib.length);
  ByteData.sublistView(file)
    ..setUint8(0, 0x42)
    ..setUint8(1, 0x4D)
    ..setUint32(2, file.length, Endian.little)
    ..setUint32(10, 14 + headerSize + masks + colors * 4, Endian.little);
  file.setRange(14, file.length, dib);
  return file;
}

/// A 32-bit bitmap for the clipboard from straight RGBA pixels, on
/// white where the picture was see-through, as bitmaps there are read
/// without transparency.
Uint8List _dibFromRgba(Uint8List rgba, int width, int height) {
  final dib = Uint8List(40 + width * height * 4);
  ByteData.sublistView(dib)
    ..setUint32(0, 40, Endian.little)
    ..setInt32(4, width, Endian.little)
    ..setInt32(8, height, Endian.little)
    ..setUint16(12, 1, Endian.little)
    ..setUint16(14, 32, Endian.little)
    ..setUint32(20, width * height * 4, Endian.little);
  for (var y = 0; y < height; y++) {
    // Rows run bottom to top in a bitmap.
    var from = y * width * 4;
    var to = 40 + (height - 1 - y) * width * 4;
    for (var x = 0; x < width; x++, from += 4, to += 4) {
      final alpha = rgba[from + 3];
      final white = 255 - alpha;
      dib[to] = (rgba[from + 2] * alpha) ~/ 255 + white;
      dib[to + 1] = (rgba[from + 1] * alpha) ~/ 255 + white;
      dib[to + 2] = (rgba[from] * alpha) ~/ 255 + white;
      dib[to + 3] = 255;
    }
  }
  return dib;
}

/// Runs the Inno Setup installer of a newer Watson without its
/// pages. It closes this copy if it is still open, and opens the
/// new one when it is done.
class WindowsUpdateInstaller implements UpdateInstaller {
  @override
  Future<void> install(String path) async {
    try {
      await Process.start(path, const [
        '/SILENT',
        '/SUPPRESSMSGBOXES',
        '/NORESTART',
      ], mode: ProcessStartMode.detached);
    } on ProcessException catch (error) {
      throw UpdateFailure(
        'The installer could not be started: ${error.message}',
      );
    }
  }
}

class WindowsOpener implements Opener {
  @override
  bool open(String path) => shellOpen(path);

  @override
  void reveal(String path) {
    unawaited(Process.start('explorer.exe', ['/select,', path]));
  }
}

/// The runner lists the windows; it reads tabs the way a screen reader
/// does, through UI Automation.
class WindowsWindowSwitcher implements WindowSwitcher {
  static const _channel = MethodChannel('watson/window');

  @override
  Future<List<OpenWindow>> windows() async {
    final found = await _channel.invokeListMethod<Map>('listWindows');
    return [
      for (final window in found ?? const <Map>[])
        OpenWindow(
          id: window['id'] as int,
          title: window['title'] as String,
          program: window['program'] as String,
          path: window['path'] as String,
        ),
    ];
  }

  @override
  Future<List<BrowserTab>> tabs(List<OpenWindow> browsers) async {
    final byId = {for (final window in browsers) window.id: window};
    final found = await _channel.invokeListMethod<Map>(
      'listTabs',
      byId.keys.toList(),
    );
    return [
      for (final entry in found ?? const <Map>[])
        if (byId[entry['window']] case final window?)
          for (final (index, title) in (entry['titles'] as List).indexed)
            // A tab with no name cannot be found by one.
            if ((title as String).isNotEmpty)
              BrowserTab(window: window, index: index, title: tabTitle(title)),
    ];
  }

  static final _memory = RegExp(r' - Memory usage - [\d.,]+ ?[KMG]B$');

  /// [name] without what Chrome and Edge add after a tab's title for
  /// screen readers.
  static String tabTitle(String name) => name.replaceFirst(_memory, '');

  @override
  Future<void> focus(int windowId) =>
      _channel.invokeMethod<void>('focusWindow', windowId);

  @override
  Future<void> focusTab(BrowserTab tab) async {
    await _channel.invokeMethod<bool>('selectTab', {
      'window': tab.window.id,
      'index': tab.index,
      'title': tab.title,
    });
    await focus(tab.window.id);
  }
}

/// The runner shows the dialog, as it owns the window it belongs to.
class WindowsFolderPicker implements FolderPicker {
  static const _channel = MethodChannel('watson/window');

  @override
  Future<String?> pick() => _channel.invokeMethod<String>('pickFolder');
}

UserFolders windowsUserFolders() => UserFolders(
  home: Platform.environment['USERPROFILE'] ?? '',
  usual: [
    ?knownFolder(folderDesktop),
    ?knownFolder(folderDocuments),
    ?knownFolder(folderDownloads),
  ],
);

class WindowsIconSource implements IconSource {
  @override
  Future<List<IconPixels?>> load(List<String> paths) {
    return Isolate.run(() => _readIcons(paths));
  }
}

/// Runs in one go, with no awaits, so every shell call stays on the
/// thread that initialised COM.
List<IconPixels?> _readIcons(List<String> paths) {
  final reader = ShellIconReader();
  return [for (final path in paths) reader.read(path)];
}

/// Start Menu shortcuts, for this user and for all users, and the
/// packaged apps that have no shortcut, such as those from the Store.
class WindowsAppCatalog implements AppCatalog {
  @override
  Future<List<AppEntry>> scan() => Isolate.run(_scanApps);
}

/// Runs in one go, with no awaits, so every shell call stays on the
/// thread that initialised COM.
List<AppEntry> _scanApps() {
  final env = Platform.environment;
  final roots = [
    '${env['ProgramData']}\\Microsoft\\Windows\\Start Menu\\Programs',
    '${env['APPDATA']}\\Microsoft\\Windows\\Start Menu\\Programs',
  ];
  final byName = <String, AppEntry>{};
  for (final root in roots) {
    final dir = Directory(root);
    if (!dir.existsSync()) continue;
    try {
      for (final entity in dir.listSync(recursive: true, followLinks: false)) {
        if (entity is! File) continue;
        final path = entity.path;
        if (!path.toLowerCase().endsWith('.lnk')) continue;
        final slash = path.lastIndexOf('\\');
        final file = path.substring(slash + 1);
        final name = file.substring(0, file.length - 4);
        if (name.toLowerCase().contains('uninstall')) continue;
        // "Accessories\System Tools" reads "Accessories › System Tools".
        final folder = slash > root.length
            ? path.substring(root.length + 1, slash).replaceAll('\\', ' › ')
            : null;
        byName.putIfAbsent(
          name.toLowerCase(),
          () => AppEntry(name: name, path: path, folder: folder),
        );
      }
    } on FileSystemException {
      // A folder this user cannot read; the rest still index.
    }
  }
  // A packaged app that also has a shortcut keeps the shortcut, which
  // says where in the Start Menu it sits.
  for (final app in packagedApps()) {
    byName.putIfAbsent(
      app.name.toLowerCase(),
      () => AppEntry(name: app.name, path: app.path),
    );
  }
  return byName.values.toList();
}

/// Where this user's Watson data is kept. The Tauri app keeps its own
/// in a `Watson` folder beside this, so the two never share a file.
Directory watsonDataDirectory() {
  return Directory('${Platform.environment['APPDATA']}\\Watson\\next');
}
