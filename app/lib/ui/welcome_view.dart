import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../search/keywords.dart';
import '../state/bar_controller.dart';
import '../state/providers.dart';
import '../state/settings.dart';
import 'settings/controls.dart';
import 'settings/files_page.dart';
import 'settings/hotkey_row.dart';
import 'theme.dart';
import 'words.dart';

/// What a new installation shows first: the hotkey, what can be typed,
/// and the folders files are found in, a step at a time.
class WelcomeView extends ConsumerStatefulWidget {
  const WelcomeView({super.key});

  @override
  ConsumerState<WelcomeView> createState() => _WelcomeViewState();
}

enum _Step {
  hotkey('Welcome to Watson', 'One key opens it, over whatever you are in.'),
  typing('What to type', 'A name finds it. A keyword and a space lists it.'),
  folders('Where files are found', 'By name, in these folders.');

  const _Step(this.title, this.subtitle);
  final String title;
  final String subtitle;
}

class _WelcomeViewState extends ConsumerState<WelcomeView> {
  var _step = _Step.hotkey;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool get _last => _step == _Step.values.last;

  void _close() => ref.read(barControllerProvider.notifier).closeWelcome();

  void _go(int by) {
    setState(() => _step = _Step.values[_step.index + by]);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    return Focus(
      autofocus: true,
      debugLabel: 'welcome',
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape) {
          _close();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The window has no title bar; the heading is its handle.
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (_) =>
                unawaited(ref.read(barWindowProvider).startDrag()),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
              child: SettingsHeader(
                title: _step.title,
                subtitle: _step.subtitle,
              ),
            ),
          ),
          Expanded(
            child: Scrollbar(
              controller: _scroll,
              child: SingleChildScrollView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: switch (_step) {
                  _Step.hotkey => const _HotkeyStep(),
                  _Step.typing => const _TypingStep(),
                  _Step.folders => const _FoldersStep(),
                },
              ),
            ),
          ),
          Container(height: 1, color: palette.line),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
            child: Row(
              children: [
                Text(
                  '${_step.index + 1} of ${_Step.values.length}',
                  style: mono(size: 11, color: palette.faint),
                ),
                const Spacer(),
                if (!_last) ...[
                  SettingsButton(label: 'Skip', onPressed: _close),
                  const SizedBox(width: 8),
                ],
                if (_step.index > 0) ...[
                  SettingsButton(label: 'Back', onPressed: () => _go(-1)),
                  const SizedBox(width: 8),
                ],
                SettingsButton(
                  label: _last ? 'Done' : 'Next',
                  onPressed: _last ? _close : () => _go(1),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HotkeyStep extends ConsumerWidget {
  const _HotkeyStep();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hotkey = ref.watch(barControllerProvider.select((s) => s.hotkey));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsGroup(title: 'Hotkey', children: [HotkeyRow()]),
        SettingsGroup(
          title: 'Then',
          children: [
            SettingsRow(
              title: 'Type, and press Enter',
              detail:
                  'Esc, ${hotkey.label} again or a click elsewhere '
                  'puts Watson away.',
            ),
            SettingsRow(
              title: 'Everything else is in Settings',
              detail:
                  '$mainKey+comma in the bar, or the gear at its foot. This '
                  'welcome can be shown again from About.',
            ),
          ],
        ),
      ],
    );
  }
}

class _TypingStep extends ConsumerWidget {
  const _TypingStep();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final keywords = ref.watch(settingsProvider.select((s) => s.keywords));
    final searches = ref.watch(settingsProvider.select((s) => s.webSearches));
    // A list's keyword wins over a web search's, so that search cannot
    // be reached by it and is left out here.
    final web = [
      for (final search in searches)
        if (!keywords.all.contains(search.keyword)) search,
    ].take(3);

    Widget row(String keys, String title, String detail) =>
        SettingsRow(leading: KeyCap(keys), title: title, detail: detail);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          title: 'By name',
          children: [
            row('paint', 'Apps, files and folders', 'A few letters will do.'),
            row('2+2', 'Sums and conversions', 'Enter copies the answer.'),
          ],
        ),
        SettingsGroup(
          title: 'Lists',
          children: [
            for (final keyword in Keyword.values)
              row(keywords[keyword], keyword.label, keyword.lists),
          ],
        ),
        if (web.isNotEmpty)
          SettingsGroup(
            title: 'The web',
            children: [
              for (final search in web)
                search.takesWords
                    ? row(
                        search.keyword,
                        'Search ${search.name}',
                        '${search.keyword}, a space and the words to look for.',
                      )
                    : row(
                        search.keyword,
                        'Open ${search.name}',
                        'The keyword alone opens it.',
                      ),
            ],
          ),
      ],
    );
  }
}

class _FoldersStep extends ConsumerWidget {
  const _FoldersStep();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(settingsProvider.select((s) => s.files))) {
      return const FoldersGroup();
    }
    return const SettingsGroup(
      title: 'Folders',
      children: [
        SettingsRow(
          title: 'Files are not being found',
          detail: 'Switch that on in Settings, under Files.',
        ),
      ],
    );
  }
}
