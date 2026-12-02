import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';

/// Decoded icons by the path they were read from.
final iconsProvider = NotifierProvider<IconCache, Map<String, ui.Image>>(
  IconCache.new,
);

class IconCache extends Notifier<Map<String, ui.Image>> {
  @override
  Map<String, ui.Image> build() => const {};

  /// Reads and decodes the icons of [paths] that are not loaded yet.
  Future<void> load(Iterable<String> paths) async {
    final missing = [
      for (final path in paths)
        if (!state.containsKey(path)) path,
    ];
    if (missing.isEmpty) return;
    final pixels = await ref.read(iconSourceProvider).load(missing);
    final loaded = <String, ui.Image>{};
    for (var i = 0; i < missing.length; i++) {
      final icon = pixels[i];
      if (icon == null) continue;
      final done = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        icon.bytes,
        icon.width,
        icon.height,
        ui.PixelFormat.bgra8888,
        done.complete,
      );
      loaded[missing[i]] = await done.future;
    }
    if (!ref.mounted) return;
    state = {...state, ...loaded};
  }
}
