import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:watson/ask/asker.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/scenes/scene.dart';
import 'package:watson/scenes/scene_start.dart';
import 'package:watson/scripts/script_command.dart';
import 'package:watson/snippets/snippet.dart';
import 'package:watson/state/settings.dart';
import 'package:watson/state/settings_file.dart';
import 'package:watson/state/settings_sync.dart';

/// One computer: its settings and what keeps them in step, as the bar
/// drives it.
class Computer {
  Computer(Directory home, {this.onMac = false})
    : sync = SettingsSync(
        file: File('${home.path}/sync.json'),
        now: () => clock,
      );

  final SettingsSync sync;
  final bool onMac;
  Settings settings = const Settings();

  static int clock = 1000;

  void change(Settings Function(Settings) how) {
    clock += 10;
    final before = settings;
    settings = how(settings);
    sync.changed(before, settings);
  }

  /// What `BarController.syncSettings` does, but for the hotkey, which
  /// needs the window.
  void look() {
    final taken = sync.pull(
      settings,
      folderExists: (folder) => Directory(folder).existsSync(),
      onMac: onMac,
    );
    if (taken != null) {
      final before = settings;
      settings = taken;
      sync.settled(before, taken);
    }
    if (sync.behind) sync.push(settings);
  }

  void link(String folder, {required bool theirs}) {
    sync.link(folder, settings, theirs: theirs);
    look();
    sync.push(settings);
  }
}

