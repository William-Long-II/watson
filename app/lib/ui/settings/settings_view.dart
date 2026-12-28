import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../clipboard/clipboard_history.dart';
import '../../state/bar_controller.dart';
import '../../state/providers.dart';
import '../../state/settings.dart';
import '../../state/settings_sync.dart';
import '../../version.dart';
import '../schemes.dart';
import '../../search/keywords.dart';
import '../theme.dart';
import '../words.dart';
import '../../state/custom_scheme.dart';
import 'ask_page.dart';
import 'colours_editor.dart';
import 'controls.dart';
import 'files_page.dart';
import 'hotkey_row.dart';
import 'keywords_page.dart';
import 'scenes_page.dart';
import 'scripts_page.dart';
import '../../state/update_controller.dart';
import 'snippets_page.dart';
import 'unrecorded_apps_group.dart';
import 'web_page.dart';

enum SettingsSection {
  general(
    'General',
    Icons.tune_rounded,
    'Starting Watson, opening it and what it lists first.',
  ),
  appearance(
    'Appearance',
    Icons.palette_outlined,
    'How Watson looks on this computer.',
  ),
  web(
    'Web searches',
    Icons.travel_explore_rounded,
    'Type a keyword, a space and what to look for: g flutter. '
        'An address such as github.com opens in your browser.',
  ),
  files(
    'Files',
    Icons.folder_outlined,
    'Files and folders by name, listed under apps. Type {files} and a '
        'name to see files alone.',
  ),
  snippets(
    'Snippets',
    Icons.notes_rounded,
    'Text you paste often. Find one by name, by its keyword, or type '
        '{snippets} to list them all.',
  ),
  scenes(
    'Scenes',
    Icons.layers_outlined,
    'Apps, folders and pages opened together. Find one by name, by '
        'its keyword, or type {scenes} and a space to list them all.',
  ),
  scripts(
    'Scripts',
    Icons.terminal_rounded,
    'Scripts of your own, each run by a keyword. Type the keyword, a '
        'space and some words; what the script prints becomes the list.',
  ),
  ask(
    'Ask an AI',
    Icons.auto_awesome_outlined,
    'Type {ask}, a space and a question, then Enter: the answer comes '
        'into the bar, to paste, copy or keep in a note. Off until you '
        'turn it on and add your own key.',
  ),
  keywords(
    'Keywords',
    Icons.keyboard_alt_outlined,
    'What you type to open each of Watson\'s own lists. Change one to '
        'free its letters for a web search or a snippet.',
  ),
  about(
    'About',
    Icons.info_outline_rounded,
    'A keyboard launcher for the apps on this computer.',
  );

  const SettingsSection(this.label, this.icon, this.summary);
  final String label;
  final IconData icon;

  /// The line under the page's title, with a list's name in braces
  /// where its keyword goes.
  final String summary;

  String summaryWith(Keywords keywords) {
    var text = summary;
    for (final keyword in Keyword.values) {
      text = text.replaceAll('{${keyword.name}}', keywords[keyword]);
    }
    return text;
  }
}

/// Settings: the sections in a sidebar on the left, the chosen one on
/// the right. It takes the bar's place in the window; Esc goes back.
class SettingsView extends ConsumerStatefulWidget {
  const SettingsView({super.key});

