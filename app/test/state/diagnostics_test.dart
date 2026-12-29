import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/clipboard/unrecorded_apps.dart';
import 'package:watson/scenes/scene.dart';
import 'package:watson/scripts/script_command.dart';
import 'package:watson/snippets/snippet.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/diagnostics.dart';
import 'package:watson/state/providers.dart';
import 'package:watson/state/settings.dart';
import 'package:watson/version.dart';
import 'package:watson/web/web_search.dart';

import '../support/fakes.dart';

void main() {
  Map<String, Object?> written(
    Settings settings, {
    Map<String, Object> problems = const {},
  }) => jsonDecode(
    Diagnostics.write(
      version: '9.9.9',
      os: 'windows',
      osVersion: '"Windows 11 Pro" 10.0',
      locale: 'en_GB',
      settings: settings,
      problems: problems,
    ),
  ) as Map<String, Object?>;

  test('holds the version, the system and what is wrong', () {
    final json = written(
      const Settings(),
      problems: {'updateFailed': 'No network'},
    );

    expect(json['format'], 'watson-diagnostics');
    expect(json['watson'], '9.9.9');
    expect(json['os'], 'windows');
    expect(json['osVersion'], '"Windows 11 Pro" 10.0');
    expect(json['locale'], 'en_GB');
    expect(json['problems'], {'updateFailed': 'No network'});
  });

  test('leaves out scripts, the apps never recorded from and snippets\' '
      'text', () {
    final json = written(
      Settings(
        scheme: 'nord',
        scripts: const [
          ScriptCommand(name: 'Mine', keyword: 'm', script: 'C:\\me\\m.py'),
        ],
        // Without 1Password, which the file would otherwise name as
        // taken off the usual list.
        unrecordedApps: [
          for (final app in usualUnrecordedApps)
            if (app != '1Password') app,
          'MyBank',
        ],
        snippets: const [
          Snippet(name: 'Address', keyword: 'addr', text: '1 High St'),
        ],
      ),
    );
    final settings = json['settings']! as Map<String, Object?>;
    final text = jsonEncode(json);

    expect(settings['scheme'], 'nord');
    expect(settings.containsKey('scripts'), isFalse);
    expect(text, isNot(contains('m.py')));
    expect(text, isNot(contains('MyBank')));
    expect(text, isNot(contains('1Password')));
    expect(settings['snippets'], [
      {'name': 'Address', 'keyword': 'addr'},
    ]);
    expect(text, isNot(contains('High St')));
  });

  test('keeps of each scene only its name, keyword and the kind of each '
      'step', () {
    final json = written(
      const Settings(
        scenes: [
          Scene(
            name: 'Work',
            keyword: 'wk',
            steps: ['C:\\me\\m.py', 'https://x.test/doc?token=SECRET', 'Slack'],
          ),
        ],
      ),
    );
    final settings = json['settings']! as Map<String, Object?>;
    final text = jsonEncode(json);

    expect(settings['scenes'], [
      {
        'name': 'Work',
        'keyword': 'wk',
        'steps': ['file', 'link', 'app'],
      },
    ]);
    expect(text, isNot(contains('m.py')));
    expect(text, isNot(contains('SECRET')));
    expect(text, isNot(contains('Slack')));
  });

  test('keeps no host for a web search whose address does not parse to a '
      'plain host name', () {
    final json = written(
      const Settings(
        webSearches: [
          WebSearch(
            keyword: 'amp',
            name: 'No slash',
            url: 'https://h.corp&k=AMPSECRET',
          ),
          WebSearch(
            keyword: 'gap',
            name: 'A space',
            url: 'https://h.corp SPACESECRET/x?q={query}',
          ),
          WebSearch(
            keyword: 'pct',
            name: 'Escaped',
            url: 'https://h.corp%3Fk%3DPCTSECRET/{query}',
          ),
          WebSearch(keyword: 'none', name: 'No host', url: 'h.corp/{query}'),
          WebSearch(
            keyword: 'ip',
            name: 'IPv6',
            url: 'http://[::1]:8080/s?q={query}',
          ),
        ],
      ),
    );
    final settings = json['settings']! as Map<String, Object?>;
    final text = jsonEncode(json);

    expect(settings['webSearches'], [
      {'keyword': 'amp', 'takesQuery': false},
      {'keyword': 'gap', 'takesQuery': true},
      {'keyword': 'pct', 'takesQuery': true},
      {'keyword': 'none', 'takesQuery': true},
      {'keyword': 'ip', 'host': '::1', 'takesQuery': true},
    ]);
    for (final secret in ['AMPSECRET', 'SPACESECRET', 'PCTSECRET', 'h.corp']) {
      expect(text, isNot(contains(secret)), reason: secret);
    }
  });

  test('keeps of each web search only its keyword, its host and whether it '
      'takes words', () {
    final json = written(
      const Settings(
        webSearches: [
          WebSearch(
            keyword: 'g',
            name: 'Google',
            url: 'https://www.google.com/search?q={query}',
          ),
          WebSearch(
            keyword: 'jira',
            name: 'Jira',
            url:
                'https://me:PASSWORD@jira.corp.internal/find'
                '?token=QUERYSECRET&q={query}',
          ),
          WebSearch(
            keyword: 'docs',
            name: 'Docs',
            url: 'https://docs.corp.internal/s/PATHSECRET/search/{query}',
          ),
          // A quicklink: no {query}, so the keyword alone opens it.
          WebSearch(
            keyword: 'pay',
            name: 'Payroll',
            url: 'https://pay.corp.internal/u/LINKSECRET?sid=SIDSECRET',
          ),
        ],
      ),
    );
    final settings = json['settings']! as Map<String, Object?>;
    final text = jsonEncode(json);

    expect(settings['webSearches'], [
      {'keyword': 'g', 'host': 'www.google.com', 'takesQuery': true},
      {'keyword': 'jira', 'host': 'jira.corp.internal', 'takesQuery': true},
      {'keyword': 'docs', 'host': 'docs.corp.internal', 'takesQuery': true},
      {'keyword': 'pay', 'host': 'pay.corp.internal', 'takesQuery': false},
    ]);
    for (final secret in [
      'PASSWORD',
      'QUERYSECRET',
      'PATHSECRET',
      'LINKSECRET',
      'SIDSECRET',
      '/find',
      'search?q',
    ]) {
      expect(text, isNot(contains(secret)), reason: secret);
    }
  });

  // A setting added later is left out or written by choice, not by
  // default: adding one to the settings file fails this until it is
  // listed here.
  test('writes exactly these settings', () {
    // With the settings written only when set, so those are seen too.
    final settings =
        written(
              const Settings(
                fileFolders: ['C:\\Projects'],
                notesFolder: 'C:\\Notes',
              ),
            )['settings']!
            as Map<String, Object?>;

    expect(settings.keys.toSet(), {
      'theme',
      'hotkey',
      'rankByUse',
      'checkForUpdates',
      'currencyRates',
      'scheme',
      'customSchemes',
      'webSearches',
      'webOffer',
      'clipboardHistory',
      'clipboardImages',
      'clipboardFiles',
      'snippets',
      // Whether snippets expand as typed helps with a report about it;
      // nothing typed is in the settings.
      'typedSnippets',
      'snippetPrefix',
      'scenes',
      // When scenes start by themselves helps with a report about it.
      'sceneStarts',
      'sceneStartsOn',
      'files',
      'openWindows',
      'browserTabs',
      'bookmarks',
      'browserHistory',
      'askAi',
      'askService',
      'keywords',
      'welcomed',
      'fileFolders',
      'notesFolder',
    });
  });

  test('says how the file finder is apart from what is wrong', () {
    final json = jsonDecode(
      Diagnostics.write(
        version: '9.9.9',
        os: 'windows',
        osVersion: '10.0',
        locale: 'en_GB',
        settings: const Settings(),
        problems: const {},
        fileFinder: 'Everything is answering',
      ),
    ) as Map<String, Object?>;

    expect(json['problems'], isEmpty);
    expect(json['fileFinder'], 'Everything is answering');
    expect(written(const Settings()).containsKey('fileFinder'), isFalse);
  });

  group('in the app', () {
    late Directory temp;
    late Fakes fakes;
    late ProviderContainer container;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('watson_diagnostics_test');
      fakes = Fakes()..window.hotkeyFree = false;
      container = ProviderContainer(overrides: fakes.overrides);
    });

    tearDown(() {
      container.dispose();
      temp.deleteSync(recursive: true);
    });

    BarController controller() =>
        container.read(barControllerProvider.notifier);

    Map<String, Object?> exported() => jsonDecode(
      File(controller().exportDiagnostics(temp.path)).readAsStringSync(),
    ) as Map<String, Object?>;

    test('says whether the file finder is answering', () async {
      final finder = FakeFileFinder();
      container.dispose();
      container = ProviderContainer(
        overrides: (fakes..finder = finder).overrides,
      );
      await controller().start();
      expect(exported()['fileFinder'], 'Everything is answering');
      expect(exported()['problems'], {'hotkeyTaken': isNotNull});

      // Asked, and no answer.
      finder.files = null;
      final files = container.read(filesSourceProvider)..search('f report');
      await files.answer();
      expect(exported()['fileFinder'], 'Everything is not answering');

      finder.running = false;
      expect(exported()['fileFinder'], 'Everything is not running');
    });

    test('names the files that could not be read and were set aside', () async {
      File at(String name) =>
          File('${temp.path}${Platform.pathSeparator}$name')
            ..writeAsStringSync('not what was written');
      final settingsFile = at('settings.json');
      final clipboardFile = at('clipboard.json');
      final usageFile = at('usage.json');
      container.dispose();
      container = ProviderContainer(
        overrides: Fakes(
          settingsFile: settingsFile,
          clipboardFile: clipboardFile,
          usageFile: usageFile,
        ).overrides,
      );
      await controller().start();

      final problems = exported()['problems']! as Map<String, Object?>;
      expect(problems['settingsSetAside'], '${settingsFile.path}.unreadable');
      expect(problems['clipboardSetAside'], '${clipboardFile.path}.unreadable');
      expect(problems['usageSetAside'], '${usageFile.path}.unreadable');
    });

    test('export writes this copy\'s file, and never over one there', () async {
      await controller().start();
      final first = controller().exportDiagnostics(temp.path);
      final second = controller().exportDiagnostics(temp.path);

      expect(first, endsWith('watson-diagnostics.json'));
      expect(second, endsWith('watson-diagnostics (2).json'));
      final json =
          jsonDecode(File(first).readAsStringSync()) as Map<String, Object?>;
      expect(json['watson'], watsonVersion);
      expect(json['os'], Platform.operatingSystem);
      expect((json['problems']! as Map<String, Object?>).keys, ['hotkeyTaken']);
    });
  });
}
