import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../snippets/snippet.dart';
import '../../snippets/typed_snippets.dart';
import '../../state/providers.dart';
import '../../state/settings.dart';
import '../theme.dart';
import 'controls.dart';

/// The snippets, and a form that adds one or changes one.
class SnippetsPage extends ConsumerStatefulWidget {
  const SnippetsPage({super.key});

  @override
  ConsumerState<SnippetsPage> createState() => _SnippetsPageState();
}

class _SnippetsPageState extends ConsumerState<SnippetsPage> {
  /// Where the keyboard is not watched, it never failed to be.
  static final _neverFailed = ValueNotifier<bool>(false);

  final _keyword = TextEditingController();
  final _name = TextEditingController();
  final _text = TextEditingController();
  late final TextEditingController _prefix;
  String? _problem;
  String? _prefixProblem;

  /// The snippet the form is changing; null when it is adding one.
  Snippet? _editing;

  @override
  void initState() {
    super.initState();
    _prefix = TextEditingController(
      text: ref.read(settingsProvider).snippetPrefix,
    );
  }

  @override
  void dispose() {
    _keyword.dispose();
    _name.dispose();
    _text.dispose();
    _prefix.dispose();
    super.dispose();
  }

  void _fill(Snippet? snippet) {
    setState(() {
      _editing = snippet;
      _problem = null;
    });
    _keyword.text = snippet?.keyword ?? '';
    _name.text = snippet?.name ?? '';
    _text.text = snippet?.text ?? '';
  }

  void _save() {
    final snippets = ref.read(settingsProvider).snippets;
    final snippet = Snippet(
      keyword: _keyword.text.trim().toLowerCase(),
      name: _name.text.trim(),
      text: _text.text,
    );
    final editing = _editing;
    final problem = snippet.problem(
      [
        for (final other in snippets)
          if (other != editing) other,
      ],
      reserved: {
        ...ref.read(settingsProvider).keywords.all,
        for (final scene in ref.read(settingsProvider).scenes)
          if (scene.keyword.isNotEmpty) scene.keyword,
        for (final script in ref.read(settingsProvider).scripts) script.keyword,
        // A quicklink answers to its keyword alone, as a snippet does.
        for (final search in ref.read(settingsProvider).webSearches)
          if (!search.takesWords) search.keyword,
      },
    );
    if (problem != null) return setState(() => _problem = problem);
    ref.read(settingsProvider.notifier).setSnippets([
      // A changed snippet keeps its place in the list.
      for (final other in snippets) other == editing ? snippet : other,
      if (editing == null || !snippets.contains(editing)) snippet,
    ]);
    _fill(null);
  }

  /// Takes the prefix as it is typed, once it can be used.
  void _setPrefix(String typed) {
    final problem = snippetPrefixProblem(typed);
    setState(() => _prefixProblem = problem);
    if (problem == null) {
      ref.read(settingsProvider.notifier).setSnippetPrefix(typed);
    }
  }

  void _remove(Snippet snippet) {
    final snippets = ref.read(settingsProvider).snippets;
    ref.read(settingsProvider.notifier).setSnippets([
      for (final other in snippets)
        if (other != snippet) other,
    ]);
    if (_editing == snippet) _fill(null);
  }

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final snippets = ref.watch(settingsProvider.select((s) => s.snippets));
    final editing = _editing;
    final anyKeyword = snippets.any((s) => s.keyword.isNotEmpty);
    // Only where the keyboard can be watched.
    final canType = ref.watch(keyWatchProvider) != null;
    final typing =
        canType && ref.watch(settingsProvider.select((s) => s.typedSnippets));
    final prefix = ref.watch(settingsProvider.select((s) => s.snippetPrefix));
    final typer = canType ? ref.watch(snippetTyperProvider) : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (canType)
          SettingsGroup(
            title: 'Expand as you type',
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: typer?.failed ?? _neverFailed,
                builder: (context, failedToWatch, _) => SettingsRow(
                  title: 'Expand snippets as you type them',
                  detail:
                      'In any app, typing $prefix and a keyword puts the '
                      'snippet in its place. Password boxes are left alone.',
                  remark: typing && !snippets.any(typesItself)
                      ? 'Give a snippet a keyword below to start.'
                      : null,
                  note: typing && failedToWatch
                      ? 'Watson could not watch the keyboard. Turn this off '
                            'and on again to try once more.'
                      : null,
                  control: SettingsSwitch(
                    label: 'Expand snippets as you type them',
                    value: typing,
                    onChanged: ref
                        .read(settingsProvider.notifier)
                        .setTypedSnippets,
                  ),
                ),
              ),
              SettingsRow(
                title: 'Prefix',
                detail: 'Typed before a keyword, as in ${prefix}sig.',
                note: _prefixProblem,
                control: SizedBox(
                  width: 64,
                  child: SettingsInput(
                    controller: _prefix,
                    hint: defaultSnippetPrefix,
                    mono: true,
                    onChanged: _setPrefix,
                  ),
                ),
              ),
            ],
          ),
        SettingsGroup(
          title: 'Snippets',
          children: [
            if (snippets.isEmpty)
              const SettingsRow(
                title: 'No snippets',
                detail:
                    'Add text you type often below: a signature, an '
                    'address, a reply.',
              ),
            for (final snippet in snippets)
              SettingsRow(
                key: ValueKey('snippet-${snippet.name}'),
                title: snippet.name,
                detail: snippet.text.trim().replaceAll(RegExp(r'\s+'), ' '),
                remark:
                    typing &&
                        snippet.keyword.isNotEmpty &&
                        !typesItself(snippet)
                    ? 'Asks for something first, so it expands from the bar '
                          'alone.'
                    : null,
                // Names line up once any snippet has a keyword.
                leading: snippet.keyword.isNotEmpty
                    ? KeyCap(snippet.keyword)
                    : (anyKeyword ? const SizedBox.shrink() : null),
                control: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RowButton(
                      label: 'Change ${snippet.name}',
                      icon: Icons.edit_outlined,
                      onPressed: () => _fill(snippet),
                    ),
                    const SizedBox(width: 2),
                    RowButton(
                      label: 'Remove ${snippet.name}',
                      icon: Icons.close_rounded,
                      onPressed: () => _remove(snippet),
                    ),
                  ],
                ),
              ),
          ],
        ),
        SettingsGroup(
          title: editing == null ? 'Add a snippet' : 'Change “${editing.name}”',
          padding: const EdgeInsets.all(14),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    SizedBox(
                      width: 96,
                      child: SettingsInput(
                        controller: _keyword,
                        hint: 'Keyword',
                        mono: true,
                        onSubmitted: _save,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SettingsInput(
                        controller: _name,
                        hint: 'Name',
                        onSubmitted: _save,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SettingsInput(
                  controller: _text,
                  hint: 'The text to paste',
                  lines: 5,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _problem ??
                            'The keyword is optional. {date}, {time} and '
                                '{clipboard} are filled in when it is pasted, '
                                'and {input:Name} asks for Name first.',
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.4,
                          color: _problem == null
                              ? palette.dim
                              : palette.warnText,
                        ),
                      ),
                    ),
                    if (editing != null) ...[
                      const SizedBox(width: 8),
                      SettingsButton(
                        label: 'Cancel',
                        onPressed: () => _fill(null),
                      ),
                    ],
                    const SizedBox(width: 8),
                    SettingsButton(
                      label: editing == null ? 'Add' : 'Save',
                      onPressed: _save,
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
