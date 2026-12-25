import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/commands/commands_source.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/search/result.dart';
import 'package:watson/state/action_runner.dart';

import '../support/fakes.dart';

void main() {
  final source = CommandsSource(clipboardHistory: true);

  List<String> titles(String query) => [
    for (final result in source.search(query)) result.title,
  ];

  test('each is found by name, as the computer it runs on calls it', () {
    expect(titles('lock'), ['Lock Screen']);
    expect(titles('sleep'), ['Sleep']);
    expect(titles('restart'), ['Restart']);
    expect(titles('shut down'), ['Shut Down']);
    expect(
      titles(Platform.isMacOS ? 'log out' : 'sign out'),
      contains(Platform.isMacOS ? 'Log Out' : 'Sign Out'),
    );
    expect(
      titles('empty'),
      contains(Platform.isWindows ? 'Empty Recycle Bin' : 'Empty Trash'),
    );
  });

  test('only by letters typed together', () {
    expect(titles('cb'), ['Clipboard History']);
    expect(titles('rst'), isNot(contains('Restart')));
    // Together, but inside a word.
    expect(titles('right'), isNot(contains('Brightness Up')));
    expect(titles('own'), isNot(contains('Shut Down')));
  });

  test('what cannot be taken back asks first; the rest do not', () {
    SearchResult row(String query) => source.search(query).first;
    final restart = row('restart');

    expect(restart.subtitle, 'Asks first');
    expect(restart.action.label, 'Restart');
    expect(restart.action.confirm, 'Enter again to restart');
    expect(row('lock').action.confirm, isNull);
    expect(row('sleep').action.confirm, isNull);
    for (final command in [
      SystemCommand.shutDown,
      SystemCommand.signOut,
      SystemCommand.emptyTrash,
    ]) {
      expect(RunSystemCommand(command).confirm, isNotNull);
    }
    expect(RunSystemCommand(SystemCommand.emptyTrash).label, 'Empty');
    expect(RunSystemCommand(SystemCommand.shutDown).label, 'Shut down');
    expect(RunSystemCommand(SystemCommand.lock).label, 'Lock');
    expect(
      RunSystemCommand(SystemCommand.signOut).label,
      Platform.isMacOS ? 'Log out' : 'Sign out',
    );
    // Not learned, so never first from habit.
    expect(restart.remembered, isFalse);
    expect(row('lock').remembered, isTrue);
  });

  test('the sound and dark mode are found by name, and done at once', () {
    expect(titles('mute'), ['Mute Sound']);
    expect(titles('unmute'), ['Unmute Sound']);
    expect(titles('dark'), ['Dark Mode']);
    expect(titles('light m'), ['Light Mode']);
    expect(titles('volume'), ['Volume Up', 'Volume Down']);
    expect(titles('bright'), ['Brightness Up', 'Brightness Down']);
    for (final query in ['mute', 'dark', 'volume up']) {
      final row = source.search(query).first;
      expect(row.action.confirm, isNull, reason: query);
      expect(row.remembered, isTrue, reason: query);
    }
    expect(
      source.search('volume up').first.subtitle,
      'Or type volume and a number',
    );
  });

  test('a level is set to the number typed after its name', () {
    SetLevel? asked(String query) => switch (source.search(query)) {
      [SearchResult(action: final SetLevel action), ...] => action,
      _ => null,
    };

    expect(titles('volume 40'), ['Volume 40%']);
    expect(asked('volume 40')?.to, 40);
    expect(asked('vol 0')?.to, 0);
    expect(asked('brightness 100%')?.to, 100);
    expect(asked('bri 70')?.level, Level.brightness);
    expect(source.search('bri 70').first.action.label, 'Set');
    // Too short to say which, or past the top.
    expect(asked('vo 40'), isNull);
    expect(asked('volume 101'), isNull);
    // What was typed, so not kept under Recent.
    expect(source.search('volume 40').first.remembered, isFalse);
  });

  group('sound outputs', () {
    final outputs = CommandsSource(
      clipboardHistory: false,
      outputs: () => const [
        SoundOutput(id: 'a', name: 'Speakers (Realtek)', inUse: true),
        SoundOutput(id: 'b', name: 'Headphones (WH-1000XM4)'),
      ],
    );
    List<String> found(String query) => [
      for (final result in outputs.search(query))
        if (result.action is UseSoundOutput) result.title,
    ];

    test('all are listed for "sound" or "output"', () {
      expect(found('sound'), ['Speakers (Realtek)', 'Headphones (WH-1000XM4)']);
      expect(found('output'), hasLength(2));
      expect(found('sound output'), hasLength(2));
      expect(found('out'), hasLength(2));
    });

    test('one is found by the start of a word of its name', () {
      expect(found('head'), ['Headphones (WH-1000XM4)']);
      expect(found('output spea'), ['Speakers (Realtek)']);
      expect(found('realtek'), ['Speakers (Realtek)']);
      expect(found('output phones'), isEmpty);
      expect(found('eakers'), isEmpty);
    });

    test('what is typed is divided into words as the name is', () {
      final more = CommandsSource(
        clipboardHistory: false,
        outputs: () => const [
          SoundOutput(id: 'b', name: 'Headphones (WH-1000XM4)'),
          SoundOutput(id: 'c', name: 'S/PDIF-Ausgang'),
        ],
      );
      List<String> named(String query) => [
        for (final result in more.search(query))
          if (result.action is UseSoundOutput) result.title,
      ];

      for (final typed in ['wh-1000', 'wh-1000xm4', '(wh', 'sound wh-1000']) {
        expect(named(typed), ['Headphones (WH-1000XM4)'], reason: typed);
      }
      expect(named('s/pdif'), ['S/PDIF-Ausgang']);
      expect(named('pdif-aus'), ['S/PDIF-Ausgang']);
      // Nothing but marks begins no word.
      expect(named('('), isEmpty);
      expect(named('sound -'), isEmpty);
    });

    test('the one in use says so, and Enter uses the one chosen', () {
      final [speakers, headphones] = [
        for (final result in outputs.search('sound'))
          if (result.action is UseSoundOutput) result,
      ];
      expect(speakers.subtitle, 'Sound output, in use');
      expect(headphones.subtitle, 'Sound output');
      expect((headphones.action as UseSoundOutput).id, 'b');
      expect(headphones.action.label, 'Use');
    });
  });

  group('a level moved up or down', () {
    late Fakes fakes;
    late ProviderContainer container;
    setUp(() {
      fakes = Fakes();
      container = ProviderContainer(overrides: fakes.overrides);
    });
    tearDown(() => container.dispose());
    Future<void> run(OutwardAction action) =>
        container.read(actionRunnerProvider).run(action);

    test('stops at the top and the bottom', () async {
      fakes.system.levels[Level.volume] = 95;
      await run(const SetLevel(Level.volume, by: CommandsSource.step));
      expect(fakes.system.levels[Level.volume], 100);
      fakes.system.levels[Level.brightness] = 4;
      await run(const SetLevel(Level.brightness, by: -CommandsSource.step));
      expect(fakes.system.levels[Level.brightness], 0);
    });

    test('is left alone where it is not known', () async {
      await run(const SetLevel(Level.brightness, by: CommandsSource.step));
      expect(fakes.system.levels, isEmpty);
      await run(const SetLevel(Level.brightness, to: 30));
      expect(fakes.system.levels[Level.brightness], 30);
    });
  });
}
