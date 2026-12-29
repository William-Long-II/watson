import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../scenes/scene.dart';
import 'platform.dart';

/// What the runner registers a hotkey by: the OS's own numbers for
/// its modifiers and its key.
typedef HotkeyCodes = ({int modifiers, int key}) Function(Hotkey hotkey);

/// The bar window, which each OS's runner owns and this talks to over
/// a channel: `windows/runner/flutter_window.cpp`,
/// `macos/Runner/MainFlutterWindow.swift`, `linux/runner/my_application.cc`.
class ChannelBarWindow implements BarWindow {
  ChannelBarWindow({required this.hotkeyCodes}) {
    _channel.setMethodCallHandler(_onCall);
  }

  final HotkeyCodes hotkeyCodes;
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
      case 'sleeping':
        _events.add(const ComputerSleeping());
      case 'woke':
        _events.add(const ComputerWoke());
      case 'locked':
        _events.add(const ScreenLocked());
      case 'unlocked':
        _events.add(const ScreenUnlocked());
      case 'clockChanged':
        _events.add(const ClockChanged());
      case 'screensChanged':
        _events.add(const ScreensChanged());
      case 'screensAsleep':
        _events.add(const ScreensAsleep());
      case 'screensAwake':
        _events.add(const ScreensAwake());
      case 'notificationClicked':
        if (call.arguments case final String tag) {
          _events.add(NotificationClicked(tag));
        }
      // Each runner sends a map: what was copied, and the app it was
      // copied in as `app`, with the Mac's bundle identifier as `appId`.
      case 'clipboard':
        final args = call.arguments as Map;
        _events.add(
          ClipboardCopied(
            args['text'] as String,
            app: _app(args),
            appId: _appId(args),
          ),
        );
      case 'clipboardFiles':
        final args = call.arguments as Map;
        _events.add(
          ClipboardFilesCopied(
            (args['paths'] as List).cast<String>(),
            app: _app(args),
            appId: _appId(args),
          ),
        );
      case 'clipboardImage':
        final image = await _clipboardImage(call.arguments as Map);
        if (image != null) _events.add(image);
    }
  }

  @override
  Future<bool> setHotkey(Hotkey? hotkey) async {
    // Key 0 gives up the current hotkey and takes no other.
    final codes = hotkey == null ? null : hotkeyCodes(hotkey);
    final ok = await _channel.invokeMethod<bool>('setHotkey', {
      'modifiers': codes?.modifiers ?? 0,
      'key': codes?.key ?? 0,
      'held': hotkey != null,
    });
    return ok ?? false;
  }

  @override
  Future<void> show() => _channel.invokeMethod<void>('show');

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

  @override
  Future<void> restart({required bool show}) async {
    try {
      await _channel.invokeMethod<void>('restart', show);
    } on MissingPluginException {
      // Only the Windows runner can.
    }
  }
}

/// The runner tells of the session and shows notifications: Windows as
/// a balloon on the notification-area icon, macOS through its
/// notification centre, Linux through the desktop's notifications.
class ChannelDesktop implements Desktop {
  static const _channel = MethodChannel('watson/window');

