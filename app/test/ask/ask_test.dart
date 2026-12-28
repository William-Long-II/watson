import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/ask/asker.dart';
import 'package:watson/search/keywords.dart';
import 'package:watson/search/result.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/diagnostics.dart';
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
  SearchResult row() => state().results.single;

  const key = 'sk-ant-test-0123456789-abcd';

  Future<void> start({bool on = true, String? withKey = key}) async {
    fakes = Fakes(apps: ['Calc', 'Notepad'], now: () => DateTime(2026, 12, 1));
    if (withKey != null) fakes.keys.kept['ai-anthropic'] = withKey;
    container = ProviderContainer(overrides: fakes.overrides);
    addTearDown(container.dispose);
    await controller().start();
    if (on) container.read(settingsProvider.notifier).setAskAi(true);
    await container.read(askKeyProvider.future);
  }

  Future<void> ask(String query) async {
    controller().setQuery(query);
    await controller().run(row(), row().action);
  }

  group('nothing is sent', () {
    test('while it is off, as it is on a fresh installation', () async {
      expect(const Settings().askAi, isFalse);
      await start(on: false);

      controller().setQuery('ai what is a launcher');

      expect(state().results.where((r) => r.kind == ResultKind.ask), isEmpty);
      expect(fakes.asker.asked, isEmpty);
    });

    test('while it is on but has no key', () async {
      await start(withKey: null);

      controller().setQuery('ai what is a launcher');

      expect(state().results.where((r) => r.kind == ResultKind.ask), isEmpty);
      expect(fakes.asker.asked, isEmpty);
    });

    test('while the question is typed: only Enter sends it', () async {
      await start();

      for (final query in ['ai w', 'ai what', 'ai what is a launcher']) {
        controller().setQuery(query);
      }

      expect(row().title, 'Ask Claude');
      expect(row().subtitle, 'Enter sends “what is a launcher” to Anthropic');
      expect(row().action, isA<AskAi>());
      expect(fakes.asker.asked, isEmpty);
    });

    test('for the keyword alone', () async {
      await start();

      controller().setQuery('ai ');

      expect(row().action, isA<NoAction>());
      await controller().run(row(), row().action);
      expect(fakes.asker.asked, isEmpty);
    });
  });

  test(
    'Enter sends the words once, with the key, to the chosen model',
    () async {
      await start();

      await ask('ai  what is a launcher ');

      expect(fakes.asker.asked, [
        (
          service: AiService.anthropic,
          key: key,
          model: 'claude-haiku-5-5',
          words: 'what is a launcher',
        ),
      ]);
      expect(row().title, 'Asking Claude…');
    },
  );

  test('the model named in Settings is the one asked', () async {
    await start();
    container.read(settingsProvider.notifier).setAskModel(' claude-opus-5-6 ');

    await ask('ai hello');

    expect(fakes.asker.asked.single.model, 'claude-opus-5-6');
  });

  test('the answer comes into the row as it is written, and is pasted, '
      'copied or kept in a note once it ends', () async {
    await start();
    await ask('ai what is a launcher');

    fakes.asker.answering!.add(const AskText('A program that '));
    await pumpEventQueue();
    expect(row().title, 'A program that');
    expect(row().subtitle, 'Claude is answering…');
    expect(row().action, isA<NoAction>(), reason: 'not pasted half written');

    fakes.asker.answering!
      ..add(const AskText('opens others.\nQuickly.'))
      ..add(const AskEnd());
    await fakes.asker.answering!.close();
    await pumpEventQueue();

    expect(row().title, 'A program that opens others.');
    expect(row().preview, 'A program that opens others.\nQuickly.');
    expect(row().subtitle, contains('Claude'));
    expect(
      (row().action as PasteText).text,
      'A program that opens others.\nQuickly.',
    );
    expect(row().more.whereType<CopyText>().single.text, contains('Quickly.'));
    expect(
      row().more.whereType<EditNote>().single.text,
      'what is a launcher\n\nA program that opens others.\nQuickly.',
    );
    expect(row().remembered, isFalse);
  });

  test('half an emoji in an answer is shown as �, while an emoji whose '
      'halves came apart is whole', () async {
    await start();
    await ask('ai faces');

    fakes.asker.answering!
      ..add(const AskText('Smile \ud83d'))
      ..add(const AskText('\ude00 and half \ud83d'))
      ..add(const AskText(' of one'))
      ..add(const AskEnd());
    await fakes.asker.answering!.close();
    await pumpEventQueue();

    const shown = 'Smile 😀 and half � of one';
    expect(row().title, shown);
    expect(row().preview, shown);
    expect((row().action as PasteText).text, shown);
  });

  test('an answer that reached the limit says it was cut short', () async {
    await start();
    await ask('ai tell me everything');

    fakes.asker.answering!
      ..add(const AskText('Well'))
      ..add(const AskEnd(cutShort: true));
    await fakes.asker.answering!.close();
    await pumpEventQueue();

    expect(row().subtitle, startsWith('Cut short'));
  });

  test('a question the service would not answer says so', () async {
    await start();
    await ask('ai something');

    fakes.asker.answering!.add(const AskEnd(declined: true));
    await fakes.asker.answering!.close();
    await pumpEventQueue();

    expect(row().title, 'Claude would not answer that');
  });

  test('other words end the request and drop its answer', () async {
    await start();
    await ask('ai first question');
    fakes.asker.answering!.add(const AskText('Half'));
    await pumpEventQueue();

    controller().setQuery('ai second question');

    expect(fakes.asker.cancelled, 1);
    expect(row().title, 'Ask Claude');
    controller().setQuery('ai first question');
    expect(row().title, 'Ask Claude', reason: 'asked again only by Enter');
  });

  test('a key is never sent to another service, even while the new '
      'one\'s is still being read', () async {
    await start();
    fakes.keys.kept['ai-openai'] = 'sk-openai-key';
    fakes.keys.hold = Completer<void>();

    container.read(settingsProvider.notifier).setAskService(AiService.openai);
    controller().setQuery('ai a question');

    expect(state().results.where((r) => r.kind == ResultKind.ask), isEmpty);
    expect(fakes.asker.asked, isEmpty);

    fakes.keys.hold!.complete();
    await container.read(askKeyProvider.future);
    await pumpEventQueue();

    expect(row().title, 'Ask ChatGPT', reason: 'shown once the key is read');
    await controller().run(row(), row().action);
    expect(fakes.asker.asked.single.service, AiService.openai);
    expect(fakes.asker.asked.single.key, 'sk-openai-key');
  });

  test(
    'an answer with nothing in it says so, and offers to ask again',
    () async {
      await start();
      await ask('ai a question');

      fakes.asker.answering!.add(const AskEnd(cutShort: true));
      await fakes.asker.answering!.close();
      await pumpEventQueue();

      expect(row().title, 'Claude reached the limit before answering');
      expect(row().action.label, 'Ask again');
    },
  );

  test('turning off hides the offer at once', () async {
    await start();
    controller().setQuery('ai a question');
    expect(row().action, isA<AskAi>());

    container.read(settingsProvider.notifier).setAskAi(false);
    controller().setQuery('ai a question');

    expect(state().results.where((r) => r.kind == ResultKind.ask), isEmpty);
  });

  test('closing the bar ends the request', () async {
    await start();
    await ask('ai a question');

    await controller().dismiss();

    expect(fakes.asker.cancelled, 1);
  });

  test('turning it off ends the request', () async {
    await start();
    await ask('ai a question');

    container.read(settingsProvider.notifier).setAskAi(false);
    await container.read(askKeyProvider.future);
    controller().setQuery('ai a question');

    expect(fakes.asker.cancelled, 1);
    expect(state().results.where((r) => r.kind == ResultKind.ask), isEmpty);
  });

  group('when there is no answer', () {
    test(
      'a refused key or unknown model opens Settings at Ask an AI',
      () async {
        await start();
        await ask('ai a question');

        fakes.asker.answering!.addError(
          const AskFailure(
            'Anthropic refused the key. Check it in Settings.',
            inSettings: true,
          ),
        );
        await fakes.asker.answering!.close();
        await pumpEventQueue();

        expect(row().title, 'Anthropic refused the key. Check it in Settings.');
        expect(row().action, const TypeMatcher<RunCommand>());
        expect((row().action as RunCommand).command, BarCommand.askSettings);

        await controller().run(row(), row().action);
        expect(state().page, BarPage.settings);
        expect(container.read(settingsOpenAtProvider).section, 'ask');
      },
    );

    test('anything else offers to ask again', () async {
      await start();
      await ask('ai a question');

      fakes.asker.answering!.addError(
        const AskFailure('Anthropic is busy. Try again.'),
      );
      await fakes.asker.answering!.close();
      await pumpEventQueue();

      expect(row().title, 'Anthropic is busy. Try again.');
      expect(row().action.label, 'Ask again');

      await controller().run(row(), row().action);
      expect(fakes.asker.asked, hasLength(2));
    });

    test('what had come stays, with why the rest did not', () async {
      await start();
      await ask('ai a question');

      fakes.asker.answering!
        ..add(const AskText('The start'))
        ..addError(const AskFailure('Anthropic took too long to answer.'));
      await fakes.asker.answering!.close();
      await pumpEventQueue();

      expect(
        [for (final r in state().results) r.title],
        ['The start', 'Anthropic took too long to answer.'],
      );
    });
  });

  group('settings', () {
    test('are off, with Anthropic\'s own model, until changed', () {
      const settings = Settings();
      expect(settings.askAi, isFalse);
      expect(settings.askService, AiService.anthropic);
      expect(settings.askModelOrStandard, 'claude-haiku-5-5');
    });

    test('are saved and read back', () {
      const settings = Settings(
        askAi: true,
        askService: AiService.gemini,
        askModel: 'gemini-pro-x',
      );
      final read = Settings.fromJson(
        jsonDecode(jsonEncode(settings.toJson())) as Map<String, Object?>,
      );
      expect(read.askAi, isTrue);
      expect(read.askService, AiService.gemini);
      expect(read.askModel, 'gemini-pro-x');
    });

    test('choosing another service goes back to its own model', () async {
      await start();
      final settings = container.read(settingsProvider.notifier)
        ..setAskModel('claude-opus-5-6')
        ..setAskService(AiService.openai);
      expect(container.read(settingsProvider).askModelOrStandard, 'gpt-6-luna');
      settings.setAskModel('gpt-6-luna');
      expect(container.read(settingsProvider).askModel, isNull);
    });

    test('a settings file brought in never turns asking on', () {
      final text = SettingsFile.write(const Settings(askAi: true));
      final read = SettingsFile.read(
        text,
        current: const Settings(),
        folderExists: (_) => false,
        onMac: false,
      );
      expect(read.askAi, isFalse);
    });

    test('the switch stays on each computer; the rest is shared', () {
      expect(SettingsSync.private, contains('askAi'));
      expect(SettingsSync.private, isNot(contains('askService')));
    });

    test('no key is in the settings file, its export, the sync folder\'s '
        'file or the diagnostics', () async {
      await start();
      container.read(settingsProvider.notifier).setAskModel('claude-opus-5-6');
      final settings = container.read(settingsProvider);

      final written = [
        const JsonEncoder().convert(settings.toJson()),
        SettingsFile.write(settings),
        Diagnostics.write(
          version: '1',
          os: 'windows',
          osVersion: '11',
          locale: 'en',
          settings: settings,
          problems: const {},
        ),
      ];
      for (final text in written) {
        expect(text, isNot(contains(key)));
        expect(text.toLowerCase(), isNot(contains('apikey')));
      }
    });

    test('a key pasted as the model is not kept, and the model stays as '
        'it was', () async {
      await start();
      final settings = container.read(settingsProvider.notifier)
        ..setAskModel('claude-opus-5-6');
      for (final pasted in [
        key,
        ' sk-proj-abc123 ',
        'AIzaSyD-0123456789',
        'AQ.Ab8RN6Lq0123456789abcdefghijkl',
        'claude-opus-5-6sk-ant-api03-0123456789abcdef',
        '"sk-proj-0123456789abcdef"',
        'Bearer sk-0123456789abcdefghijklmn',
      ]) {
        settings.setAskModel(pasted);
        expect(
          container.read(settingsProvider).askModel,
          'claude-opus-5-6',
          reason: pasted,
        );
      }
    });

    test('a key as the model is never written, nor read from a file '
        'brought in or synced', () {
      const settings = Settings(askModel: key);
      final written = [
        const JsonEncoder().convert(settings.toJson()),
        SettingsFile.write(settings),
        Diagnostics.write(
          version: '1',
          os: 'windows',
          osVersion: '11',
          locale: 'en',
          settings: settings,
          problems: const {},
        ),
      ];
      for (final text in written) {
        expect(text, isNot(contains(key)));
      }
      final read = SettingsFile.read(
        '{"format": "watson-settings", "version": 1, "askModel": "$key"}',
        current: const Settings(askModel: 'claude-opus-5-6'),
        folderExists: (_) => false,
        onMac: false,
      );
      expect(read.askModel, isNot(key));
    });

    test('a newer Google key, beginning AQ., is taken for a key', () {
      expect(
        AiService.looksLikeKey('AQ.Ab8RN6Lq0123456789abcdefghijkl'),
        isTrue,
      );
    });

    test('a key pasted after a model name, a quote or Bearer is taken for '
        'a key', () {
      for (final pasted in [
        'claude-opus-5-6sk-ant-api03-0123456789abcdef',
        'gemini-3.5-flash-liteAIzaSyD-0123456789',
        '"sk-proj-0123456789abcdef"',
        'Bearer sk-0123456789abcdefghijklmn',
      ]) {
        expect(AiService.looksLikeKey(pasted), isTrue, reason: pasted);
      }
    });

    test('a model is not taken for a key', () {
      for (final model in [
        'claude-opus-5-6',
        'gpt-6-luna',
        'gemini-3.5-flash-lite',
        'skynet-7',
        'ft:gpt-6-luna:my-org:task-sorter:abc123',
      ]) {
        expect(AiService.looksLikeKey(model), isFalse, reason: model);
      }
    });
  });

  group('the keyword', () {
    test('is ai, unless something of the user\'s had it first', () {
      expect(Keywords.fromJson(null)[Keyword.ask], 'ai');
      expect(Keywords.fromJson(null, taken: {'ai'})[Keyword.ask], 'ask');
      expect(
        Keywords.fromJson({'notes': 'ai'})[Keyword.ask],
        'ask',
        reason: 'a list moved there before Ask an AI came',
      );
    });

    test('a choice of the user\'s is kept', () {
      final keywords = Keywords.fromJson({'ask': 'q'});
      expect(keywords[Keyword.ask], 'q');
      expect(keywords.toJson(), {'ask': 'q'});
    });

    test('browser history still starts on the first of its own that is '
        'free', () {
      expect(Keywords.fromJson(null)[Keyword.history], 'h');
      expect(Keywords.fromJson(null, taken: {'h'})[Keyword.history], 'hi');
    });
  });
}
