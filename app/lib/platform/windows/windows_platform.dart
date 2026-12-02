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
    }
  }

  @override
  Future<bool> setHotkey(Hotkey hotkey) async {
    final ok = await _channel.invokeMethod<bool>('setHotkey', {
      'modifiers': hotkey.modifiers,
      'key': hotkey.key,
    });
    return ok ?? false;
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
  Future<void> quit() => _channel.invokeMethod<void>('quit');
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

/// Start Menu shortcuts, for this user and for all users.
class StartMenuCatalog implements AppCatalog {
  @override
  Future<List<AppEntry>> scan() => Isolate.run(_scanStartMenu);
}

List<AppEntry> _scanStartMenu() {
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
  return byName.values.toList();
}

/// Where this user's Watson data is kept. The Tauri app keeps its own
/// in a `Watson` folder beside this, so the two never share a file.
Directory watsonDataDirectory() {
  return Directory('${Platform.environment['APPDATA']}\\Watson\\next');
}
