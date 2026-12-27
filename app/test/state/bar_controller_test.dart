import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/providers.dart';
import 'package:watson/state/settings.dart';
import 'package:watson/state/settings_file.dart';
import 'package:watson/state/settings_sync.dart';

import '../support/fakes.dart';

void main() {
  late Fakes fakes;
  late ProviderContainer container;

  BarState state() => container.read(barControllerProvider);
  BarController controller() => container.read(barControllerProvider.notifier);
  List<String> titles() => [for (final r in state().results) r.title];

  Future<void> start({
    List<String> apps = const ['Calc', 'Notepad', 'Paint'],
  }) async {
    fakes = Fakes(apps: apps, now: () => DateTime(2026, 12, 1));
    container = ProviderContainer(overrides: fakes.overrides);
    addTearDown(container.dispose);
    await controller().start();
  }

  test('lists every app once indexing finishes', () async {
    fakes = Fakes(apps: ['Calc', 'Notepad']);
    container = ProviderContainer(overrides: fakes.overrides);
    addTearDown(container.dispose);
    expect(state().indexing, isTrue);
    expect(state().results, isEmpty);

    await controller().start();

    expect(state().indexing, isFalse);
    expect(titles(), ['Calc', 'Notepad']);
  });

  test('says when the hotkey belongs to another app', () async {
    fakes = Fakes()..window.hotkeyFree = false;
    container = ProviderContainer(overrides: fakes.overrides);
    addTearDown(container.dispose);

    await controller().start();

    expect(state().hotkeyTaken, isTrue);
  });

  test('typing filters and puts the highlight back on the first row', () async {
    await start();
    controller().move(2);

    controller().setQuery('pa');

    expect(titles().take(2), ['Paint', 'Notepad']);
    expect(state().selected, 0);
  });

  test('the highlight stops at both ends of the list', () async {
    await start();

    controller().move(-1);
    expect(state().selected, 0);

    controller().move(99);
    expect(state().selected, 2);
  });

  test('with wrap, the highlight comes round at both ends', () async {
    await start();

    controller().move(-1, wrap: true);
    expect(state().selected, 2);

    controller().move(1, wrap: true);
    expect(state().selected, 0);
  });

  test('the bar is visible from shown until it starts closing', () async {
    await start();
    expect(state().visible, isFalse);

    fakes.window.emit(const BarShown(nativeMs: 3, tookFocus: true));
    expect(state().visible, isTrue);

    await controller().dismiss();
    expect(state().visible, isFalse);
  });

  test(
    'Enter opens the highlighted app, hides the bar and clears it',
    () async {
      await start();
      controller().setQuery('note');

      await controller().openSelected();

      expect(fakes.opener.opened, ['C:\\apps\\Notepad.lnk']);
      expect(fakes.window.hides, 1);
      expect(state().query, '');
      expect(titles().first, 'Notepad', reason: 'the app just used leads');
      expect(state().sections.first.title, 'Recent');
    },
  );

  test('Enter with no results does nothing', () async {
    await start();
    controller().setQuery('zzz');

    await controller().openSelected();

    expect(fakes.opener.opened, isEmpty);
    expect(fakes.window.hides, 0);
  });

  test('losing focus clears and hides the bar', () async {
    await start();
    controller().setQuery('note');

    fakes.window.emit(const BarBlurred());
    await pumpEventQueue();

    expect(state().query, '');
    expect(fakes.window.hides, 1);
  });

  test('focus lost while already closing hides only once', () async {
    await start();

    final closing = controller().dismiss();
    fakes.window.emit(const BarBlurred());
    await closing;
    await pumpEventQueue();

    expect(fakes.window.hides, 1);
  });

  test('records each time the bar is shown', () async {
    await start();
    const shown = BarShown(nativeMs: 3, tookFocus: true);

    fakes.window.emit(shown);

    expect(state().lastShown, same(shown));
  });

  group('settings kept in step through a folder', () {
    late Directory folder;
    late File shared;

    setUp(() {
      folder = Directory.systemTemp.createTempSync('watson_sync_bar_test');
      shared = File('${folder.path}/${SettingsFile.name}');
    });
    tearDown(() => folder.deleteSync(recursive: true));

    const ctrlSpace = Hotkey(ctrl: true, key: 'Space');

    test('the folder\'s hotkey is taken and claimed', () async {
      await start();
      shared.writeAsStringSync(
        SettingsFile.write(
          const Settings(theme: ThemeChoice.dark, hotkey: ctrlSpace),
        ),
      );

      await controller().linkSettings(folder.path, theirs: true);

      expect(container.read(settingsProvider).theme, ThemeChoice.dark);
      expect(container.read(settingsProvider).hotkey, ctrlSpace);
      expect(fakes.window.hotkeys.last, ctrlSpace);
      expect(state().hotkey, ctrlSpace);
      expect(state().sync.folder, folder.path);
    });

    test('a hotkey another app holds here stays as it was', () async {
      await start();
      fakes.window.taken.add(ctrlSpace);
      shared.writeAsStringSync(
        SettingsFile.write(
          const Settings(theme: ThemeChoice.dark, hotkey: ctrlSpace),
        ),
      );

      await controller().linkSettings(folder.path, theirs: true);

      expect(container.read(settingsProvider).theme, ThemeChoice.dark);
      expect(container.read(settingsProvider).hotkey, Hotkey.altSpace);
      expect(fakes.window.hotkeys.last, Hotkey.altSpace);
      expect(state().hotkeyTaken, isFalse);
      expect(shared.readAsStringSync(), contains('"ctrl": true'));
    });

    test('what another computer changed is taken when the bar shows', () async {
      await start();
      await controller().linkSettings(folder.path, theirs: false);
      container.read(settingsProvider.notifier).setTheme(ThemeChoice.light);
      expect(shared.readAsStringSync(), contains('"theme": "light"'));

      final text = shared.readAsStringSync().replaceFirst(
        '"theme": "light"',
        '"theme": "dark"',
      );
      final changed = RegExp(r'"theme": (\d+)');
      final time = int.parse(changed.firstMatch(text)!.group(1)!);
      shared.writeAsStringSync(
        text.replaceFirst(changed, '"theme": ${time + 1}'),
      );
      // A file time the same as the last write's would be skipped.
      shared.setLastModifiedSync(DateTime(2030));
      fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
      await pumpEventQueue();

      expect(container.read(settingsProvider).theme, ThemeChoice.dark);
    });

    /// The folder's file with [theme] changed there after this one's.
    void themeThere(String theme) {
      final json =
          jsonDecode(shared.readAsStringSync()) as Map<String, Object?>;
      json['theme'] = theme;
      (json['changed'] as Map)['theme'] =
          DateTime.now().millisecondsSinceEpoch + 5000;
      shared.writeAsStringSync(jsonEncode(json));
      shared.setLastModifiedSync(DateTime(2030));
    }

    test('the highlight stays where it was when settings arrive', () async {
      await start();
      await controller().linkSettings(folder.path, theirs: false);
      fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
      await pumpEventQueue();
      controller().move(2);
      expect(state().selected, 2);

      themeThere('dark');
      await controller().syncSettings();

      expect(container.read(settingsProvider).theme, ThemeChoice.dark);
      expect(state().selected, 2);
    });

    test('a change made here while the hotkey is claimed is kept', () async {
      await start();
      await controller().linkSettings(folder.path, theirs: false);
      final json =
          jsonDecode(shared.readAsStringSync()) as Map<String, Object?>;
      json['hotkey'] = ctrlSpace.toJson();
      (json['changed'] as Map)['hotkey'] =
          DateTime.now().millisecondsSinceEpoch + 5000;
      shared.writeAsStringSync(jsonEncode(json));
      shared.setLastModifiedSync(DateTime(2030));

      final going = controller().syncSettings();
      container.read(settingsProvider.notifier).setRankByUse(false);
      await going;

      expect(container.read(settingsProvider).hotkey, ctrlSpace);
      expect(container.read(settingsProvider).rankByUse, isFalse);
      expect(shared.readAsStringSync(), contains('"rankByUse": false'));
    });

    test('a setting changed here later than the folder\'s, while the '
        'hotkey is claimed, stays and reaches the folder', () async {
      await start();
      await controller().linkSettings(folder.path, theirs: false);
      final json =
          jsonDecode(shared.readAsStringSync()) as Map<String, Object?>;
      final now = DateTime.now().millisecondsSinceEpoch;
      json['hotkey'] = ctrlSpace.toJson();
      json['theme'] = 'dark';
      (json['changed'] as Map)['hotkey'] = now + 5000;
      (json['changed'] as Map)['theme'] = now + 1;
      shared.writeAsStringSync(jsonEncode(json));
      shared.setLastModifiedSync(DateTime(2030));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final going = controller().syncSettings();
      container.read(settingsProvider.notifier).setTheme(ThemeChoice.light);
      await going;

      expect(container.read(settingsProvider).theme, ThemeChoice.light);
      await controller().syncSettings();
      expect(container.read(settingsProvider).theme, ThemeChoice.light);
      expect(shared.readAsStringSync(), contains('"theme": "light"'));
    });

    test('the hotkey is claimed before the folder is read', () async {
      final home = Directory('${folder.path}/home')..createSync();
      File(
        '${home.path}/sync.json',
      ).writeAsStringSync(jsonEncode({'folder': folder.path, 'changed': {}}));
      shared.writeAsStringSync(
        SettingsFile.write(const Settings(hotkey: ctrlSpace)),
      );
      fakes = Fakes(apps: const ['Calc'], now: () => DateTime(2026, 12, 1));
      container = ProviderContainer(
        overrides: [
          ...fakes.overrides,
          settingsSyncProvider.overrideWithValue(
            SettingsSync(file: File('${home.path}/sync.json')),
          ),
        ],
      );
      addTearDown(container.dispose);

      await controller().start();

      expect(fakes.window.hotkeys, [Hotkey.altSpace, ctrlSpace]);
      expect(state().hotkey, ctrlSpace);
    });

    test('a file it cannot read is shown as the problem', () async {
      await start();
      shared.writeAsStringSync('not json');

      await controller().linkSettings(folder.path, theirs: true);

      expect(state().sync.problem, contains('not a settings file'));
      expect(shared.readAsStringSync(), 'not json');
    });
  });
}
