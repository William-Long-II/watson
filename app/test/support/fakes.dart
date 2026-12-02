import 'dart:async';

import 'package:flutter_riverpod/misc.dart';
import 'package:watson/apps/apps_source.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/search/usage.dart';
import 'package:watson/state/providers.dart';

class FakeBarWindow implements BarWindow {
  final _events = StreamController<BarWindowEvent>.broadcast(sync: true);

  /// What [setHotkey] answers.
  bool hotkeyFree = true;
  int hides = 0;
  int quits = 0;

  void emit(BarWindowEvent event) => _events.add(event);

  @override
  Stream<BarWindowEvent> get events => _events.stream;

  @override
  Future<bool> setHotkey(Hotkey hotkey) async => hotkeyFree;

  @override
  Future<void> hide() async => hides++;

  @override
  Future<void> setBorderColor(int rgb) async {}

  @override
  Future<void> quit() async => quits++;
}

class FakeOpener implements Opener {
  final opened = <String>[];

  @override
  bool open(String path) {
    opened.add(path);
    return true;
  }
}

class FakeIconSource implements IconSource {
  @override
  Future<List<IconPixels?>> load(List<String> paths) async => [
    for (final _ in paths) null,
  ];
}

class FakeAppCatalog implements AppCatalog {
  FakeAppCatalog(this.names);

  final List<String> names;

  @override
  Future<List<AppEntry>> scan() async => [
    for (final name in names) AppEntry(name: name, path: 'C:\\apps\\$name.lnk'),
  ];
}

/// Everything a test needs in place of the real machine.
class Fakes {
  Fakes({List<String> apps = const [], DateTime Function()? now})
    : catalog = FakeAppCatalog(apps),
      usage = UsageStore(now: now);

  final window = FakeBarWindow();
  final opener = FakeOpener();
  final FakeAppCatalog catalog;
  final UsageStore usage;

  List<Override> get overrides => [
    barWindowProvider.overrideWithValue(window),
    openerProvider.overrideWithValue(opener),
    iconSourceProvider.overrideWithValue(FakeIconSource()),
    appCatalogProvider.overrideWithValue(catalog),
    usageStoreProvider.overrideWithValue(usage),
  ];
}