  @override
  Future<bool> isLocked() async {
    try {
      return await _channel.invokeMethod<bool>('isLocked') ?? false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<void> notify(String title, String body, {required String tag}) =>
      _channel.invokeMethod<void>('notify', {
        'title': title,
        'body': body,
        'tag': tag,
      });

  @override
  Future<bool> notificationsAllowed() async =>
      !Platform.isMacOS ||
      (await _channel.invokeMethod<bool>('notificationsAllowed') ?? false);

  @override
  Future<bool> allowNotifications() async =>
      !Platform.isMacOS ||
      (await _channel.invokeMethod<bool>('allowNotifications') ?? false);

  @override
  Future<List<Screen>> screens() async {
    final found = await _channel.invokeMethod<List<Object?>>('screens');
    return [for (final each in found ?? const []) ?Screen.fromNative(each)];
  }
}

/// Whether the OS starts Watson at sign-in, which the runner reads and
/// writes.
/// Who signed the file at [path], as Windows names them; null when it
/// is unsigned or Windows does not trust the signature. Windows only.
Future<String?> windowsSignerOf(String path) =>
    const MethodChannel('watson/window').invokeMethod<String>('signerOf', path);

class ChannelSignInLaunch implements SignInLaunch {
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
  Future<void> copy(String text, {bool concealed = false}) {
    // Linux has no such mark that clipboard tools agree on, and Watson's
    // own history already skips what Watson copied there.
    if (concealed && (Platform.isWindows || Platform.isMacOS)) {
      return _channel.invokeMethod<void>('copyConcealed', text);
    }
    return Clipboard.setData(ClipboardData(text: text));
  }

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

String _app(Map<Object?, Object?> args) => _text(args['app']);

String _appId(Map<Object?, Object?> args) => _text(args['appId']);

String _text(Object? value) => value is String ? value : '';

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
        app: _app(found),
        appId: _appId(found),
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
            app: _app(found),
            appId: _appId(found),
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

/// The runner lists the windows and reads the tabs of browsers.
class ChannelWindowSwitcher implements WindowSwitcher {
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
          isApp: window['isApp'] == true,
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
  Future<void> change(int? windowId, WindowChange change) =>
      _channel.invokeMethod<void>('changeWindow', {
        'window': ?windowId,
        'change': change.name,
      });

  @override
  Future<void> place(int windowId, ScenePart part, int screen) =>
      _channel.invokeMethod<void>('placeWindow', {
        'window': windowId,
        'part': part.name,
        'screen': screen,
      });

  @override
  Future<List<String>> whatOpens(String target) async {
    // Linux answers a list; Windows and macOS the one program file.
    final found = await _channel.invokeMethod<Object>('whatOpens', target);
    return [
      for (final program in found is List ? found : [found])
        if (program is String && program.isNotEmpty) program,
    ];
  }

  @override
  Future<bool> mayPlace() async =>
      !Platform.isMacOS ||
      (await _channel.invokeMethod<bool>('mayPlaceWindows') ?? false);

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
class ChannelFolderPicker implements FolderPicker {
  static const _channel = MethodChannel('watson/window');

  @override
  Future<String?> pick() => _channel.invokeMethod<String>('pickFolder');

  @override
  Future<String?> pickFile() => _channel.invokeMethod<String>('pickFile');
}

/// The runner asks the desktop for each icon and draws it, on macOS
/// and Linux.
class ChannelIconSource implements IconSource {
  static const _channel = MethodChannel('watson/window');

  @override
  Future<List<IconPixels?>> load(List<String> paths) async {
    if (paths.isEmpty) return const [];
    final found = await _channel.invokeListMethod<Object?>('loadIcons', paths);
    return [
      for (final (index, _) in paths.indexed)
        switch (found != null && index < found.length ? found[index] : null) {
          {
            'bytes': final Uint8List bytes,
            'width': final int width,
            'height': final int height,
          } =>
            IconPixels(bytes, width, height),
          _ => null,
        },
    ];
  }
}

/// What the runner itself answers of [SystemControl] on Windows and the
/// Mac: the screen's brightness and where sound plays, and on Windows
/// the volume and dark mode too.
class ChannelSystemSettings {
  const ChannelSystemSettings();

  static const _channel = MethodChannel('watson/window');

  /// The runner's answer to [method], from 0 to 100; null if it could
  /// not tell.
  Future<int?> percent(String method) async {
    try {
      return (await _channel.invokeMethod<int>(method))?.clamp(0, 100);
    } on PlatformException {
      return null;
    }
  }

  Future<void> send(String method, [Object? argument]) async {
    try {
      await _channel.invokeMethod<void>(method, argument);
    } on PlatformException {
      // The bar has gone; nothing is left on screen to say so.
    }
  }

  Future<List<SoundOutput>> outputs() async {
    try {
      return soundOutputsFrom(
        await _channel.invokeMethod<List<Object?>>('listOutputs'),
      );
    } on PlatformException {
      return const [];
    }
  }
}

/// The outputs in the runner's answer to `listOutputs`: a map of `id`,
/// `name` and `inUse` for each.
List<SoundOutput> soundOutputsFrom(List<Object?>? listed) => [
  for (final output in listed ?? const [])
    if (output case {
      'id': final String id,
      'name': final String name,
      'inUse': final bool inUse,
    })
      SoundOutput(id: id, name: name, inUse: inUse),
];

/// The keyboard watch the runner keeps, talked to over its own
/// channel: `windows/runner/key_watch.cpp`. The runner sends `typed`
/// with `text` and `number`, `back`, and `reset`.
class ChannelKeyWatch implements KeyWatch {
  ChannelKeyWatch() {
    _channel.setMethodCallHandler(_onCall);
  }

  static const _channel = MethodChannel('watson/keys');
  final _keys = StreamController<TypedKey>.broadcast();

  @override
  Stream<TypedKey> get keys => _keys.stream;

  Future<void> _onCall(MethodCall call) async {
    switch (call.method) {
      case 'typed':
        final args = call.arguments as Map;
        _keys.add(KeyTyped(args['text'] as String, args['number'] as int));
      case 'back':
        _keys.add(const KeyBack());
      case 'reset':
        _keys.add(const KeysReset());
    }
  }

  @override
  Future<bool> watch(bool on) async {
    try {
      return await _channel.invokeMethod<bool>('watch', on) ?? false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<bool> replace({
    required int after,
    required int erase,
    required String text,
  }) async {
    try {
      return await _channel.invokeMethod<bool>('replace', {
            'after': after,
            'erase': erase,
            'text': text,
          }) ??
          false;
    } on PlatformException {
      return false;
    }
  }
}
