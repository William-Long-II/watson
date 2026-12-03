import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../platform/platform.dart';
import 'providers.dart';

/// Decoded icons by the path they were read from.
final iconsProvider = NotifierProvider<IconCache, Map<String, ui.Image>>(
  IconCache.new,
);

class IconCache extends Notifier<Map<String, ui.Image>> {
  @override
  Map<String, ui.Image> build() => const {};

  /// Shows the icons of [paths]: first the ones saved by the last run,
  /// then whatever the OS says they are now, which is slow to ask.
  ///
  /// What is saved becomes these icons and no others, unless [adding],
  /// which keeps the rest: a few more, without reading them all again.
  Future<void> load(Iterable<String> paths, {bool adding = false}) async {
    final wanted = paths.toList();
    if (wanted.isEmpty) return;
    final store = ref.read(iconStoreProvider);
    final source = ref.read(iconSourceProvider);
    final timings = ref.read(timingsProvider);
    final clock = Stopwatch()..start();

    final saved = await store.read();
    await _show({for (final path in wanted) path: ?saved[path]});
    timings.ms('icons-saved', clock.elapsedMicroseconds / 1000);

    final fresh = await source.load(wanted);
    final current = <String, IconPixels>{};
    final changed = <String, IconPixels>{};
    for (var i = 0; i < wanted.length; i++) {
      final icon = fresh[i];
      if (icon == null) continue;
      current[wanted[i]] = icon;
      if (!_same(icon, saved[wanted[i]])) changed[wanted[i]] = icon;
    }
    await _show(changed);
    timings.ms(
      'icons-fresh',
      clock.elapsedMicroseconds / 1000,
      'changed=${changed.length}',
    );
    if (adding) {
      if (changed.isNotEmpty) await store.write({...saved, ...current});
    } else if (changed.isNotEmpty || current.length != saved.length) {
      await store.write(current);
    }
  }

  Future<void> _show(Map<String, IconPixels> icons) async {
    if (icons.isEmpty) return;
    final paths = icons.keys.toList();
    // All at once: one after another, each waits its turn on the
    // engine's decoding thread and two hundred take most of a second.
    final images = await Future.wait([
      for (final icon in icons.values) _decode(icon),
    ]);
    final decoded = {
      for (var i = 0; i < paths.length; i++) paths[i]: images[i],
    };
    if (!ref.mounted) return;
    state = {...state, ...decoded};
  }

  static Future<ui.Image> _decode(IconPixels icon) {
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      icon.bytes,
      icon.width,
      icon.height,
      ui.PixelFormat.bgra8888,
      done.complete,
    );
    return done.future;
  }

  static bool _same(IconPixels a, IconPixels? b) =>
      b != null &&
      a.width == b.width &&
      a.height == b.height &&
      listEquals(a.bytes, b.bytes);
}
