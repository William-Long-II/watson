import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/settings.dart';

import '../support/fakes.dart';

void main() {
  group('Hotkey', () {
    test('is written modifiers first', () {
      expect(Hotkey.altSpace.labelOn(mac: true), 'Option+Space');
      expect(Hotkey.altSpace.labelOn(mac: false), 'Alt+Space');
      expect(
        const Hotkey(ctrl: true, shift: true, key: 'K').label,
        'Ctrl+Shift+K',
      );
    });

    test('needs a modifier and a key it knows', () {
      expect(const Hotkey(key: 'K').isUsable, isFalse);
      expect(const Hotkey(ctrl: true, key: 'Tab').isUsable, isFalse);
      expect(const Hotkey(ctrl: true, key: 'F12').isUsable, isTrue);
      expect(const Hotkey(ctrl: true, key: 'F13').isUsable, isFalse);
    });

    test('comes back from its own JSON', () {
      const command = Hotkey(cmd: true, key: 'Space');
      expect(command.labelOn(mac: true), 'Cmd+Space');
      expect(Hotkey.fromJson(command.toJson()), command);
      const hotkey = Hotkey(ctrl: true, alt: true, key: '7');
      expect(Hotkey.fromJson(hotkey.toJson()), hotkey);
    });

    test('JSON that is not a usable hotkey is refused', () {
      expect(Hotkey.fromJson(null), isNull);
      expect(Hotkey.fromJson({'key': 'K'}), isNull);
      expect(Hotkey.fromJson({'ctrl': true, 'key': 5}), isNull);
    });
  });

  group('SettingsStore', () {
    late Directory temp;
    late File file;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('watson_settings_test');
      file = File('${temp.path}/settings.json');
    });

    tearDown(() => temp.deleteSync(recursive: true));

    test('starts with the defaults', () {
      final settings = SettingsStore(file: file).read();
      expect(settings.theme, ThemeChoice.system);
      expect(settings.hotkey, Hotkey.altSpace);
      expect(settings.rankByUse, isTrue);
    });

    test('only an installation with no file is yet to be welcomed', () {
      expect(SettingsStore(file: file).read().welcomed, isFalse);

      // A file from before the welcome has no word of it.
      file.writeAsStringSync('{"theme": "dark"}');
      expect(SettingsStore(file: file).read().welcomed, isTrue);

      SettingsStore(file: file).write(const Settings(welcomed: false));
      expect(SettingsStore(file: file).read().welcomed, isFalse);
    });

    test('gives back what was written', () {
      const hotkey = Hotkey(ctrl: true, key: 'K');
      SettingsStore(file: file).write(
        const Settings(
          theme: ThemeChoice.dark,
          hotkey: hotkey,
          rankByUse: false,
        ),
      );

      final settings = SettingsStore(file: file).read();
      expect(settings.theme, ThemeChoice.dark);
      expect(settings.hotkey, hotkey);
      expect(settings.rankByUse, isFalse);
    });

    test('the colour scheme is kept', () {
      SettingsStore(file: file).write(const Settings(scheme: 'nord'));
      expect(SettingsStore(file: file).read().scheme, 'nord');
    });

    test('a file that is not JSON gives the defaults', () {
      file.writeAsStringSync('{ not json');
      expect(SettingsStore(file: file).read().theme, ThemeChoice.system);
    });

    test('a file that cannot be read is set aside, not written over', () {
      for (final unreadable in ['{"snippets": [{"name": "Si', '[1, 2]']) {
        file.writeAsStringSync(unreadable);
        final store = SettingsStore(file: file);

        expect(store.read().theme, ThemeChoice.system);
        final aside = File(store.setAside!);
        expect(aside.readAsStringSync(), unreadable, reason: unreadable);
        expect(file.existsSync(), isFalse);

        // The next change is saved as usual, and what was there is kept.
        store.write(const Settings(theme: ThemeChoice.dark));
        expect(SettingsStore(file: file).read().theme, ThemeChoice.dark);
        expect(aside.readAsStringSync(), unreadable);
        file.deleteSync();
      }
    });

    test('settings that read well are not set aside', () {
      file.writeAsStringSync('{"theme": "dark"}');
      final store = SettingsStore(file: file);

      expect(store.read().theme, ThemeChoice.dark);
      expect(store.setAside, isNull);
    });

    test('values it does not understand keep their defaults', () {
      file.writeAsStringSync(
        '{"theme": "sepia", "hotkey": {"key": "K"}, "rankByUse": false}',
      );

      final settings = SettingsStore(file: file).read();
      expect(settings.theme, ThemeChoice.system);
      expect(settings.hotkey, Hotkey.altSpace);
      expect(settings.rankByUse, isFalse);
    });
  });

  group('changing settings', () {
    late Fakes fakes;
    late ProviderContainer container;
    const ctrlK = Hotkey(ctrl: true, key: 'K');

    BarState bar() => container.read(barControllerProvider);
    BarController controller() =>
        container.read(barControllerProvider.notifier);

    Future<void> start({List<String> apps = const ['Calc', 'Paint']}) async {
      fakes = Fakes(apps: apps, now: () => DateTime(2026, 12, 1));
      container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      await controller().start();
    }

    test('the saved hotkey is the one claimed at launch', () async {
      fakes = Fakes()..settings.write(const Settings(hotkey: ctrlK));
      container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);

      await controller().start();

      expect(fakes.window.hotkeys, [ctrlK]);
      expect(bar().hotkey, ctrlK);
    });

    test('a new hotkey is claimed and remembered', () async {
      await start();

      expect(await controller().changeHotkey(ctrlK), isTrue);

      expect(bar().hotkey, ctrlK);
      expect(container.read(settingsProvider).hotkey, ctrlK);
    });

    test('a hotkey another app holds leaves the old one working', () async {
      await start();
      fakes.window.taken.add(ctrlK);

      expect(await controller().changeHotkey(ctrlK), isFalse);

      expect(bar().hotkey, Hotkey.altSpace);
      expect(bar().hotkeyTaken, isFalse);
      expect(fakes.window.hotkeys.last, Hotkey.altSpace);
      expect(container.read(settingsProvider).hotkey, Hotkey.altSpace);
    });

    test('the hotkey is let go while a new one is typed', () async {
      await start();

      await controller().suspendHotkey();
      expect(fakes.window.hotkeys.last, isNull);

      await controller().resumeHotkey();
      expect(fakes.window.hotkeys.last, Hotkey.altSpace);
    });

    test('Settings stays open when another window takes focus', () async {
      await start();
      controller().openSettings();

      fakes.window.emit(const BarBlurred());
      await pumpEventQueue();

      expect(fakes.window.hides, 0);
      expect(bar().page, BarPage.settings);
    });

    test('the hotkey closes the window, and it reopens on search', () async {
      await start();
      controller().openSettings();

      fakes.window.emit(const BarHotkeyWhileOpen());
      await pumpEventQueue();

      expect(fakes.window.hides, 1);
      expect(bar().page, BarPage.search);
    });

    test('the notification-area menu opens Settings', () async {
      await start();

      fakes.window.emit(const SettingsRequested());

      expect(bar().page, BarPage.settings);
    });

    test('turning off rank by use drops Recent and the usage order', () async {
      await start();
      fakes.usage.record('app:c:\\apps\\paint.lnk');
      controller().setQuery('');
      expect(bar().sections.first.title, 'Recent');

      controller().openSettings();
      container.read(settingsProvider.notifier).setRankByUse(false);
      controller().closeSettings();

      expect([for (final s in bar().sections) s.title], ['Apps']);
      expect([for (final r in bar().results) r.title], ['Calc', 'Paint']);
    });

    test('start at sign-in shows what the OS holds', () async {
      await start();
      expect(await container.read(signInLaunchEnabledProvider.future), isFalse);

      await container.read(signInLaunchEnabledProvider.notifier).set(true);

      expect(fakes.signIn.enabled, isTrue);
      expect(container.read(signInLaunchEnabledProvider).value, isTrue);
    });
  });
}
