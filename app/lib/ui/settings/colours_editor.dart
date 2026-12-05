import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/custom_scheme.dart';
import '../../state/settings.dart';
import '../theme.dart';
import 'controls.dart';

/// One of a scheme's five colours, as the editor names it.
enum _Token {
  background('Background', 'Behind everything.'),
  text('Text', 'Titles and what you type. Quieter text is a fade of it.'),
  border('Border', 'Dividers and outlines.'),
  selected('Selected row', 'Behind the row in focus.'),
  accent('Accent', 'The cursor and the letters that matched.');

  const _Token(this.label, this.detail);
  final String label;
  final String detail;

  int of(CustomScheme scheme) => switch (this) {
    background => scheme.background,
    text => scheme.text,
    border => scheme.border,
    selected => scheme.selected,
    accent => scheme.accent,
  };

  CustomScheme put(CustomScheme scheme, int rgb) => switch (this) {
    background => scheme.copyWith(background: rgb),
    text => scheme.copyWith(text: rgb),
    border => scheme.copyWith(border: rgb),
    selected => scheme.copyWith(selected: rgb),
    accent => scheme.copyWith(accent: rgb),
  };
}

/// The name and colours of the scheme [id], which is the one in use,
/// so the window itself shows each change as it is typed. Something
/// that is not a colour is said to be so and is not kept.
class ColoursEditor extends ConsumerStatefulWidget {
  const ColoursEditor({super.key, required this.id});

  final String id;

  @override
  ConsumerState<ColoursEditor> createState() => _ColoursEditorState();
}

class _ColoursEditorState extends ConsumerState<ColoursEditor> {
  late final TextEditingController _name;
  late final Map<_Token, TextEditingController> _fields;
  final _wrong = <_Token>{};
  bool _nameless = false;

  CustomScheme? get _scheme {
    for (final scheme in ref.read(settingsProvider).customSchemes) {
      if (scheme.id == widget.id) return scheme;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    final scheme = _scheme;
    _name = TextEditingController(text: scheme?.name ?? '');
    _fields = {
      for (final token in _Token.values)
        token: TextEditingController(
          text: scheme == null ? '' : hex(token.of(scheme)),
        ),
    };
  }

  @override
  void dispose() {
    _name.dispose();
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  void _named(String text) {
    final name = text.trim();
    setState(() => _nameless = name.isEmpty);
    final scheme = _scheme;
    if (name.isEmpty || scheme == null) return;
    ref
        .read(settingsProvider.notifier)
        .changeCustomScheme(scheme.copyWith(name: name));
  }

  void _typed(_Token token, String text) {
    final rgb = parseHex(text);
    setState(() => rgb == null ? _wrong.add(token) : _wrong.remove(token));
    final scheme = _scheme;
    if (rgb == null || scheme == null) return;
    ref
        .read(settingsProvider.notifier)
        .changeCustomScheme(token.put(scheme, rgb));
  }

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final scheme = ref.watch(
      settingsProvider.select(
        (s) => s.customSchemes.where((c) => c.id == widget.id).firstOrNull,
      ),
    );
    if (scheme == null) return const SizedBox();

    return SettingsGroup(
      title: 'Edit ${scheme.name}',
      children: [
        SettingsRow(
          title: 'Name',
          note: _nameless ? 'A name is needed.' : null,
          control: SizedBox(
            width: 170,
            child: SettingsInput(
              controller: _name,
              hint: 'My colours',
              onChanged: _named,
            ),
          ),
        ),
        for (final token in _Token.values)
          SettingsRow(
            key: ValueKey('colour-${token.name}'),
            leading: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: Color(0xFF000000 | token.of(scheme)),
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: palette.ink(0x40)),
              ),
            ),
            title: token.label,
            detail: token.detail,
            note: _wrong.contains(token)
                ? 'Write a colour as #RRGGBB, such as #E8A33D.'
                : null,
            control: SizedBox(
              width: 92,
              child: SettingsInput(
                controller: _fields[token]!,
                hint: '#RRGGBB',
                mono: true,
                onChanged: (text) => _typed(token, text),
              ),
            ),
          ),
        SettingsRow(
          title: 'Delete these colours',
          detail: 'Watson\'s own take their place.',
          control: SettingsButton(
            label: 'Delete',
            onPressed: () => ref
                .read(settingsProvider.notifier)
                .removeCustomScheme(widget.id),
          ),
        ),
      ],
    );
  }
}
