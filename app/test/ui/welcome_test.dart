import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/search/keywords.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/settings.dart';
import 'package:watson/ui/app.dart';
import 'package:watson/ui/settings/controls.dart';
import 'package:watson/web/web_search.dart';

import '../support/fakes.dart';

void main() {
  late ProviderContainer container;

  /// Watson started with [settings], as the runner would show it.
  Future<Fakes> pumpApp(WidgetTester tester, Settings settings) async {
    tester.view.physicalSize = const Size(720, 468);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final fakes = Fakes(apps: ['Calc', 'Paint']);
    fakes.settings.write(settings);
    container = ProviderContainer(overrides: fakes.overrides);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const WatsonApp()),
    );
    await container.read(barControllerProvider.notifier).start();
    if (fakes.window.shows > 0) {
      fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
    }
    await tester.pumpAndSettle();
    return fakes;
  }

  Future<void> press(WidgetTester tester, String label) async {
    await tester.tap(find.widgetWithText(SettingsButton, label));
    await tester.pumpAndSettle();
  }

  const fresh = Settings(webOffer: false, welcomed: false);

  testWidgets('a new installation opens on the welcome, once', (tester) async {
    final fakes = await pumpApp(tester, fresh);

    expect(fakes.window.shows, 1);
    expect(find.text('Welcome to Watson'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    // Recorded at once, so a second launch goes straight to the bar.
    expect(fakes.settings.read().welcomed, isTrue);
  });

  testWidgets('one that has settings already is not shown it', (tester) async {
    final fakes = await pumpApp(tester, const Settings(webOffer: false));

    expect(fakes.window.shows, 0);
    expect(find.text('Welcome to Watson'), findsNothing);
  });

  testWidgets('Next goes through the steps and Done leaves for the bar', (
    tester,
  ) async {
    await pumpApp(tester, fresh);
    expect(find.text('1 of 3'), findsOneWidget);
    expect(find.text('Open Watson'), findsOneWidget);

    await press(tester, 'Next');
    expect(find.text('What to type'), findsOneWidget);
    expect(find.text('Clipboard history'), findsOneWidget);
    expect(find.text('Search Google'), findsOneWidget);

    await press(tester, 'Next');
    expect(find.text('Where files are found'), findsOneWidget);
    expect(find.text('Add a folder'), findsOneWidget);
    expect(find.widgetWithText(SettingsButton, 'Skip'), findsNothing);

    await press(tester, 'Back');
    expect(find.text('What to type'), findsOneWidget);
    await press(tester, 'Next');

    await press(tester, 'Done');
    expect(find.byType(TextField), findsOneWidget);
    expect(container.read(barControllerProvider).page, BarPage.search);
  });

  testWidgets('a quicklink is shown as opened by its keyword alone', (
    tester,
  ) async {
    await pumpApp(
      tester,
      Settings(
        webOffer: false,
        welcomed: false,
        webSearches: [
          const WebSearch(
            keyword: 'mail',
            name: 'Mail',
            url: 'https://mail.example.com/inbox',
          ),
          ...WebSearch.defaults,
        ],
      ),
    );
    await press(tester, 'Next');

    expect(find.text('Open Mail'), findsOneWidget);
    expect(find.text('The keyword alone opens it.'), findsOneWidget);
    expect(find.text('Search Mail'), findsNothing);
    expect(find.text('Search Google'), findsOneWidget);
  });

  testWidgets('Skip and Esc both leave for the bar', (tester) async {
    await pumpApp(tester, fresh);
    await press(tester, 'Skip');
    expect(find.byType(TextField), findsOneWidget);

    container.read(barControllerProvider.notifier).openWelcome();
    await tester.pumpAndSettle();
    expect(find.text('Welcome to Watson'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('it stays up while another window has focus', (tester) async {
    final fakes = await pumpApp(tester, fresh);

    fakes.window.emit(const BarBlurred());
    await tester.pumpAndSettle();

    expect(fakes.window.hides, 0);
    expect(find.text('Welcome to Watson'), findsOneWidget);
  });

  testWidgets('a folder can be added from it', (tester) async {
    final fakes = await pumpApp(tester, fresh);
    await press(tester, 'Next');
    await press(tester, 'Next');

    fakes.folders.choice = r'D:\Work';
    await press(tester, 'Choose…');

    expect(container.read(settingsProvider).fileFolders, contains(r'D:\Work'));
  });

  testWidgets('it lists the keywords as they are now', (tester) async {
    await pumpApp(
      tester,
      Settings(
        webOffer: false,
        welcomed: false,
        keywords: const Keywords().change(Keyword.clipboard, 'clip'),
      ),
    );
    await press(tester, 'Next');

    expect(find.widgetWithText(KeyCap, 'clip'), findsOneWidget);
  });

  testWidgets('About in Settings shows it again', (tester) async {
    await pumpApp(tester, const Settings(webOffer: false));
    container.read(barControllerProvider.notifier).openSettings();
    await tester.pumpAndSettle();
    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();

    await press(tester, 'Show again');

    expect(find.text('Welcome to Watson'), findsOneWidget);
  });
}