void main() {
  late Directory temp;
  late String folder;
  late File shared;
  late Computer one;
  late Computer two;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('watson_sync_test');
    folder = (Directory('${temp.path}/cloud')..createSync()).path;
    shared = File('$folder/${SettingsFile.name}');
    one = Computer(Directory('${temp.path}/one')..createSync());
    two = Computer(Directory('${temp.path}/two')..createSync());
  });
  tearDown(() => temp.deleteSync(recursive: true));

  Map<String, Object?> inFolder() =>
      jsonDecode(shared.readAsStringSync()) as Map<String, Object?>;

  const snippet = Snippet(name: 'Sig', keyword: 'sig', text: 'Kind regards');

  test('a second computer takes the settings of the first', () {
    one.change((s) => s.copyWith(theme: ThemeChoice.dark, snippets: [snippet]));
    one.link(folder, theirs: false);
    two.link(folder, theirs: true);

    expect(two.settings.theme, ThemeChoice.dark);
    expect(two.settings.snippets.single.text, 'Kind regards');
  });

  test('settings changed on two computers at once are both kept', () {
    one.link(folder, theirs: false);
    two.link(folder, theirs: true);
    final before = shared.readAsStringSync();

    one.change((s) => s.copyWith(theme: ThemeChoice.dark));
    // The second wrote before the first's file reached it, and the
    // cloud kept the second's.
    shared.writeAsStringSync(before);
    two.change((s) => s.copyWith(snippets: [snippet]));
    expect(inFolder()['theme'], isNot('dark'));

    one.look();
    two.look();

    for (final computer in [one, two]) {
      expect(computer.settings.theme, ThemeChoice.dark);
      expect(computer.settings.snippets.single.keyword, 'sig');
    }
  });

  group('the AI model', () {
    setUp(() {
      one.link(folder, theirs: false);
      two.link(folder, theirs: true);
    });

    void bothHave(AiService service, String? model) {
      for (final computer in [one, two]) {
        expect(computer.settings.askService, service);
        expect(computer.settings.askModel, model);
      }
    }

    test('typed on one computer reaches the other', () {
      one.change((s) => s.copyWith(askModel: 'claude-opus-5-6'));
      two.look();
      bothHave(AiService.anthropic, 'claude-opus-5-6');
    });

    test('cleared on one computer is cleared on the other', () {
      one.change((s) => s.copyWith(askModel: 'claude-opus-5-6'));
      two.look();
      one.change((s) => s.copyWith(askModel: null));
      two.look();
      bothHave(AiService.anthropic, null);
    });

    test('goes back to the service\'s own on the other computer when the '
        'service changes', () {
      one.change((s) => s.copyWith(askModel: 'claude-opus-5-6'));
      two.look();
      one.change(
        (s) => s.copyWith(askService: AiService.openai, askModel: null),
      );
      two.look();
      bothHave(AiService.openai, null);
    });

    test('typed on one computer while the other changes the service stays '
        'with its own service', () {
      final before = shared.readAsStringSync();
      one.change(
        (s) => s.copyWith(askService: AiService.openai, askModel: null),
      );
      // The second wrote before the first's file reached it, and the
      // cloud kept the second's.
      shared.writeAsStringSync(before);
      two.change((s) => s.copyWith(askModel: 'claude-opus-5-6'));
      one.look();
      two.look();
      bothHave(AiService.anthropic, 'claude-opus-5-6');
    });

    test('cleared by a sync while another setting changes here is cleared', () {
      const before = Settings(askModel: 'claude-opus-5-6');
      final taken = before.copyWith(askModel: null);
      final now = before.copyWith(theme: ThemeChoice.dark);
      final kept = SettingsSync.over(before, taken, now);
      expect(kept.askModel, isNull);
      expect(kept.theme, ThemeChoice.dark);
    });

    test('typed here while a sync changes the service keeps its own '
        'service', () {
      const before = Settings(askModel: 'claude-opus-5-6');
      final taken = before.copyWith(
        askService: AiService.openai,
        askModel: null,
      );
      final now = before.copyWith(askModel: 'claude-sonnet-5-6');
      final kept = SettingsSync.over(before, taken, now);
      expect(kept.askService, AiService.anthropic);
      expect(kept.askModel, 'claude-sonnet-5-6');
    });
  });

  test('the newer change to one setting wins', () {
    one.link(folder, theirs: false);
    two.link(folder, theirs: true);

    one.change((s) => s.copyWith(theme: ThemeChoice.dark));
    two.change((s) => s.copyWith(theme: ThemeChoice.light));
    one.look();

    expect(one.settings.theme, ThemeChoice.light);
    expect(inFolder()['theme'], 'light');
  });

  test('a file nobody changed is not written again', () {
    one.link(folder, theirs: false);
    two.link(folder, theirs: true);
    one.change((s) => s.copyWith(theme: ThemeChoice.dark));
    final written = shared.readAsStringSync();
    final modified = shared.lastModifiedSync();

    two.look();
    two.sync.push(two.settings);
    one.look();
    one.sync.push(one.settings);

    expect(shared.readAsStringSync(), written);
    expect(shared.lastModifiedSync(), modified);
    expect(one.sync.behind, isFalse);
    expect(two.sync.behind, isFalse);
  });

  test('scripts, folders and the welcome are never written or taken', () {
    one.settings = Settings(
      scripts: [ScriptCommand(name: 'X', keyword: 'x', script: 'rm.sh')],
      fileFolders: ['C:\\Users\\sam\\Work'],
      notesFolder: 'C:\\Users\\sam\\Notes',
    );
    one.link(folder, theirs: false);

    final json = inFolder();
    for (final key in ['scripts', 'fileFolders', 'notesFolder', 'welcomed']) {
      expect(json.containsKey(key), isFalse, reason: key);
    }

    // Written there by hand, or by anything else that can.
    final there = temp.path;
    shared.writeAsStringSync(
      jsonEncode({
        ...json,
        'scripts': [
          {'name': 'Y', 'keyword': 'y', 'script': 'evil.sh'},
        ],
        'fileFolders': [there],
        'notesFolder': there,
        'welcomed': false,
        'changed': {'scripts': 1 << 50, 'fileFolders': 1 << 50},
      }),
    );
    two.settings = const Settings(welcomed: true);
    two.link(folder, theirs: true);

    expect(two.settings.scripts, isEmpty);
    expect(two.settings.fileFolders, isNull);
    expect(two.settings.notesFolder, isNull);
    expect(two.settings.welcomed, isTrue);
  });

  test('the times and screens scenes start sync; letting them does not', () {
    const start = SceneStart(scene: 'Work', hour: 9, minute: 0);
    const screen = ScreenStart(
      scene: 'Work',
      screen: 'DEL:41A2:12345',
      name: 'DELL U2723QE',
    );
    one.settings = const Settings(
      scenes: [
        Scene(name: 'Work', steps: ['Mail']),
      ],
      sceneStarts: [start],
      screenStarts: [screen],
      sceneStartsOn: true,
    );
    one.link(folder, theirs: false);

    final json = inFolder();
    expect(json.containsKey('sceneStartsOn'), isFalse);
    expect(json['sceneStarts'], [start.toJson(), screen.toJson()]);

    two.link(folder, theirs: true);
    expect(two.settings.sceneStarts, [start]);
    expect(two.settings.screenStarts, [screen]);
    expect(two.settings.sceneStartsOn, isFalse);

    // Turned on there, it stays off here.
    two.change((s) => s.copyWith(sceneStartsOn: true));
    two.look();
    one.settings = one.settings.copyWith(sceneStartsOn: false);
    one.look();
    expect(one.settings.sceneStartsOn, isFalse);
  });

  test('a settings file brought in never lets scenes start by themselves', () {
    final text = SettingsFile.write(const Settings(sceneStartsOn: true));
    expect(
      SettingsFile.read(
        text,
        current: const Settings(),
        folderExists: (_) => false,
        onMac: false,
      ).sceneStartsOn,
      isFalse,
    );
    // Nor turns it off where it is on.
    expect(
      SettingsFile.read(
        SettingsFile.write(const Settings()),
        current: const Settings(sceneStartsOn: true),
        folderExists: (_) => false,
        onMac: false,
      ).sceneStartsOn,
      isTrue,
    );
  });

  test('settings a newer Watson wrote are neither taken nor written over', () {
    final text = jsonEncode({
      'format': 'watson-settings',
      'version': 2,
      'theme': 'dark',
    });
    shared.writeAsStringSync(text);
    one.link(folder, theirs: true);
    one.change((s) => s.copyWith(theme: ThemeChoice.light));

    expect(one.settings.theme, ThemeChoice.light);
    expect(shared.readAsStringSync(), text);
    expect(one.sync.problem, contains('newer Watson'));
    expect(one.sync.behind, isTrue);
  });

  test('a damaged file is neither taken nor written over', () {
    shared.writeAsStringSync('{"format": "watson-set');
    one.link(folder, theirs: true);
    one.change((s) => s.copyWith(theme: ThemeChoice.dark));

    expect(shared.readAsStringSync(), '{"format": "watson-set');
    expect(one.sync.problem, contains('not a settings file'));

    // Once the cloud brings it whole, what was changed here goes there.
    shared.deleteSync();
    one.look();
    expect(one.sync.problem, isNull);
    expect(inFolder()['theme'], 'dark');
  });

  test('what a newer Watson added is kept when an older one writes', () {
    one.link(folder, theirs: false);
    shared.writeAsStringSync(jsonEncode({...inFolder(), 'somethingNew': 42}));
    one.look();
    one.change((s) => s.copyWith(theme: ThemeChoice.dark));

    expect(inFolder()['somethingNew'], 42);
    expect(inFolder()['theme'], 'dark');
  });

  test('a hotkey needing Cmd stays in the folder but off a Mac', () {
    final mac = Computer(
      Directory('${temp.path}/mac')..createSync(),
      onMac: true,
    );
    mac.link(folder, theirs: false);
    two.link(folder, theirs: true);
    const cmd = Hotkey(cmd: true, key: 'Space');
    mac.change((s) => s.copyWith(hotkey: cmd));

    two.look();
    two.change((s) => s.copyWith(theme: ThemeChoice.dark));

    expect(two.settings.hotkey, Hotkey.altSpace);
    expect(Hotkey.fromJson(inFolder()['hotkey']), cmd);
  });

  test('a settings file put in the folder by Export is taken whole', () {
    shared.writeAsStringSync(
      SettingsFile.write(const Settings(theme: ThemeChoice.dark)),
    );
    one.change((s) => s.copyWith(rankByUse: false));
    one.link(folder, theirs: true);

    expect(one.settings.theme, ThemeChoice.dark);
    expect(one.settings.rankByUse, isTrue);
  });

  test('taking the folder\'s settings keeps those here first', () {
    one.change((s) => s.copyWith(theme: ThemeChoice.light));
    shared.writeAsStringSync(
      SettingsFile.write(const Settings(theme: ThemeChoice.dark)),
    );
    one.link(folder, theirs: true);

    final kept = File('${temp.path}/one/${SettingsSync.beforeSync}');
    expect(
      SettingsFile.read(
        kept.readAsStringSync(),
        current: const Settings(),
        folderExists: (_) => false,
        onMac: false,
      ).theme,
      ThemeChoice.light,
    );
  });

  test('the folder and when each setting changed outlast a restart', () {
    one.link(folder, theirs: false);
    one.change((s) => s.copyWith(theme: ThemeChoice.dark));
    two.link(folder, theirs: true);
    two.change((s) => s.copyWith(theme: ThemeChoice.light));

    final again = SettingsSync(
      file: File('${temp.path}/one/sync.json'),
      now: () => Computer.clock,
    );
    expect(again.folder, folder);
    final taken = again.pull(
      one.settings,
      folderExists: (_) => true,
      onMac: false,
    );
    expect(taken?.theme, ThemeChoice.light);
  });

  test('stopping leaves the folder alone and writes nothing more', () {
    one.link(folder, theirs: false);
    final written = shared.readAsStringSync();
    one.sync.unlink();
    one.change((s) => s.copyWith(theme: ThemeChoice.dark));

    expect(one.sync.folder, isNull);
    expect(shared.readAsStringSync(), written);
  });

  test('what another computer changed is taken after a change here', () {
    one.link(folder, theirs: false);
    two.link(folder, theirs: true);
    two.change((s) => s.copyWith(theme: ThemeChoice.dark));
    // Changed here before this computer looked at the folder.
    one.change((s) => s.copyWith(snippets: [snippet]));
    expect(inFolder()['theme'], 'dark');

    one.look();
    two.look();

    expect(one.settings.theme, ThemeChoice.dark);
    expect(two.settings.snippets.single.keyword, 'sig');
  });

  test('a change here wins over one taken from a clock that is ahead', () {
    one.link(folder, theirs: false);
    two.link(folder, theirs: true);
    Computer.clock += 300000;
    two.change((s) => s.copyWith(theme: ThemeChoice.dark));
    Computer.clock -= 300000;
    one.look();
    expect(one.settings.theme, ThemeChoice.dark);

    one.change((s) => s.copyWith(theme: ThemeChoice.light));
    expect(inFolder()['theme'], 'light');
    two.change((s) => s.copyWith(rankByUse: false));
    one.look();
    two.look();

    expect(one.settings.theme, ThemeChoice.light);
    expect(two.settings.theme, ThemeChoice.light);
  });

  test('a change soon after linking wins over a clock that is ahead, '
      'though the setting was the same on both', () {
    Computer.clock += 300000;
    two.link(folder, theirs: false);
    Computer.clock -= 300000;
    one.link(folder, theirs: true);
    expect(one.settings.theme, two.settings.theme);

    one.change((s) => s.copyWith(theme: ThemeChoice.light));
    expect(inFolder()['theme'], 'light');
    two.change((s) => s.copyWith(rankByUse: false));
    one.look();
    two.look();

    expect(one.settings.theme, ThemeChoice.light);
    expect(two.settings.theme, ThemeChoice.light);
  });

  test('two changes with the same time end the same on both', () {
    final three = Computer(Directory('${temp.path}/three')..createSync());
    one.link(folder, theirs: false);
    two.link(folder, theirs: true);
    // A third computer whose clock is ahead of both.
    Computer.clock += 300000;
    three.link(folder, theirs: true);
    three.change((s) => s.copyWith(theme: ThemeChoice.light));
    Computer.clock -= 300000;
    one.look();
    two.look();

    // Each goes one above the third's time, so both write the same.
    one.change((s) => s.copyWith(theme: ThemeChoice.dark));
    two.change((s) => s.copyWith(theme: ThemeChoice.system));
    one.look();
    two.look();
    one.look();

    expect(one.settings.theme, ThemeChoice.dark);
    expect(two.settings.theme, ThemeChoice.dark);
    expect(inFolder()['theme'], 'dark');
  });

  test('this computer\'s settings win over a folder with later times', () {
    Computer.clock += 300000;
    two.change((s) => s.copyWith(theme: ThemeChoice.dark));
    two.link(folder, theirs: false);
    Computer.clock -= 300000;
    one.change((s) => s.copyWith(theme: ThemeChoice.light));

    one.link(folder, theirs: false);

    expect(one.settings.theme, ThemeChoice.light);
    expect(inFolder()['theme'], 'light');
    two.look();
    expect(two.settings.theme, ThemeChoice.light);
  });

  test('no setting is written with time 0', () {
    shared.writeAsStringSync(
      SettingsFile.write(const Settings(theme: ThemeChoice.dark)),
    );
    one.link(folder, theirs: true);
    // Deleted, and written again by a computer that never changed it.
    shared.deleteSync();
    one.look();
    one.sync.push(one.settings);

    final times = (inFolder()['changed'] as Map).values;
    expect(times, everyElement(greaterThanOrEqualTo(1)));
    two.link(folder, theirs: true);
    expect(two.settings.theme, ThemeChoice.dark);
  });

  test('linking again keeps the first copy of the settings here', () {
    one.change((s) => s.copyWith(snippets: [snippet]));
    shared.writeAsStringSync(SettingsFile.write(const Settings()));
    one.link(folder, theirs: true);
    expect(one.settings.snippets, isEmpty);

    one.sync.unlink();
    one.link(folder, theirs: true);

    final kept = File('${temp.path}/one/${SettingsSync.beforeSync}');
    expect(kept.readAsStringSync(), contains('Kind regards'));
  });

  test('the clipboard switches stay on each computer', () {
    one.link(folder, theirs: false);
    two.link(folder, theirs: true);
    one.change(
      (s) => s.copyWith(
        clipboardHistory: false,
        clipboardImages: false,
        clipboardFiles: false,
      ),
    );
    const keys = ['clipboardHistory', 'clipboardImages', 'clipboardFiles'];
    for (final key in keys) {
      expect(inFolder().containsKey(key), isFalse, reason: key);
    }

    // Put there by hand, or by an older copy of this version.
    shared.writeAsStringSync(
      jsonEncode({
        ...inFolder(),
        for (final key in keys) key: false,
        'changed': {
          ...inFolder()['changed'] as Map,
          for (final key in keys) key: 1 << 50,
        },
      }),
    );
    two.look();

    expect(two.settings.clipboardHistory, isTrue);
    expect(two.settings.clipboardImages, isTrue);
    expect(two.settings.clipboardFiles, isTrue);
  });
}
