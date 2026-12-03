import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../notes/note_store.dart';
import '../state/bar_controller.dart';
import 'settings/controls.dart';
import 'theme.dart';

/// One note, filling the window. There is no Save: what is typed is
/// kept as the note is left, by Esc, by the hotkey or by going to
/// another window.
class NoteView extends ConsumerStatefulWidget {
  const NoteView({super.key});

  @override
  ConsumerState<NoteView> createState() => _NoteViewState();
}

class _NoteViewState extends ConsumerState<NoteView> {
  late final TextEditingController _text;
  final _focus = FocusNode(debugLabel: 'note');
  bool _deleting = false;

  BarController get _controller => ref.read(barControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    final text = ref.read(barControllerProvider).noteText;
    _text = TextEditingController.fromValue(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      ),
    );
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    _controller.closeNote();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final isNew = ref.watch(
      barControllerProvider.select((s) => s.note == null),
    );
    final title = ref.watch(
      barControllerProvider.select(
        (s) =>
            s.noteText.trim().isEmpty ? 'New note' : Note.titleOf(s.noteText),
      ),
    );

    return Focus(
      onKeyEvent: _onKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: Metrics.searchHeight,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  RowButton(
                    label: 'Back to search',
                    icon: Icons.arrow_back_rounded,
                    onPressed: _controller.closeNote,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: palette.text,
                      ),
                    ),
                  ),
                  if (!isNew) ...[
                    const SizedBox(width: 12),
                    SettingsButton(
                      label: _deleting ? 'Really delete?' : 'Delete',
                      onPressed: () {
                        if (_deleting) return _controller.deleteNote();
                        setState(() => _deleting = true);
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
          Container(height: 1, color: palette.line),
          Expanded(
            child: TextField(
              controller: _text,
              focusNode: _focus,
              autofocus: true,
              expands: true,
              maxLines: null,
              textAlignVertical: TextAlignVertical.top,
              onChanged: (text) {
                if (_deleting) setState(() => _deleting = false);
                _controller.noteChanged(text);
              },
              cursorColor: palette.accent,
              cursorWidth: 1.5,
              style: TextStyle(fontSize: 14, height: 1.5, color: palette.text),
              decoration: InputDecoration(
                isCollapsed: true,
                contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                hintText: 'The first line is the note\'s title',
                hintStyle: TextStyle(
                  fontSize: 14,
                  height: 1.5,
                  color: palette.faint,
                ),
              ),
            ),
          ),
          Container(height: 1, color: palette.line),
          SizedBox(
            height: Metrics.footerHeight,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  const KeyCap('Esc'),
                  const SizedBox(width: 5),
                  Text(
                    'Save and go back',
                    style: TextStyle(fontSize: 11.5, color: palette.faint),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Kept as a text file in the notes folder',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: TextStyle(fontSize: 11.5, color: palette.faint),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
