/// What the app needs from the operating system. Each OS implements
/// these in its own folder; tests use fakes.
library;

import 'dart:typed_data';

/// A global key combination, in the operating system's own codes.
class Hotkey {
  const Hotkey({
    required this.modifiers,
    required this.key,
    required this.label,
  });

  /// Alt+Space, as Win32 `MOD_ALT` and `VK_SPACE`.
  static const altSpace = Hotkey(
    modifiers: 0x0001,
    key: 0x20,
    label: 'Alt+Space',
  );

  final int modifiers;
  final int key;

  /// How the combination is written for the user.
  final String label;
}

sealed class BarWindowEvent {
  const BarWindowEvent();
}

/// The hotkey was pressed and the bar is now on screen.
final class BarShown extends BarWindowEvent {
  const BarShown({required this.nativeMs, required this.tookFocus});

  /// Milliseconds from the key press to the window being shown.
  final double nativeMs;
  final bool tookFocus;
}

/// The user clicked or switched to another window.
final class BarBlurred extends BarWindowEvent {
  const BarBlurred();
}

/// The bar's native window.
abstract interface class BarWindow {
  Stream<BarWindowEvent> get events;

  /// Makes [hotkey] show and hide the bar. False when another app
  /// already holds that combination.
  Future<bool> setHotkey(Hotkey hotkey);

  /// Hides the bar once the current frame is drawn, and gives focus
  /// back to the window the user came from.
  Future<void> hide();

  /// Colours the window's one-pixel outline; [rgb] is 0xRRGGBB.
  Future<void> setBorderColor(int rgb);

  Future<void> quit();
}

/// Opens things with the app the OS associates with them.
abstract interface class Opener {
  /// False when the OS refused, for example because the file is gone.
  bool open(String path);
}

/// An icon as premultiplied BGRA pixels.
class IconPixels {
  const IconPixels(this.bytes, this.width, this.height);
  final Uint8List bytes;
  final int width;
  final int height;
}

/// Reads the icons the OS shows for files.
abstract interface class IconSource {
  /// The icon of each path, in order; null where the OS has none.
  Future<List<IconPixels?>> load(List<String> paths);
}
