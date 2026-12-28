import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watson/ask/asker.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/providers.dart';
import 'package:watson/state/settings.dart';
import 'package:watson/ui/app.dart';
import 'package:watson/ui/settings/controls.dart';

import '../support/fakes.dart';

void main() {
  late ProviderContainer container;
  late Fakes fakes;

  const key = 'sk-ant-secret-0123456789-abcd';

  /// The bar, shown, with Settings opened at Ask an AI, as a refused
  /// key's row opens it.
  Future<void> pumpAsk(WidgetTester tester) async {
    tester.view.physicalSize = const Size(720, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    fakes = Fakes(apps: ['Calc']);
    container = ProviderContainer(overrides: fakes.overrides);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const WatsonApp()),
    );
    await container.read(barControllerProvider.notifier).start();
    fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
    await tester.pumpAndSettle();
    container.read(barControllerProvider.notifier).openSettings(at: 'ask');
    await tester.pumpAndSettle();
  }

  Finder field(String hint) => find.byWidgetPredicate(
    (widget) => widget is SettingsInput && widget.hint == hint,
  );

  Future<void> tapButton(WidgetTester tester, String label) async {
    final button = find
        .byWidgetPredicate(
          (widget) => widget is SettingsButton && widget.label == label,
        )
        .first;
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets('opens at Ask an AI, which is off', (tester) async {
    await pumpAsk(tester);

    final toggle = tester.widget<SettingsSwitch>(
      find.byWidgetPredicate(
        (widget) => widget is SettingsSwitch && widget.label == 'Ask an AI',
      ),
    );
    expect(toggle.value, isFalse);
    expect(find.text('Claude, from Anthropic'), findsOneWidget);
  });

  testWidgets('turned on with no key, it asks for one', (tester) async {
    await pumpAsk(tester);

    container.read(settingsProvider.notifier).setAskAi(true);
    await tester.pumpAndSettle();

    expect(find.text('Add a key below to start.'), findsOneWidget);
  });

  testWidgets('a key is kept in the key store, never in the settings, and '
      'only its end is shown', (tester) async {
    await pumpAsk(tester);

    await tester.enterText(
      find.descendant(
        of: field('Paste your Anthropic key'),
        matching: find.byType(TextField),
      ),
      '  $key ',
    );
    final typed = tester.widget<TextField>(
      find.descendant(
        of: field('Paste your Anthropic key'),
        matching: find.byType(TextField),
      ),
    );
    expect(typed.obscureText, isTrue);
    await tapButton(tester, 'Save');

    expect(fakes.keys.kept, {'ai-anthropic': key});
    expect(find.text('Key saved'), findsOneWidget);
    expect(find.textContaining('Ends in abcd.'), findsOneWidget);
    expect(find.textContaining(key), findsNothing);
    expect(
      jsonEncode(container.read(settingsProvider).toJson()),
      isNot(contains(key)),
    );
  });

  testWidgets('a key with a space or other odd letter in it is refused', (
    tester,
  ) async {
    await pumpAsk(tester);

    await tester.enterText(
      find.descendant(
        of: field('Paste your Anthropic key'),
        matching: find.byType(TextField),
      ),
      'sk-ant one\u200btwo',
    );
    await tapButton(tester, 'Save');

    expect(fakes.keys.kept, isEmpty);
    expect(find.textContaining('with no spaces'), findsOneWidget);
  });

  testWidgets('a key removed is gone from the key store', (tester) async {
    await pumpAsk(tester);
    fakes.keys.kept['ai-anthropic'] = key;
    container.invalidate(savedKeyProvider(AiService.anthropic));
    await tester.pumpAndSettle();

    await tapButton(tester, 'Remove key');

    expect(fakes.keys.kept, isEmpty);
    expect(field('Paste your Anthropic key'), findsOneWidget);
  });

  testWidgets('a key that could not be kept says why', (tester) async {
    await pumpAsk(tester);
    fakes.keys.failure = const KeyStoreFailure(
      'This computer has no keyring to keep it safely in.',
    );

    await tester.enterText(
      find.descendant(
        of: field('Paste your Anthropic key'),
        matching: find.byType(TextField),
      ),
      key,
    );
    await tapButton(tester, 'Save');

    expect(fakes.keys.kept, isEmpty);
    expect(
      find.text('This computer has no keyring to keep it safely in.'),
      findsOneWidget,
    );
  });

  testWidgets('each service has its own key and model', (tester) async {
    await pumpAsk(tester);
    fakes.keys.kept['ai-anthropic'] = key;
    container.invalidate(savedKeyProvider(AiService.anthropic));
    await tester.pumpAndSettle();

    await tapButton(tester, 'Use');
    // The first "Use" is OpenAI's, the second in the list.
    expect(container.read(settingsProvider).askService, AiService.openai);
    expect(find.text('OPENAI KEY'), findsOneWidget);
    expect(field('Paste your OpenAI key'), findsOneWidget);
    expect(field('gpt-6-luna'), findsOneWidget);
    expect(fakes.keys.kept, {'ai-anthropic': key});
  });

  Finder keyField(String company) => find.descendant(
    of: field('Paste your $company key'),
    matching: find.byType(TextField),
  );

  String textIn(Finder finder) =>
      (finder.evaluate().single.widget as TextField).controller!.text;

  testWidgets('a key typed for one service is never saved for another '
      'chosen here', (tester) async {
    await pumpAsk(tester);

    await tester.enterText(keyField('Anthropic'), key);
    await tapButton(tester, 'Use');
    expect(container.read(settingsProvider).askService, AiService.openai);
    await tapButton(tester, 'Save');

    expect(fakes.keys.kept, isEmpty);
    expect(textIn(keyField('OpenAI')), isEmpty);
  });

  testWidgets('a key typed for one service is never saved for another '
      'chosen on another computer, whose model is shown', (tester) async {
    await pumpAsk(tester);

    await tester.enterText(keyField('Anthropic'), key);
    final settings = container.read(settingsProvider.notifier);
    settings.replace(
      container
          .read(settingsProvider)
          .copyWith(askService: AiService.gemini, askModel: 'gemini-9-pro'),
    );
    await tester.pumpAndSettle();
    await tapButton(tester, 'Save');

    expect(fakes.keys.kept, isEmpty);
    expect(textIn(keyField('Google')), isEmpty);
    expect(
      textIn(
        find.descendant(
          of: field('gemini-3.5-flash-lite'),
          matching: find.byType(TextField),
        ),
      ),
      'gemini-9-pro',
    );
  });

  /// Ctrl+Z in the key field, then Save.
  Future<void> undoAndSave(WidgetTester tester, String company) async {
    await tester.tap(keyField(company));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    await tapButton(tester, 'Save');
  }

  testWidgets('undo does not bring back a key typed for the service before '
      'one chosen here', (tester) async {
    await pumpAsk(tester);

    await tester.enterText(keyField('Anthropic'), key);
    // Past the undo history's pause, so the typed key is in it.
    await tester.pump(const Duration(seconds: 1));
    await tapButton(tester, 'Use');
    await undoAndSave(tester, 'OpenAI');

    expect(fakes.keys.kept, isEmpty);
    expect(textIn(keyField('OpenAI')), isEmpty);
  });

  testWidgets('undo does not bring back a key typed for the service before '
      'one chosen on another computer', (tester) async {
    await pumpAsk(tester);

    await tester.enterText(keyField('Anthropic'), key);
    await tester.pump(const Duration(seconds: 1));
    container
        .read(settingsProvider.notifier)
        .replace(
          container
              .read(settingsProvider)
              .copyWith(askService: AiService.gemini),
        );
    await tester.pumpAndSettle();
    await undoAndSave(tester, 'Google');

    expect(fakes.keys.kept, isEmpty);
    expect(textIn(keyField('Google')), isEmpty);
  });

  testWidgets('a key pasted as the model says why it is not kept', (
    tester,
  ) async {
    await pumpAsk(tester);
    final model = find.descendant(
      of: field('claude-haiku-5-5'),
      matching: find.byType(TextField),
    );

    await tester.enterText(model, key);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).askModel, isNull);
    expect(
      find.text(
        'This is a key, not a model, so it is not kept. A key goes under '
        'Anthropic key above.',
      ),
      findsOneWidget,
    );

    await tester.enterText(model, 'claude-opus-5-6');
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).askModel, 'claude-opus-5-6');
    expect(find.textContaining('This is a key'), findsNothing);
  });

  testWidgets('a key saved while Settings is closed is still the one in '
      'use', (tester) async {
    await pumpAsk(tester);
    expect(
      await container.read(savedKeyProvider(AiService.anthropic).future),
      isNull,
    );
    final hold = fakes.keys.holdChanges = Completer<void>();

    await tester.enterText(keyField('Anthropic'), key);
    await tapButton(tester, 'Save');
    container.read(barControllerProvider.notifier).closeSettings();
    await tester.pumpAndSettle();
    hold.complete();
    await tester.pumpAndSettle();

    expect(fakes.keys.kept, {'ai-anthropic': key});
    expect(
      await container.read(savedKeyProvider(AiService.anthropic).future),
      key,
    );
  });

  testWidgets('a key removed while Settings is closed is no longer in use', (
    tester,
  ) async {
    await pumpAsk(tester);
    fakes.keys.kept['ai-anthropic'] = key;
    container.invalidate(savedKeyProvider(AiService.anthropic));
    await tester.pumpAndSettle();
    expect(
      await container.read(savedKeyProvider(AiService.anthropic).future),
      key,
    );
    final hold = fakes.keys.holdChanges = Completer<void>();

    await tapButton(tester, 'Remove key');
    container.read(barControllerProvider.notifier).closeSettings();
    await tester.pumpAndSettle();
    hold.complete();
    await tester.pumpAndSettle();

    expect(fakes.keys.kept, isEmpty);
    expect(
      await container.read(savedKeyProvider(AiService.anthropic).future),
      isNull,
    );
  });
}