  @override
  ConsumerState<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends ConsumerState<SettingsView> {
  late var _section =
      SettingsSection.values.asNameMap()[ref
          .read(settingsOpenAtProvider)
          .take()] ??
      SettingsSection.general;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _go(SettingsSection section) {
    setState(() => _section = section);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _close() => ref.read(barControllerProvider.notifier).closeSettings();

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    return Focus(
      autofocus: true,
      debugLabel: 'settings',
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape) {
          _close();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The window has no title bar; the sidebar is its handle.
          GestureDetector(
            onPanStart: (_) =>
                unawaited(ref.read(barWindowProvider).startDrag()),
            child: _Sidebar(section: _section, onSelect: _go),
          ),
          Container(width: 1, color: palette.line),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // The heading stays put while the page scrolls under
                // it, and drags the window like the sidebar does.
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (_) =>
                      unawaited(ref.read(barWindowProvider).startDrag()),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 20, 10, 0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: SettingsHeader(
                            title: _section.label,
                            subtitle: _section.summaryWith(
                              ref.watch(
                                settingsProvider.select((s) => s.keywords),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Transform.translate(
                          offset: const Offset(0, -10),
                          child: Tooltip(
                            message: 'Back to search (Esc)',
                            child: Pressable(
                              label: 'Close settings',
                              onPressed: _close,
                              builder: (context, hovered, focused) => Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color: hovered ? palette.ink(0x14) : null,
                                  borderRadius: BorderRadius.circular(7),
                                  border: focusRing(palette, focused),
                                ),
                                child: Icon(
                                  Icons.close_rounded,
                                  size: 16,
                                  color: palette.dim,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: Scrollbar(
                    controller: _scroll,
                    child: SingleChildScrollView(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                      child: switch (_section) {
                        SettingsSection.general => const _GeneralPage(),
                        SettingsSection.appearance => const _AppearancePage(),
                        SettingsSection.web => const WebSearchesPage(),
                        SettingsSection.files => const FilesPage(),
                        SettingsSection.snippets => const SnippetsPage(),
                        SettingsSection.scenes => const ScenesPage(),
                        SettingsSection.scripts => const ScriptsPage(),
                        SettingsSection.ask => const AskPage(),
                        SettingsSection.keywords => const KeywordsPage(),
                        SettingsSection.about => const _AboutPage(),
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.section, required this.onSelect});

  final SettingsSection section;
  final ValueChanged<SettingsSection> onSelect;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    return Container(
      width: 176,
      color: palette.side,
      padding: const EdgeInsets.fromLTRB(10, 18, 10, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
            child: Text(
              'Settings',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: palette.text,
              ),
            ),
          ),
          for (final item in SettingsSection.values) ...[
            if (item == SettingsSection.about) const SizedBox(height: 10),
            _NavItem(
              section: item,
              selected: item == section,
              onTap: () => onSelect(item),
            ),
          ],
          const Spacer(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              'Watson $watsonVersion',
              style: TextStyle(fontSize: 11, color: palette.faint),
            ),
          ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.section,
    required this.selected,
    required this.onTap,
  });

  final SettingsSection section;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    return Pressable(
      label: section.label,
      selected: selected,
      onPressed: onTap,
      builder: (context, hovered, focused) => Container(
        height: 30,
        margin: const EdgeInsets.only(bottom: 2),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: selected
              ? palette.ink(0x14)
              : hovered
              ? palette.ink(0x0A)
              : null,
          borderRadius: BorderRadius.circular(7),
          border: focusRing(palette, focused),
        ),
        child: Row(
          children: [
            Icon(
              section.icon,
              size: 15,
              color: selected ? palette.accent : palette.dim,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                section.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: selected ? palette.text : palette.dim,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GeneralPage extends ConsumerStatefulWidget {
  const _GeneralPage();

  @override
  ConsumerState<_GeneralPage> createState() => _GeneralPageState();
}

class _GeneralPageState extends ConsumerState<_GeneralPage> {
  bool _cleared = false;
  bool _emptied = false;

  @override
  Widget build(BuildContext context) {
    final atSignIn = ref.watch(signInLaunchEnabledProvider);
    final rankByUse = ref.watch(settingsProvider.select((s) => s.rankByUse));
    final currencyRates = ref.watch(
      settingsProvider.select((s) => s.currencyRates),
    );
    final appCount = ref.watch(barControllerProvider.select((s) => s.appCount));
    final keepClipboard = ref.watch(
      settingsProvider.select((s) => s.clipboardHistory),
    );
    final keepImages = ref.watch(
      settingsProvider.select((s) => s.clipboardImages),
    );
    final keepFiles = ref.watch(
      settingsProvider.select((s) => s.clipboardFiles),
    );
    final openWindows = ref.watch(
      settingsProvider.select((s) => s.openWindows),
    );
    final browserTabs = ref.watch(
      settingsProvider.select((s) => s.browserTabs),
    );
    final bookmarks = ref.watch(settingsProvider.select((s) => s.bookmarks));
    final browserHistory = ref.watch(
      settingsProvider.select((s) => s.browserHistory),
    );
    final notesFolder = ref.watch(notesFolderProvider);
    final keywords = ref.watch(settingsProvider.select((s) => s.keywords));
    final ownNotesFolder = ref.watch(
      settingsProvider.select((s) => s.notesFolder == null),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          title: 'Startup',
          children: [
            SettingsRow(
              title: 'Start at sign-in',
              detail: 'Start Watson when you sign in.',
              control: SettingsSwitch(
                label: 'Start at sign-in',
                value: atSignIn.value ?? false,
                onChanged: atSignIn.hasValue
                    ? (on) => unawaited(
                        ref.read(signInLaunchEnabledProvider.notifier).set(on),
                      )
                    : null,
              ),
            ),
          ],
        ),
        const SettingsGroup(title: 'Hotkey', children: [HotkeyRow()]),
        SettingsGroup(
          title: 'Search',
          children: [
            SettingsRow(
              title: 'Rank by use',
              detail: 'What you open most rises in the list and fills Recent.',
              control: SettingsSwitch(
                label: 'Rank by use',
                value: rankByUse,
                onChanged: ref.read(settingsProvider.notifier).setRankByUse,
              ),
            ),
            SettingsRow(
              title: 'Currency conversion',
              detail:
                  "Fetches the European Central Bank's rates once a day, "
                  'after a conversion such as 100 USD to EUR is typed.',
              control: SettingsSwitch(
                label: 'Currency conversion',
                value: currencyRates,
                onChanged: ref.read(settingsProvider.notifier).setCurrencyRates,
              ),
            ),
            SettingsRow(
              title: '$appCount apps found',
              detail:
                  'A new one is found as it is installed. Look again if '
                  'one is missing.',
              control: SettingsButton(
                label: 'Look again',
                onPressed: ref.read(barControllerProvider.notifier).scanApps,
              ),
            ),
            SettingsRow(
              title: 'Usage history',
              detail: 'Forget what you have opened and how often.',
              control: SettingsButton(
                label: _cleared ? 'Cleared' : 'Clear',
                onPressed: _cleared
                    ? null
                    : () {
                        ref.read(usageStoreProvider).clear();
                        setState(() => _cleared = true);
                      },
              ),
            ),
          ],
        ),
        SettingsGroup(
          title: 'Windows',
          children: [
            SettingsRow(
              title: 'Find open windows',
              detail:
                  'By title or app, to switch to. Type '
                  '${keywords[Keyword.windows]} and a space to '
                  'list them all, the last used first.',
              control: SettingsSwitch(
                label: 'Find open windows',
                value: openWindows,
                onChanged: ref.read(settingsProvider.notifier).setOpenWindows,
              ),
            ),
            if (openWindows)
              SettingsRow(
                title: 'Include browser tabs',
                detail:
                    'In Chrome, Edge, Brave, Firefox, Vivaldi and Opera. '
                    'Only their titles are read, as a screen reader '
                    'reads them.',
                control: SettingsSwitch(
                  label: 'Include browser tabs',
                  value: browserTabs,
                  onChanged: ref.read(settingsProvider.notifier).setBrowserTabs,
                ),
              ),
          ],
        ),
        SettingsGroup(
          title: 'Browsers',
          children: [
            SettingsRow(
              title: 'Find bookmarks',
              detail:
                  'From Chrome, Edge, Brave, Vivaldi, Opera and Firefox, '
                  'among apps and files. Read from their files on this '
                  'computer; nothing is sent anywhere.',
              control: SettingsSwitch(
                label: 'Find bookmarks',
                value: bookmarks,
                onChanged: ref.read(settingsProvider.notifier).setBookmarks,
              ),
            ),
            SettingsRow(
              title: 'Find browser history',
              detail:
                  'Type ${keywords[Keyword.history]} and a space to list '
                  'the pages visited lately, the latest first.',
              control: SettingsSwitch(
                label: 'Find browser history',
                value: browserHistory,
                onChanged: ref
                    .read(settingsProvider.notifier)
                    .setBrowserHistory,
              ),
            ),
          ],
        ),
        SettingsGroup(
          title: 'Notes',
          children: [
            SettingsRow(
              title: 'Notes folder',
              detail:
                  '$notesFolder. Each note is a text file; type '
                  '${keywords[Keyword.notes]} and a space to write one.',
              control: SettingsButton(
                label: 'Open',
                onPressed: () => ref.read(openerProvider).open(notesFolder),
              ),
            ),
            SettingsRow(
              title: 'Keep notes somewhere else',
              detail:
                  'A folder that is synced or backed up, say. Notes '
                  'already written stay where they are.',
              control: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!ownNotesFolder) ...[
                    SettingsButton(
                      label: 'Restore',
                      onPressed: () => ref
                          .read(settingsProvider.notifier)
                          .setNotesFolder(null),
                    ),
                    const SizedBox(width: 8),
                  ],
                  SettingsButton(
                    label: 'Choose…',
                    onPressed: () async {
                      final folder = await ref
                          .read(folderPickerProvider)
                          .pick();
                      if (folder == null) return;
                      ref
                          .read(settingsProvider.notifier)
                          .setNotesFolder(folder);
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
        SettingsGroup(
          title: 'Clipboard',
          children: [
            SettingsRow(
              title: 'Keep clipboard history',
              detail:
                  'Remembers the last ${ClipboardHistory.limit} things you '
                  'copy; type ${keywords[Keyword.clipboard]} to find them.',
              // Under the row, at its full width: as part of the detail
              // it was cut off after two lines.
              note: keepClipboard
                  ? 'Copies an app marks as private, as password managers '
                        'do, are skipped, and so are copies made in the apps '
                        'listed below.'
                  : null,
              control: SettingsSwitch(
                label: 'Keep clipboard history',
                value: keepClipboard,
                onChanged: ref
                    .read(settingsProvider.notifier)
                    .setClipboardHistory,
              ),
            ),
            if (keepClipboard) ...[
              SettingsRow(
                title: 'Include images',
                detail:
                    'Screenshots and copied pictures, up to the last '
                    '${ClipboardHistory.imageLimit}.',
                control: SettingsSwitch(
                  label: 'Include images',
                  value: keepImages,
                  onChanged: ref
                      .read(settingsProvider.notifier)
                      .setClipboardImages,
                ),
              ),
              SettingsRow(
                title: 'Include files',
                detail:
                    'Files and folders copied in $fileManager. Only '
                    'where they are is remembered, not what is in them.',
                control: SettingsSwitch(
                  label: 'Include files',
                  value: keepFiles,
                  onChanged: ref
                      .read(settingsProvider.notifier)
                      .setClipboardFiles,
                ),
              ),
            ],
            if (ref.read(clipboardHistoryProvider).setAside case final aside?)
              SettingsRow(
                key: const ValueKey('clipboard-set-aside'),
                title: 'Your saved copies could not be read',
                detail:
                    'Watson started a new list, and kept the one it could '
                    'not read, pinned copies too, as $aside',
              ),
            SettingsRow(
              title: 'Saved copies',
              detail:
                  'Kept on this computer, unencrypted, in the data '
                  'folder. Emptying keeps what is pinned.',
              control: SettingsButton(
                label: _emptied ? 'Emptied' : 'Empty',
                onPressed: _emptied
                    ? null
                    : () {
                        ref
                            .read(clipboardHistoryProvider)
                            .clear(keepPinned: true);
                        setState(() => _emptied = true);
                      },
              ),
            ),
          ],
        ),
        if (keepClipboard) const UnrecordedAppsGroup(),
      ],
    );
  }
}

class _AppearancePage extends ConsumerWidget {
  const _AppearancePage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(settingsProvider.select((s) => s.theme));
    final custom = ref.watch(settingsProvider.select((s) => s.customSchemes));
    final chosen = Scheme.find(
      ref.watch(settingsProvider.select((s) => s.scheme)),
      custom,
    );
    final editing = chosen.id.startsWith(CustomScheme.idPrefix);
    final settings = ref.read(settingsProvider.notifier);
    // What "Watson" looks like under the theme chosen above.
    final own = switch (theme) {
      ThemeChoice.light => Palette.light,
      ThemeChoice.dark => Palette.dark,
      ThemeChoice.system =>
        MediaQuery.platformBrightnessOf(context) == Brightness.dark
            ? Palette.dark
            : Palette.light,
    };

    const perRow = 3;
    final schemes = [
      ...Scheme.all,
      for (final own in custom) Scheme(own.id, own.name, paletteOf(own)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          title: 'Theme',
          padding: const EdgeInsets.all(14),
          children: [
            Row(
              children: [
                for (final (i, choice) in ThemeChoice.values.indexed) ...[
                  if (i > 0) const SizedBox(width: 12),
                  Expanded(
                    child: _PreviewCard(
                      label: choice.label,
                      semanticLabel: '${choice.label} theme',
                      note: choice == ThemeChoice.system
                          ? 'Follows the system'
                          : null,
                      // A named scheme has replaced the theme's colours.
                      selected: choice == theme && chosen.palette == null,
                      onTap: () => settings.setTheme(choice),
                      preview: switch (choice) {
                        ThemeChoice.light => const _BarPreview(Palette.light),
                        ThemeChoice.dark => const _BarPreview(Palette.dark),
                        ThemeChoice.system => Stack(
                          fit: StackFit.expand,
                          children: [
                            const _BarPreview(Palette.light),
                            ClipPath(
                              clipper: _LowerRight(),
                              child: const _BarPreview(Palette.dark),
                            ),
                          ],
                        ),
                      },
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
        SettingsGroup(
          title: 'Colours',
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
          children: [
            Column(
              children: [
                for (var row = 0; row < schemes.length; row += perRow)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = row; i < row + perRow; i++) ...[
                          if (i > row) const SizedBox(width: 12),
                          Expanded(
                            child: i < schemes.length
                                ? _PreviewCard(
                                    label: schemes[i].name,
                                    semanticLabel: '${schemes[i].name} colours',
                                    note: schemes[i].palette == null
                                        ? 'Follows the theme'
                                        : null,
                                    selected: schemes[i].id == chosen.id,
                                    onTap: () =>
                                        settings.setScheme(schemes[i].id),
                                    preview: _BarPreview(
                                      schemes[i].palette ?? own,
                                    ),
                                  )
                                : const SizedBox(),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
        SettingsGroup(
          title: 'Your own',
          children: [
            SettingsRow(
              title: 'New colours',
              detail:
                  'Starts as a copy of the colours in use now, and is '
                  'listed above with the others.',
              control: SettingsButton(
                label: 'New',
                onPressed: () => settings.addCustomScheme(
                  customFrom(
                    Palette.of(context),
                    id: CustomScheme.newId(custom),
                    name: 'My colours',
                  ),
                ),
              ),
            ),
          ],
        ),
        if (editing) ColoursEditor(key: ValueKey(chosen.id), id: chosen.id),
      ],
    );
  }
}

/// A miniature of the bar to click, with its name underneath.
class _PreviewCard extends StatelessWidget {
  const _PreviewCard({
    required this.label,
    required this.semanticLabel,
    required this.preview,
    required this.selected,
    required this.onTap,
    this.note,
  });

  final String label;
  final String semanticLabel;
  final Widget preview;
  final bool selected;
  final VoidCallback onTap;

  /// A quieter line under the name.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    return Pressable(
      label: semanticLabel,
      selected: selected,
      onPressed: onTap,
      builder: (context, hovered, focused) => Column(
        children: [
          Container(
            height: 78,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                width: 1.5,
                color: selected
                    ? palette.accent
                    : focused
                    ? palette.accent.withValues(alpha: 0.6)
                    : Colors.transparent,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: preview,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              color: selected ? palette.text : palette.dim,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
          SizedBox(
            height: 16,
            child: note == null
                ? null
                : Text(
                    note!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: palette.faint),
                  ),
          ),
        ],
      ),
    );
  }
}

/// The bar in miniature, in [palette]'s colours.
class _BarPreview extends StatelessWidget {
  const _BarPreview(this.palette);

  final Palette palette;

  @override
  Widget build(BuildContext context) {
    Widget line(double width, Color color) => Container(
      width: width,
      height: 3,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(2),
      ),
    );
    return Container(
      decoration: BoxDecoration(
        color: palette.surface,
        border: Border.all(color: palette.line),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 7),
            child: Align(
              alignment: Alignment.centerLeft,
              child: line(46, palette.dim),
            ),
          ),
          Container(height: 1, color: palette.line),
          const SizedBox(height: 6),
          Container(
            height: 13,
            margin: const EdgeInsets.symmetric(horizontal: 5),
            padding: const EdgeInsets.only(left: 3),
            decoration: BoxDecoration(
              color: palette.rowSelected,
              borderRadius: BorderRadius.circular(3),
            ),
            child: Row(
              children: [
                Container(width: 2, height: 7, color: palette.accent),
                const SizedBox(width: 5),
                line(58, palette.text),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(left: 15),
            child: Align(
              alignment: Alignment.centerLeft,
              child: line(72, palette.faint),
            ),
          ),
          const SizedBox(height: 7),
          Padding(
            padding: const EdgeInsets.only(left: 15),
            child: Align(
              alignment: Alignment.centerLeft,
              child: line(50, palette.faint),
            ),
          ),
        ],
      ),
    );
  }
}

/// The half of a rectangle below its rising diagonal.
class _LowerRight extends CustomClipper<Path> {
  @override
  Path getClip(Size size) => Path()
    ..moveTo(size.width * 0.62, 0)
    ..lineTo(size.width, 0)
    ..lineTo(size.width, size.height)
    ..lineTo(size.width * 0.38, size.height)
    ..close();

  @override
  bool shouldReclip(_LowerRight oldClipper) => false;
}

class _AboutPage extends ConsumerWidget {
  const _AboutPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final folder = ref.watch(dataFolderProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          title: 'Watson',
          children: [
            const SettingsRow(
              title: 'Version $watsonVersion',
              detail: 'MIT licence.',
            ),
            SettingsRow(
              title: 'Data folder',
              detail: folder,
              control: SettingsButton(
                label: 'Open',
                onPressed: () => ref.read(openerProvider).open(folder),
              ),
            ),
            SettingsRow(
              title: 'Welcome',
              detail: 'The hotkey, what to type and where files are found.',
              control: SettingsButton(
                label: 'Show again',
                onPressed: ref.read(barControllerProvider.notifier).openWelcome,
              ),
            ),
            const _DiagnosticsRow(),
          ],
        ),
        const _UpdatesGroup(),
        const _SettingsFileGroup(),
        const SettingsGroup(
          title: 'Credits',
          children: [
            SettingsRow(
              title: 'JetBrains Mono',
              detail: 'The monospace typeface. SIL Open Font License 1.1.',
            ),
            SettingsRow(
              title: 'Shush',
              detail: 'The look of this app follows Shush.',
            ),
          ],
        ),
      ],
    );
  }
}

/// A file to attach to a bug report, written to a folder the user
/// chooses.
class _DiagnosticsRow extends ConsumerStatefulWidget {
  const _DiagnosticsRow();

  @override
  ConsumerState<_DiagnosticsRow> createState() => _DiagnosticsRowState();
}

class _DiagnosticsRowState extends ConsumerState<_DiagnosticsRow> {
  String? _saved;
  String? _problem;

  Future<void> _export() async {
    final folder = await ref.read(folderPickerProvider).pick();
    if (folder == null || !mounted) return;
    try {
      final path = ref
          .read(barControllerProvider.notifier)
          .exportDiagnostics(folder);
      setState(() {
        _saved = 'Saved as $path';
        _problem = null;
      });
    } on FileSystemException {
      setState(() => _problem = 'Nothing could be written in that folder.');
    }
  }

  @override
  Widget build(BuildContext context) => SettingsRow(
    title: 'Diagnostics',
    detail:
        _saved ??
        'A file to attach to a bug report: the version, the system, '
            'what is wrong, and the settings without scripts, snippets\' '
            'text, what scenes open, web search addresses (only their '
            'host) or the apps never recorded from. '
            'Nothing is sent.',
    note: _problem,
    control: SettingsButton(label: 'Choose folder…', onPressed: _export),
  );
}

/// Settings out to a file, and in from one.
class _SettingsFileGroup extends ConsumerStatefulWidget {
  const _SettingsFileGroup();

  @override
  ConsumerState<_SettingsFileGroup> createState() => _SettingsFileGroupState();
}

class _SettingsFileGroupState extends ConsumerState<_SettingsFileGroup> {
  /// What the last export or import came to, and whether it failed.
  String? _exported;
  String? _imported;
  String? _problem;

  Future<void> _export() async {
    final folder = await ref.read(folderPickerProvider).pick();
    if (folder == null || !mounted) return;
    try {
      final path = ref
          .read(barControllerProvider.notifier)
          .exportSettings(folder);
      setState(() {
        _exported = 'Saved as $path';
        _problem = null;
      });
    } on FileSystemException {
      setState(() => _problem = 'Nothing could be written in that folder.');
    }
  }

  Future<void> _import() async {
    final file = await ref.read(folderPickerProvider).pickFile();
    if (file == null || !mounted) return;
    final String? problem;
    final int scripts;
    try {
      final imported = await ref
          .read(barControllerProvider.notifier)
          .importSettings(file);
      scripts = imported.scriptsLeftOut;
      problem = imported.hotkeyHeld
          ? null
          : 'Its hotkey is used by another app here, so yours was kept.';
    } on FormatException catch (error) {
      if (mounted) setState(() => _problem = error.message);
      return;
    } on FileSystemException {
      if (mounted) setState(() => _problem = 'That file could not be read.');
      return;
    }
    if (!mounted) return;
    setState(() {
      _imported = switch (scripts) {
        0 => 'Settings brought in.',
        1 =>
          'Settings brought in, but for 1 script: a script runs a '
              'program, so add it yourself under Scripts.',
        _ =>
          'Settings brought in, but for $scripts scripts: a script runs '
              'a program, so add them yourself under Scripts.',
      };
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) {
    final aside = ref.watch(settingsStoreProvider).setAside;
    return SettingsGroup(
      title: 'Settings file',
      children: [
        if (aside != null)
          SettingsRow(
            key: const ValueKey('settings-set-aside'),
            title: 'Your settings could not be read',
            detail:
                'Watson started with its own, and kept the file it could '
                'not read as $aside',
          ),
        SettingsRow(
          title: 'Export',
          detail:
              _exported ??
              'Everything in Settings, snippets, scenes and web searches '
                  'included, as one file. Notes and histories stay here.',
          control: SettingsButton(label: 'Choose folder…', onPressed: _export),
        ),
        SettingsRow(
          title: 'Import',
          detail:
              _imported ??
              'Replaces the settings here with those in a file. Folders '
                  'that are not on this computer are left out, and so are '
                  'scripts.',
          note: _problem,
          control: SettingsButton(label: 'Choose file…', onPressed: _import),
        ),
        const _SyncRow(),
      ],
    );
  }
}

/// Settings kept in step with other computers through a folder.
class _SyncRow extends ConsumerStatefulWidget {
  const _SyncRow();

  @override
  ConsumerState<_SyncRow> createState() => _SyncRowState();
}

class _SyncRowState extends ConsumerState<_SyncRow> {
  /// A folder picked that already has settings, waiting for the user
  /// to say whose to keep.
  String? _asking;
  String? _problem;

  Future<void> _choose() async {
    final folder = await ref.read(folderPickerProvider).pick();
    if (folder == null || !mounted) return;
    if (SettingsSync.hasFile(folder)) {
      setState(() {
        _asking = folder;
        _problem = null;
      });
      return;
    }
    await _link(folder, theirs: false);
  }

  Future<void> _link(String folder, {required bool theirs}) async {
    setState(() => _asking = null);
    try {
      await ref
          .read(barControllerProvider.notifier)
          .linkSettings(folder, theirs: theirs);
      if (mounted) setState(() => _problem = null);
    } on FileSystemException {
      if (mounted) {
        setState(() => _problem = 'Nothing could be written here.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(settingsProvider);
    ref.watch(barControllerProvider.select((s) => s.sync));
    final sync = ref.read(settingsSyncProvider);
    final folder = sync.folder;
    final asking = _asking;
    final bar = ref.read(barControllerProvider.notifier);
    if (asking != null) {
      return SettingsRow(
        key: const ValueKey('sync-asking'),
        title: 'That folder has settings already',
        detail: 'Use them, or put this computer\'s there?',
        note:
            'Taking the folder\'s keeps those here as '
            '${SettingsSync.beforeSync} beside Watson\'s other files.',
        control: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            SettingsButton(
              label: 'Use the folder\'s',
              onPressed: () => _link(asking, theirs: true),
            ),
            const SizedBox(height: 6),
            SettingsButton(
              label: 'Use this computer\'s',
              onPressed: () => _link(asking, theirs: false),
            ),
            const SizedBox(height: 6),
            SettingsButton(
              label: 'Cancel',
              onPressed: () => setState(() => _asking = null),
            ),
          ],
        ),
      );
    }
    return SettingsRow(
      key: const ValueKey('sync'),
      title: 'Same settings on each computer',
      detail: folder == null
          ? 'Through a folder OneDrive, iCloud Drive or Dropbox keeps in step.'
          : 'Through $folder',
      note: _problem ?? sync.problem,
      remark: folder == null
          ? null
          : 'Scripts, folders, histories and the clipboard switches stay '
                'on each computer.',
      control: folder == null
          ? SettingsButton(label: 'Choose folder…', onPressed: _choose)
          : SettingsButton(
              label: 'Stop',
              onPressed: () {
                bar.unlinkSettings();
                setState(() => _problem = null);
              },
            ),
    );
  }
}

/// Whether there is a newer Watson, and the button that installs it.
class _UpdatesGroup extends ConsumerWidget {
  const _UpdatesGroup();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final update = ref.watch(updateProvider);
    final unasked = ref.watch(
      settingsProvider.select((s) => s.checkForUpdates),
    );
    final updates = ref.read(updateProvider.notifier);
    final byHand = ref.watch(updateByHandProvider);
    final (title, detail) = switch (update) {
      UpdateUnknown() => ('Updates', 'Not looked for yet.'),
      UpdateChecking() => ('Looking for a newer version…', null),
      UpdateCurrent() => ('Watson is up to date', null),
      UpdateAvailable(:final release) => (
        'Version ${release.version} is ready',
        byHand
            ? 'Watson was installed as a package; the new one is on its page.'
            : 'Installing closes Watson and opens the new version.',
      ),
      UpdateDownloading(:final release, :final done) => (
        'Fetching version ${release.version}…',
        done == null ? null : '${(done * 100).round()}%',
      ),
      UpdateInstalling(:final release) => (
        'Installing version ${release.version}…',
        'Watson will open again in a moment.',
      ),
      UpdateFailed(:final release) => (
        release == null
            ? 'Could not look for a newer version'
            : 'Version ${release.version} could not be installed',
        null,
      ),
    };
    final install = ref.read(barControllerProvider.notifier).installUpdate;
    return SettingsGroup(
      title: 'Updates',
      children: [
        SettingsRow(
          key: const ValueKey('update-status'),
          title: title,
          detail: detail,
          note: update is UpdateFailed ? update.message : null,
          control: switch (update) {
            UpdateAvailable() => SettingsButton(
              label: byHand ? 'Open its page' : 'Install',
              onPressed: install,
            ),
            UpdateFailed(release: _?) => SettingsButton(
              label: 'Try again',
              onPressed: install,
            ),
            UpdateChecking() ||
            UpdateDownloading() ||
            UpdateInstalling() => null,
            _ => SettingsButton(label: 'Look now', onPressed: updates.look),
          },
        ),
        SettingsRow(
          title: 'Look for updates',
          detail: 'Twice a day, from where Watson is published on GitHub.',
          control: SettingsSwitch(
            label: 'Look for updates',
            value: unasked,
            onChanged: ref.read(settingsProvider.notifier).setCheckForUpdates,
          ),
        ),
      ],
    );
  }
}
