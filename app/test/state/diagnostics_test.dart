import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/scripts/script_command.dart';
import 'package:watson/snippets/snippet.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/diagnostics.dart';
import 'package:watson/state/settings.dart';
import 'package:watson/version.dart';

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
      const Settings(
        scheme: 'nord',
        scripts: [
          ScriptCommand(name: 'Mine', keyword: 'm', script: 'C:\\me\\m.py'),
        ],
        unrecordedApps: ['Bitwarden', 'MyBank'],
        snippets: [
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
    expect(settings['snippets'], [
      {'name': 'Address', 'keyword': 'addr'},
    ]);
    expect(text, isNot(contains('High St')));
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
