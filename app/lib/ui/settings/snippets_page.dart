import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../snippets/snippet.dart';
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
  final _keyword = TextEditingController();
  final _name = TextEditingController();
  final _text = TextEditingController();
  String? _problem;

  /// The snippet the form is changing; null when it is adding one.
  Snippet? _editing;

  @override
  void dispose() {
    _keyword.dispose();
    _name.dispose();
    _text.dispose();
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
    final problem = snippet.problem([
      for (final other in snippets)
        if (other != editing) other,
    ]);
    if (problem != null) return setState(() => _problem = problem);
    ref.read(settingsProvider.notifier).setSnippets([
      // A changed snippet keeps its place in the list.
      for (final other in snippets) other == editing ? snippet : other,
      if (editing == null || !snippets.contains(editing)) snippet,
    ]);
    _fill(null);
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
                // Names line up once any snippet has a keyword.
                leading: snippet.keyword.isNotEmpty
                    ? KeyCap(snippet.keyword)
                    : (anyKeyword ? const SizedBox.shrink() : null),
                control: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _RowButton(
                      label: 'Change ${snippet.name}',
                      icon: Icons.edit_outlined,
                      onPressed: () => _fill(snippet),
                    ),
                    const SizedBox(width: 2),
                    _RowButton(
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
                                '{clipboard} are filled in when it is pasted.',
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

/// A small icon at the end of a row.
class _RowButton extends StatelessWidget {
  const _RowButton({
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    return Tooltip(
      message: label,
      child: Pressable(
        label: label,
        onPressed: onPressed,
        builder: (context, hovered, focused) => Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: hovered ? palette.ink(0x14) : null,
            borderRadius: BorderRadius.circular(7),
            border: focusRing(palette, focused),
          ),
          child: Icon(icon, size: 14, color: palette.dim),
        ),
      ),
    );
  }
}
