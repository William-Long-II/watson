import 'dart:async';
import 'dart:io';
import 'dart:isolate';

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

/// Flutter's own clipboard channel, which needs no plugin.
class SystemClipboard implements TextClipboard {
  @override
  Future<void> copy(String text) =>
      Clipboard.setData(ClipboardData(text: text));
}

class WindowsOpener implements Opener {
  @override
  bool open(String path) => shellOpen(path);
}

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
