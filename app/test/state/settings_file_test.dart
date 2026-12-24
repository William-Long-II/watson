import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/scripts/script_command.dart';
import 'package:watson/search/keywords.dart';
import 'package:watson/snippets/snippet.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/settings.dart';
import 'package:watson/state/settings_file.dart';
import 'package:watson/web/web_search.dart';

import '../support/fakes.dart';

void main() {
  Settings read(
    String text, {
    Settings current = const Settings(),
    Set<String> here = const {},
    bool onMac = false,
  }) => SettingsFile.read(
    text,
    current: current,
    folderExists: here.contains,
    onMac: onMac,
  );

  final theirs = Settings(
    theme: ThemeChoice.dark,
    scheme: 'nord',
    hotkey: const Hotkey(ctrl: true, key: 'K'),
    rankByUse: false,
    currencyRates: false,
    webSearches: const [
      WebSearch(keyword: 'mdn', name: 'MDN', url: 'https://mdn.dev/?q={query}'),
    ],
    snippets: const [Snippet(name: 'Sign-off', text: 'Regards')],
    unrecordedApps: const ['Bitwarden', 'Signal'],
    keywords: const Keywords().change(Keyword.clipboard, 'clip'),
    fileFolders: const [r'D:\Work', r'D:\Gone'],
    notesFolder: r'D:\Notes',
  );

  group('SettingsFile', () {
    test('what is written reads back the same, and writes the same again', () {
      final text = SettingsFile.write(theirs);
      final back = read(text, here: {r'D:\Work', r'D:\Gone', r'D:\Notes'});

      expect(back.toJson(), theirs.toJson());
      expect(SettingsFile.write(back), text);
    });

    test('scripts are not taken, and are named instead', () {
      const mine = ScriptCommand(name: 'Mine', keyword: 'm', script: 'm.py');
      const other = ScriptCommand(name: 'Other', keyword: 'o', script: 'o.py');
      const current = Settings(scripts: [mine]);
      final text = SettingsFile.write(
        theirs.copyWith(scripts: const [mine, other]),
      );

      expect(read(text, current: current).scripts, [mine]);
      expect(read(text).scripts, isEmpty);
      expect(
        [
          for (final s in SettingsFile.scriptsIn(text, current: current))
            s.name,
        ],
        ['Other'],
      );
      expect(SettingsFile.scriptsIn('not a file', current: current), isEmpty);
    });

    test('folders that are not on this computer are left out', () {
      final back = read(SettingsFile.write(theirs), here: {r'D:\Work'});

      expect(back.fileFolders, [r'D:\Work']);
      expect(back.notesFolder, isNull);
    });

    test('the apps never recorded from come across', () {
      final back = read(SettingsFile.write(theirs));
      expect(back.unrecordedApps, ['Bitwarden', 'Signal']);
    });

    test('with none of its folders here, the usual ones stay', () {
      final back = read(SettingsFile.write(theirs));

      expect(back.fileFolders, isNull);
      expect(back.notesFolder, isNull);
    });

    test('with none of its folders here, the ones here are kept', () {
      const mine = Settings(fileFolders: [r'C:\Mine'], notesFolder: r'C:\N');
      final back = read(SettingsFile.write(theirs), current: mine);

      expect(back.fileFolders, [r'C:\Mine']);
      expect(back.notesFolder, r'C:\N');
      expect(back.snippets.single.name, 'Sign-off');
    });

    test('a hotkey that needs Cmd is taken only on a Mac', () {
      const cmd = Hotkey(cmd: true, key: 'Space');
      final text = SettingsFile.write(const Settings(hotkey: cmd));

      expect(read(text).hotkey, Hotkey.altSpace);
      expect(read(text, onMac: true).hotkey, cmd);
    });

    test('nobody with settings to bring in is welcomed again', () {
      final text = SettingsFile.write(const Settings(welcomed: false));
      expect(read(text).welcomed, isTrue);
    });

    test('other JSON, and what is not JSON, is refused', () {
      for (final text in ['', 'not json', '[]', '{"theme": "dark"}']) {
        expect(() => read(text), throwsFormatException, reason: text);
      }
    });

    test('a file from a newer Watson is refused', () {
      const text = '{"format": "watson-settings", "version": 2}';
      expect(
        () => read(text),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('newer'),
          ),
        ),
      );
    });
  });

  group('in the app', () {
    late Directory temp;
    late Fakes fakes;
    late ProviderContainer container;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('watson_settings_file_test');
      fakes = Fakes(apps: ['Calc']);
      container = ProviderContainer(overrides: fakes.overrides);
    });

    tearDown(() {
      container.dispose();
      temp.deleteSync(recursive: true);
    });

    BarController controller() =>
        container.read(barControllerProvider.notifier);

    test('export writes a file, and never over one already there', () {
      final first = controller().exportSettings(temp.path);
      final second = controller().exportSettings(temp.path);

      expect(first, endsWith('watson-settings.json'));
      expect(second, endsWith('watson-settings (2).json'));
      expect(File(first).readAsStringSync(), contains('"watson-settings"'));
    });

    test('import takes on the settings and the hotkey', () async {
      await controller().start();
      final file = File('${temp.path}/in.json')
        ..writeAsStringSync(SettingsFile.write(theirs));

      final imported = await controller().importSettings(file.path);
      expect(imported.hotkeyHeld, isTrue);
      expect(imported.scriptsLeftOut, 0);

      final settings = container.read(settingsProvider);
      expect(settings.scheme, 'nord');
      expect(settings.snippets.single.name, 'Sign-off');
      expect(settings.hotkey, const Hotkey(ctrl: true, key: 'K'));
      expect(fakes.window.hotkeys.last, const Hotkey(ctrl: true, key: 'K'));
      expect(fakes.settings.read().scheme, 'nord');
    });

    test('a hotkey another app holds is not taken, the rest is', () async {
      await controller().start();
      fakes.window.taken.add(const Hotkey(ctrl: true, key: 'K'));
      final file = File('${temp.path}/in.json')
        ..writeAsStringSync(SettingsFile.write(theirs));

      final imported = await controller().importSettings(file.path);
      expect(imported.hotkeyHeld, isFalse);

      final settings = container.read(settingsProvider);
      expect(settings.hotkey, Hotkey.altSpace);
      expect(settings.scheme, 'nord');
      expect(container.read(barControllerProvider).hotkey, Hotkey.altSpace);
    });

    test('import leaves scripts out and says how many', () async {
      await controller().start();
      final file = File('${temp.path}/in.json')
        ..writeAsStringSync(
          SettingsFile.write(
            theirs.copyWith(
              scripts: const [
                ScriptCommand(name: 'Theirs', keyword: 't', script: 't.py'),
              ],
            ),
          ),
        );

      final imported = await controller().importSettings(file.path);

      expect(imported.scriptsLeftOut, 1);
      expect(container.read(settingsProvider).scripts, isEmpty);
      expect(container.read(settingsProvider).scheme, 'nord');
    });

    test('a file that is not settings changes nothing', () async {
      final file = File('${temp.path}/in.json')..writeAsStringSync('{}');
      final before = container.read(settingsProvider).toJson();

      await expectLater(
        controller().importSettings(file.path),
        throwsFormatException,
      );
      expect(container.read(settingsProvider).toJson(), before);
    });
  });
}
