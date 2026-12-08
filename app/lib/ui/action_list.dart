import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../search/fuzzy.dart';
import '../search/result.dart';
import 'settings/controls.dart';
import 'theme.dart';
import 'words.dart';

/// What can be done with [result], over the bottom right of the list.
/// Typing narrows it, ↑↓ move, Enter runs the one chosen, and Esc or ←
/// at the start of the field goes back to the search field.
class ActionList extends StatefulWidget {
  const ActionList({
    super.key,
    required this.result,
    required this.onRun,
    required this.onClose,
  });

  final SearchResult result;
  final ValueChanged<ResultAction> onRun;
  final VoidCallback onClose;

  /// Height of one action's row.
  static const rowHeight = 32.0;

  @override
  State<ActionList> createState() => _ActionListState();
}

class _ActionListState extends State<ActionList> {
  final _filter = TextEditingController();
  final _focus = FocusNode(debugLabel: 'actions');
  var _selected = 0;
  late List<ResultAction> _shown = _all;

  List<ResultAction> get _all => [
    if (widget.result.action is! NoAction) widget.result.action,
    ...widget.result.more,
  ];

  @override
  void initState() {
    super.initState();
    // Taken from the search field, which autofocus alone would leave it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focus.requestFocus();
      _announce();
    });
  }

  @override
  void dispose() {
    _filter.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _narrow(String text) {
    final query = text.trim().toLowerCase();
    setState(() {
      _shown = [
        for (final action in _all)
          if (fuzzyMatch(query, action.label.toLowerCase()) != null) action,
      ];
      _selected = 0;
    });
    _announce();
  }

  void _move(int delta) {
    if (_shown.isEmpty) return;
    setState(() => _selected = (_selected + delta) % _shown.length);
    _announce();
  }

  /// The keyboard stays in the field, so a screen reader is told which
  /// action is chosen.
  void _announce() {
    if (!SemanticsBinding.instance.semanticsEnabled) return;
    final text = _shown.isEmpty
        ? 'No actions'
        : '${_shown[_selected].label}, ${_selected + 1} of ${_shown.length}';
    unawaited(
      SemanticsService.sendAnnouncement(
        View.of(context),
        text,
        TextDirection.ltr,
      ),
    );
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final firstPress = event is KeyDownEvent;
    final keys = HardwareKeyboard.instance;
    final command = keys.isControlPressed || keys.isMetaPressed;
    final atStart =
        _filter.selection == const TextSelection.collapsed(offset: 0);
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        _move(1);
      case LogicalKeyboardKey.arrowUp:
        _move(-1);
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        if (firstPress && _shown.isNotEmpty) widget.onRun(_shown[_selected]);
      case LogicalKeyboardKey.escape:
        if (firstPress) widget.onClose();
      case LogicalKeyboardKey.keyK when command:
        if (firstPress) widget.onClose();
      case LogicalKeyboardKey.arrowLeft when atStart || _filter.text.isEmpty:
        if (firstPress) widget.onClose();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// The keys that run [action] without opening this list.
  String? _keysFor(ResultAction action) {
    if (identical(action, widget.result.action)) return 'Enter';
    final second = widget.result.more.firstOrNull;
    return identical(action, second) ? '$mainKey+Enter' : null;
  }

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    return Container(
      width: 270,
      margin: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: palette.surface,
        border: Border.all(color: palette.line),
        borderRadius: BorderRadius.circular(9),
        boxShadow: const [
          BoxShadow(
            blurRadius: 16,
            color: Color(0x33000000),
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Semantics(
        container: true,
        label: 'Actions for ${widget.result.title}',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Text(
                widget.result.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: palette.faint),
              ),
            ),
            for (final (i, action) in _shown.indexed)
              _ActionRow(
                label: action.label,
                keys: _keysFor(action),
                selected: i == _selected,
                onHover: () => setState(() => _selected = i),
                onTap: () => widget.onRun(action),
              ),
            if (_shown.isEmpty)
              SizedBox(
                height: ActionList.rowHeight,
                child: Center(
                  child: Text(
                    'No actions match',
                    style: TextStyle(fontSize: 12, color: palette.faint),
                  ),
                ),
              ),
            const SizedBox(height: 4),
            Container(height: 1, color: palette.line),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Focus(
                onKeyEvent: _onKey,
                child: TextField(
                  controller: _filter,
                  focusNode: _focus,
                  onChanged: _narrow,
                  cursorColor: palette.accent,
                  cursorWidth: 1.5,
                  style: TextStyle(fontSize: 12.5, color: palette.text),
                  decoration: InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    hintText: 'Search actions',
                    hintStyle: TextStyle(fontSize: 12.5, color: palette.faint),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.label,
    required this.keys,
    required this.selected,
    required this.onHover,
    required this.onTap,
  });

  final String label;
  final String? keys;
  final bool selected;
  final VoidCallback onHover;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final keys = this.keys;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onHover: (_) {
        if (!selected) onHover();
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Semantics(
          button: true,
          selected: selected,
          label: label,
          child: Container(
            height: ActionList.rowHeight,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: selected ? palette.rowSelected : null,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: palette.text),
                  ),
                ),
                if (keys != null) KeyCap(keys),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
