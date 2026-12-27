import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watson/clipboard/unrecorded_apps.dart';
import 'package:watson/files/files_source.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/scenes/scene.dart';
import 'package:watson/snippets/snippet.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/providers.dart';
import 'package:watson/state/settings.dart';
import 'package:watson/state/settings_file.dart';
import 'package:watson/ui/app.dart';
import 'package:watson/ui/schemes.dart';
import 'package:watson/ui/settings/controls.dart';
import 'package:watson/ui/settings/unrecorded_apps_group.dart';
import 'package:watson/ui/theme.dart';
import 'package:watson/web/web_search.dart';

import '../support/fakes.dart';

void main() {
  late ProviderContainer container;

  /// The bar, shown, with Settings opened by its shortcut.
  Future<Fakes> pumpSettings(
    WidgetTester tester, {
    FileFinder? finder,
    File? clipboardFile,
  }) async {
    tester.view.physicalSize = const Size(720, 468);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final fakes = Fakes(apps: ['Calc', 'Paint'], clipboardFile: clipboardFile)
      ..finder = finder;
    container = ProviderContainer(overrides: fakes.overrides);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const WatsonApp()),
    );
    await container.read(barControllerProvider.notifier).start();
    fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.comma);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    return fakes;
  }

  Finder switchFor(String label) => find.byWidgetPredicate(
    (widget) => widget is SettingsSwitch && widget.label == label,
  );

  testWidgets('Ctrl+comma opens Settings and Esc goes back to search', (
    tester,
  ) async {
    await pumpSettings(tester);
    expect(find.text('Start at sign-in'), findsOneWidget);
    // The bar's search field is gone while Settings shows.
    final search = find.descendant(
      of: find.byType(BareField),
      matching: find.byType(TextField),
    );
    expect(search, findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(search, findsOneWidget);
    final field = tester.widget<TextField>(search);
    expect(field.focusNode!.hasFocus, isTrue);
  });

  testWidgets('the gear in the footer opens Settings', (tester) async {
    await pumpSettings(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('Settings'));
    await tester.pumpAndSettle();

    expect(find.text('Start at sign-in'), findsOneWidget);
  });

  testWidgets('the sign-in switch changes what the OS holds', (tester) async {
    final fakes = await pumpSettings(tester);

    await tester.tap(switchFor('Start at sign-in'));
    await tester.pumpAndSettle();

    expect(fakes.signIn.enabled, isTrue);
    expect(
      tester.widget<SettingsSwitch>(switchFor('Start at sign-in')).value,
      isTrue,
    );
  });

  testWidgets('the currency switch stops fetching rates', (tester) async {
    final fakes = await pumpSettings(tester);

    await tester.ensureVisible(switchFor('Currency conversion'));
    await tester.tap(switchFor('Currency conversion'));
    await tester.pumpAndSettle();

    expect(fakes.settings.read().currencyRates, isFalse);
  });

  testWidgets('a new hotkey is typed into the recorder', (tester) async {
    final fakes = await pumpSettings(tester);

    await tester.tap(find.text(Hotkey.altSpace.label));
    await tester.pump();
    expect(find.text('Press keys…'), findsOneWidget);
    expect(fakes.window.hotkeys.last, isNull, reason: 'old hotkey let go');

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(find.text('Ctrl+K'), findsOneWidget);
    expect(fakes.settings.read().hotkey, isNot(Hotkey.altSpace));
    expect(container.read(settingsProvider).hotkey.label, 'Ctrl+K');
  });

  testWidgets('Esc while recording keeps the hotkey and stays in Settings', (
    tester,
  ) async {
    final fakes = await pumpSettings(tester);
    await tester.tap(find.text(Hotkey.altSpace.label));
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(find.text(Hotkey.altSpace.label), findsOneWidget);
    expect(find.text('Start at sign-in'), findsOneWidget);
    expect(fakes.window.hotkeys.last, Hotkey.altSpace);
  });

  testWidgets('a hotkey another app holds is reported and not kept', (
    tester,
  ) async {
    final fakes = await pumpSettings(tester);
    fakes.window.taken.add(const Hotkey(ctrl: true, key: 'K'));
    await tester.tap(find.text(Hotkey.altSpace.label));
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Ctrl+K is used by another app. Still using ${Hotkey.altSpace.label}.',
      ),
      findsOneWidget,
    );
    expect(find.text(Hotkey.altSpace.label), findsOneWidget);
  });

  testWidgets('choosing Dark turns the window dark', (tester) async {
    await pumpSettings(tester);

    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();

    expect(container.read(settingsProvider).theme, ThemeChoice.dark);
    final context = tester.element(find.text('Dark'));
    expect(Theme.of(context).brightness, Brightness.dark);
  });

  testWidgets('a colour scheme recolours the window and is saved', (
    tester,
  ) async {
    final fakes = await pumpSettings(tester);
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Nord'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nord'));
    await tester.pumpAndSettle();

    expect(fakes.settings.read().scheme, 'nord');
    final palette = Palette.of(tester.element(find.text('Nord')));
    expect(palette.accent, const Color(0xFF88C0D0));
  });

  testWidgets('choosing a theme again leaves a colour scheme', (tester) async {
    final fakes = await pumpSettings(tester);
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Nord'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nord'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Dark'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();

    expect(fakes.settings.read().scheme, 'watson');
    final palette = Palette.of(tester.element(find.text('Dark')));
    expect(palette.surface, Palette.dark.surface);
  });

  testWidgets('every scheme is offered', (tester) async {
    await pumpSettings(tester);
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();

    for (final scheme in Scheme.all) {
      expect(find.text(scheme.name, skipOffstage: false), findsOneWidget);
    }
  });

  testWidgets('dragging the sidebar moves the window', (tester) async {
    final fakes = await pumpSettings(tester);

    await tester.drag(find.text('Settings'), const Offset(40, 30));

    expect(fakes.window.drags, 1);
  });

  testWidgets('a web search is added, used and removed', (tester) async {
    final fakes = await pumpSettings(tester);
    await tester.tap(find.text('Web searches'));
    await tester.pumpAndSettle();
    expect(find.text('Wikipedia', skipOffstage: false), findsOneWidget);

    final fields = find.byType(TextField, skipOffstage: false);
    await tester.ensureVisible(fields.at(2));
    await tester.pumpAndSettle();
    await tester.enterText(fields.at(0), 'so');
    await tester.enterText(fields.at(1), 'Stack Overflow');
    await tester.enterText(fields.at(2), 'stackoverflow.com/search?q={query}');
    // Typing scrolls the field into view; let that finish first.
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(
      find.text('The address must start with https:// or http://.'),
      findsOneWidget,
    );

    await tester.enterText(
      fields.at(2),
      'https://stackoverflow.com/search?q={query}',
    );
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(fakes.settings.read().webSearches.last.keyword, 'so');

    final remove = find.bySemanticsLabel('Remove Stack Overflow');
    await tester.ensureVisible(remove);
    await tester.pumpAndSettle();
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(
      fakes.settings.read().webSearches,
      hasLength(WebSearch.defaults.length),
    );
  });

  testWidgets('a quicklink and a scene or snippet cannot share a keyword', (
    tester,
  ) async {
    final fakes = await pumpSettings(tester);
    container.read(settingsProvider.notifier)
      ..setScenes([
        const Scene(name: 'Work', keyword: 'mail', steps: ['Calc']),
      ])
      ..setWebSearches([
        const WebSearch(
          keyword: 'inbox',
          name: 'Inbox',
          url: 'https://mail.example.com/inbox',
        ),
      ]);
    await tester.tap(find.text('Web searches'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Put {query} where the words go, or leave it out to open the page '
        'by its keyword alone.',
        skipOffstage: false,
      ),
      findsOneWidget,
    );

    var fields = find.byType(TextField, skipOffstage: false);
    await tester.ensureVisible(fields.at(2));
    await tester.pumpAndSettle();
    await tester.enterText(fields.at(0), 'mail');
    await tester.enterText(fields.at(1), 'Mail');
    await tester.enterText(fields.at(2), 'https://mail.example.com/');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(
      find.text('“mail” is already the keyword for a scene or snippet.'),
      findsOneWidget,
    );
    expect(fakes.settings.read().webSearches, hasLength(1));

    await tester.tap(find.text('Snippets'));
    await tester.pumpAndSettle();
    fields = find.byType(TextField, skipOffstage: false);
    await tester.enterText(fields.at(0), 'inbox');
    await tester.enterText(fields.at(1), 'Inbox');
    await tester.enterText(fields.at(2), 'Hello');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.textContaining('“inbox” already means'), findsOneWidget);
    expect(fakes.settings.read().snippets, isEmpty);
  });

  testWidgets('a quicklink cannot take a snippet\'s keyword, nor a scene a '
      'quicklink\'s', (tester) async {
    final fakes = await pumpSettings(tester);
    container.read(settingsProvider.notifier)
      ..setSnippets([
        const Snippet(keyword: 'mail', name: 'Mail', text: 'Hello'),
      ])
      ..setWebSearches([
        const WebSearch(
          keyword: 'inbox',
          name: 'Inbox',
          url: 'https://mail.example.com/inbox',
        ),
      ]);
    await tester.tap(find.text('Web searches'));
    await tester.pumpAndSettle();

    var fields = find.byType(TextField, skipOffstage: false);
    await tester.ensureVisible(fields.at(2));
    await tester.pumpAndSettle();
    await tester.enterText(fields.at(0), 'mail');
    await tester.enterText(fields.at(1), 'Mail');
    await tester.enterText(fields.at(2), 'https://mail.example.com/');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(
      find.text('“mail” is already the keyword for a scene or snippet.'),
      findsOneWidget,
    );
    expect(fakes.settings.read().webSearches, hasLength(1));

    await tester.tap(find.text('Scenes'));
    await tester.pumpAndSettle();
    fields = find.byType(TextField, skipOffstage: false);
    await tester.enterText(fields.at(0), 'inbox');
    await tester.enterText(fields.at(1), 'Inbox');
    await tester.enterText(fields.at(2), 'Calc');
    await tester.pump();
    await tester.ensureVisible(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.textContaining('“inbox” already means'), findsOneWidget);
    expect(fakes.settings.read().scenes, isEmpty);
  });

  testWidgets('a snippet is added, changed and removed', (tester) async {
    final fakes = await pumpSettings(tester);
    await tester.tap(find.text('Snippets'));
    await tester.pumpAndSettle();
    expect(find.text('No snippets'), findsOneWidget);

    final fields = find.byType(TextField, skipOffstage: false);
    await tester.enterText(fields.at(0), 'Sig');
    await tester.enterText(fields.at(1), 'Signature');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('Give it some text to paste.'), findsOneWidget);

    await tester.enterText(fields.at(2), 'Kind regards,\nSam');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    final added = fakes.settings.read().snippets.single;
    expect((added.keyword, added.name), ('sig', 'Signature'));
    expect(added.text, 'Kind regards,\nSam');

    await tester.tap(find.bySemanticsLabel('Change Signature'));
    await tester.pumpAndSettle();
    await tester.enterText(fields.at(1), 'Sign-off');
    await tester.ensureVisible(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(fakes.settings.read().snippets.single.name, 'Sign-off');

    await tester.tap(find.bySemanticsLabel('Remove Sign-off'));
    await tester.pumpAndSettle();
    expect(fakes.settings.read().snippets, isEmpty);
  });

  testWidgets(
    'a folder is chosen, removed and the usual ones restored',
    skip: !Platform.isWindows,
    (tester) async {
      final fakes = await pumpSettings(tester);
      await tester.tap(find.text('Files'));
      await tester.pumpAndSettle();
      expect(find.text('C:\\Users\\sam\\Documents'), findsOneWidget);

      fakes.folders.choice = 'D:\\Work';
      await tester.ensureVisible(find.text('Choose…'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose…'));
      await tester.pumpAndSettle();
      expect(fakes.settings.read().fileFolders, [
        'C:\\Users\\sam\\Documents',
        'C:\\Users\\sam\\Desktop',
        'D:\\Work',
      ]);
      expect(fakes.files.scans.last, hasLength(3));

      // Closing the dialog, or choosing a folder already there, adds none.
      await tester.tap(find.text('Choose…'));
      fakes.folders.choice = null;
      await tester.tap(find.text('Choose…'));
      await tester.pumpAndSettle();
      expect(fakes.settings.read().fileFolders, hasLength(3));

      final remove = find.bySemanticsLabel('Remove Documents');
      await tester.ensureVisible(remove);
      await tester.pumpAndSettle();
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(fakes.settings.read().fileFolders, [
        'C:\\Users\\sam\\Desktop',
        'D:\\Work',
      ]);

      await tester.ensureVisible(find.text('Restore'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();
      expect(fakes.settings.read().fileFolders, hasLength(2));
      expect(find.text('Work'), findsNothing);
    },
  );

  testWidgets('Files says whether Everything is in use', (tester) async {
    final finder = FakeFileFinder();
    await pumpSettings(tester, finder: finder);
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    expect(find.text('Found with Everything'), findsOneWidget);
    expect(
      find.textContaining('Files on every disk are found'),
      findsOneWidget,
    );

    // Asked, and no answer: the walk for a while, and said so.
    finder.files = null;
    final files = container.read(filesSourceProvider)..search('f report');
    await tester.runAsync(files.answer);
    await tester.tap(find.text('General'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    expect(find.text('Everything is not answering'), findsOneWidget);

    finder.running = false;
    await tester.tap(find.text('General'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    expect(find.text('Everything is not running'), findsOneWidget);
  });

  testWidgets('Files says where a finder looks', (tester) async {
    final finder = FakeFileFinder()
      ..name = 'Spotlight'
      ..reach = 'in your home folder';
    await pumpSettings(tester, finder: finder);
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    expect(find.text('Found with Spotlight'), findsOneWidget);
    expect(
      find.textContaining('Files in your home folder are found'),
      findsOneWidget,
    );
  });

  testWidgets('Files says nothing of a finder where there is none', (
    tester,
  ) async {
    await pumpSettings(tester);
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    expect(find.text('0 files and folders found'), findsOneWidget);
    expect(find.textContaining('Everything'), findsNothing);
  });

  testWidgets('turning files off hides the folders', (tester) async {
    final fakes = await pumpSettings(tester);
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    expect(find.text('0 files and folders found'), findsOneWidget);

    await tester.tap(switchFor('Find files'));
    await tester.pumpAndSettle();

    expect(fakes.settings.read().files, isFalse);
    expect(find.text('Choose…'), findsNothing);
  });

  testWidgets('General counts the apps and looks for them again', (
    tester,
  ) async {
    final fakes = await pumpSettings(tester);
    final known = fakes.catalog.names.length;
    expect(find.text('$known apps found'), findsOneWidget);

    fakes.catalog.names = [...fakes.catalog.names, 'Just Installed'];
    await tester.ensureVisible(find.text('Look again'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Look again'));
    await tester.pumpAndSettle();

    expect(find.text('${known + 1} apps found'), findsOneWidget);
  });

  testWidgets('Clear forgets what was opened', (tester) async {
    final fakes = await pumpSettings(tester);
    fakes.usage.record('app:c:\\apps\\paint.lnk');

    await tester.ensureVisible(find.text('Clear'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pump();

    expect(fakes.usage.isEmpty, isTrue);
    expect(find.text('Cleared'), findsOneWidget);
  });

  testWidgets('apps never recorded from can be removed, added and restored, '
      'and Restore keeps the added ones', (tester) async {
    final fakes = await pumpSettings(tester);
    List<String> apps() => fakes.settings.read().unrecordedApps;
    final remove = find.bySemanticsLabel('Remove KeePassXC');

    await tester.ensureVisible(remove);
    await tester.pumpAndSettle();
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(apps(), isNot(contains('KeePassXC')));

    final field = find.widgetWithText(TextField, 'App name');
    await tester.ensureVisible(field);
    await tester.enterText(field, '  Vault  ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(apps().last, 'Vault');

    // One already listed, by another spelling, is not added twice.
    await tester.enterText(field, 'bit warden');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(apps().where((app) => app.contains('it')), ['Bitwarden']);
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);

    // The Add button adds as Enter does.
    await tester.enterText(field, 'Strongbox Beta');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(apps().last, 'Strongbox Beta');

    await tester.ensureVisible(find.text('Restore').last);
    await tester.tap(find.text('Restore').last);
    await tester.pumpAndSettle();
    expect(apps(), [...usualUnrecordedApps, 'Vault', 'Strongbox Beta']);
  });

  for (final linux in [true, false]) {
    testWidgets('apps never recorded from warn of Wayland '
        '${linux ? 'on Linux' : 'only on Linux'}', (tester) async {
      unrecordedOnLinux = linux;
      addTearDown(() => unrecordedOnLinux = Platform.isLinux);
      await pumpSettings(tester);

      final wayland = find.textContaining(
        "Apps running natively on Wayland can't be recognised, so "
        'copies from them may still be recorded.',
      );
      expect(wayland, linux ? findsOneWidget : findsNothing);
      if (linux) {
        // Shown whole, not cut off after the row's two lines of detail.
        final paragraph = tester.renderObject<RenderParagraph>(wayland);
        expect(paragraph.didExceedMaxLines, isFalse);
      }
      expect(find.textContaining('such as "KeePassXC".'), findsOneWidget);
    });
  }

  testWidgets('what clipboard history skips is shown whole', (tester) async {
    await pumpSettings(tester);

    for (final text in [
      'type cb to find them.',
      'are skipped, and so are copies made in the apps listed below.',
    ]) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.textContaining(text),
      );
      expect(paragraph.didExceedMaxLines, isFalse, reason: text);
    }

    container.read(settingsProvider.notifier).setClipboardHistory(false);
    await tester.pumpAndSettle();
    expect(find.textContaining('listed below'), findsNothing);
  });

  testWidgets('the list says when it has nothing, and when it is as usual', (
    tester,
  ) async {
    final fakes = await pumpSettings(tester);
    SettingsButton restore() => tester.widget<SettingsButton>(
      find.widgetWithText(SettingsButton, 'Restore').last,
    );
    expect(find.textContaining('apps listed below'), findsOneWidget);
    expect(find.byType(UnrecordedAppsGroup), findsOneWidget);
    expect(restore().onPressed, isNull);

    container.read(settingsProvider.notifier).setUnrecordedApps([]);
    await tester.pumpAndSettle();
    expect(find.text('No apps'), findsOneWidget);
    expect(restore().onPressed, isNotNull);

    // An added app alone leaves nothing to restore.
    container.read(settingsProvider.notifier).setUnrecordedApps([
      ...usualUnrecordedApps,
      'Vault',
    ]);
    await tester.pumpAndSettle();
    expect(restore().onPressed, isNull);

    // With no history kept, there is nothing to keep apps out of.
    container.read(settingsProvider.notifier).setClipboardHistory(false);
    await tester.pumpAndSettle();
    expect(find.byType(UnrecordedAppsGroup), findsNothing);
    expect(fakes.settings.read().clipboardHistory, isFalse);
  });

  testWidgets('Empty forgets what was copied, but not what is pinned', (
    tester,
  ) async {
    final fakes = await pumpSettings(tester);
    fakes.history
      ..addText('pinned')
      ..addText('passing');
    fakes.history.togglePin(fakes.history.entries.last);

    await tester.ensureVisible(find.text('Empty'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Empty'));
    await tester.pump();

    expect([for (final e in fakes.history.entries) e.text], ['pinned']);
    expect(find.text('Emptied'), findsOneWidget);
  });

  testWidgets('says where saved copies it could not read were put', (
    tester,
  ) async {
    final temp = Directory.systemTemp.createTempSync('watson_settings_test');
    addTearDown(() => temp.deleteSync(recursive: true));
    final file = File('${temp.path}/clipboard.json')
      ..writeAsStringSync('{ nope');

    await pumpSettings(tester, clipboardFile: file);

    final row = find.byKey(const ValueKey('clipboard-set-aside'));
    await tester.ensureVisible(row);
    expect(
      find.descendant(
        of: row,
        matching: find.textContaining('${file.path}.unreadable'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('says nothing of saved copies that were read', (tester) async {
    await pumpSettings(tester);

    expect(find.text('Saved copies'), findsOneWidget);
    expect(find.byKey(const ValueKey('clipboard-set-aside')), findsNothing);
  });

  testWidgets('About opens the data folder', (tester) async {
    final fakes = await pumpSettings(tester);

    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));

    expect(fakes.opener.opened, ['C:\\data']);
  });

  testWidgets('About exports the settings and refuses a file that is not one', (
    tester,
  ) async {
    final temp = Directory.systemTemp.createTempSync('watson_about_test');
    addTearDown(() => temp.deleteSync(recursive: true));
    final fakes = await pumpSettings(tester);
    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();

    fakes.folders.choice = temp.path;
    final export = find.descendant(
      of: find.widgetWithText(SettingsRow, 'Export'),
      matching: find.text('Choose folder…'),
    );
    await tester.ensureVisible(export);
    await tester.tap(export);
    await tester.pumpAndSettle();
    expect(find.textContaining('Saved as'), findsOneWidget);
    expect(temp.listSync().single.path, endsWith('watson-settings.json'));

    final other = File('${temp.path}/other.json')..writeAsStringSync('{}');
    fakes.folders.file = other.path;
    await tester.ensureVisible(find.text('Choose file…'));
    await tester.tap(find.text('Choose file…'));
    await tester.pumpAndSettle();
    expect(find.text('That file is not a settings file.'), findsOneWidget);
  });

  testWidgets('About keeps settings in step through a folder', (tester) async {
    final temp = Directory.systemTemp.createTempSync('watson_sync_test');
    addTearDown(() => temp.deleteSync(recursive: true));
    final fakes = await pumpSettings(tester);
    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();

    fakes.folders.choice = temp.path;
    final choose = find.descendant(
      of: find.byKey(const ValueKey('sync')),
      matching: find.text('Choose folder…'),
    );
    await tester.ensureVisible(choose);
    await tester.tap(choose);
    await tester.pumpAndSettle();

    expect(find.text('Through ${temp.path}'), findsOneWidget);
    final shared = File('${temp.path}/watson-settings.json');
    expect(shared.existsSync(), isTrue);
    // Worth knowing, not a problem: plain, not in the problem colour.
    final stays = find.text(
      'Scripts, folders, histories and the clipboard switches stay on '
      'each computer.',
    );
    expect(stays, findsOneWidget);
    expect(
      tester.widget<Text>(stays).style?.color,
      Palette.of(tester.element(stays)).dim,
    );

    await tester.tap(find.widgetWithText(SettingsButton, 'Stop'));
    await tester.pumpAndSettle();
    expect(find.text('Through ${temp.path}'), findsNothing);
  });

  testWidgets('a folder with settings asks whose to keep', (tester) async {
    final temp = Directory.systemTemp.createTempSync('watson_sync_test');
    addTearDown(() => temp.deleteSync(recursive: true));
    File(
      '${temp.path}/watson-settings.json',
    ).writeAsStringSync(SettingsFile.write(const Settings(rankByUse: false)));
    final fakes = await pumpSettings(tester);
    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();

    fakes.folders.choice = temp.path;
    final choose = find.descendant(
      of: find.byKey(const ValueKey('sync')),
      matching: find.text('Choose folder…'),
    );
    await tester.ensureVisible(choose);
    await tester.tap(choose);
    await tester.pumpAndSettle();
    expect(find.text('That folder has settings already'), findsOneWidget);
    expect(container.read(settingsProvider).rankByUse, isTrue);

    await tester.tap(find.widgetWithText(SettingsButton, "Use the folder's"));
    await tester.pumpAndSettle();

    expect(container.read(settingsProvider).rankByUse, isFalse);
    expect(find.text('Through ${temp.path}'), findsOneWidget);
  });

  testWidgets('About writes diagnostics to the folder chosen', (tester) async {
    final temp = Directory.systemTemp.createTempSync('watson_about_test');
    addTearDown(() => temp.deleteSync(recursive: true));
    final fakes = await pumpSettings(tester);
    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();

    fakes.folders.choice = temp.path;
    final diagnostics = find.descendant(
      of: find.widgetWithText(SettingsRow, 'Diagnostics'),
      matching: find.text('Choose folder…'),
    );
    await tester.ensureVisible(diagnostics);
    await tester.tap(diagnostics);
    await tester.pumpAndSettle();

    expect(find.textContaining('Saved as'), findsOneWidget);
    expect(temp.listSync().single.path, endsWith('watson-diagnostics.json'));
  });

  group('colours of your own', () {
    Future<Fakes> pumpNew(WidgetTester tester) async {
      final fakes = await pumpSettings(tester);
      await tester.tap(find.text('Appearance'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(SettingsButton, 'New'));
      await tester.tap(find.widgetWithText(SettingsButton, 'New'));
      await tester.pumpAndSettle();
      return fakes;
    }

    Future<void> type(WidgetTester tester, String row, String text) async {
      final field = find.descendant(
        of: find.byKey(ValueKey(row)),
        matching: find.byType(TextField),
      );
      await tester.ensureVisible(field);
      await tester.enterText(field, text);
      await tester.pumpAndSettle();
    }

    testWidgets('New copies the colours in use and puts the copy in use', (
      tester,
    ) async {
      final fakes = await pumpNew(tester);

      final saved = fakes.settings.read();
      expect(saved.scheme, 'custom-1');
      expect(saved.customSchemes.single.name, 'My colours');
      expect(find.text('EDIT MY COLOURS', skipOffstage: false), findsOneWidget);
    });

    testWidgets('a colour typed recolours the window at once', (tester) async {
      final fakes = await pumpNew(tester);

      await type(tester, 'colour-accent', '#33CC99');

      expect(fakes.settings.read().customSchemes.single.accent, 0x33CC99);
      final palette = Palette.of(tester.element(find.text('Accent')));
      expect(palette.accent, const Color(0xFF33CC99));
    });

    testWidgets('what is not a colour is said to be so and is not kept', (
      tester,
    ) async {
      final fakes = await pumpNew(tester);
      final before = fakes.settings.read().customSchemes.single.accent;

      await type(tester, 'colour-accent', '#33CC9');

      expect(find.textContaining('Write a colour as'), findsOneWidget);
      expect(fakes.settings.read().customSchemes.single.accent, before);

      await type(tester, 'colour-accent', '#33CC99');
      expect(find.textContaining('Write a colour as'), findsNothing);
    });

    testWidgets('Delete goes back to the colours Watson came with', (
      tester,
    ) async {
      final fakes = await pumpNew(tester);

      final delete = find.widgetWithText(SettingsButton, 'Delete');
      await tester.ensureVisible(delete);
      await tester.tap(delete);
      await tester.pumpAndSettle();

      expect(fakes.settings.read().customSchemes, isEmpty);
      expect(fakes.settings.read().scheme, 'watson');
      expect(find.text('Accent', skipOffstage: false), findsNothing);
    });
  });
}
