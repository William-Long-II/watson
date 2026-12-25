import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../search/fuzzy.dart';
import '../search/result.dart';
import 'settings/controls.dart';
import 'theme.dart';
import 'words.dart';

/// What can be done with [result], over the bottom right of the list.
/// Typing narrows it, ↑↓ move, Enter runs the one chosen (twice, for
/// one that asks first), and Esc or ← at the start of the field goes
/// back to the search field.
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

/// An action, and the keys that run it without the list, if any.
typedef _Entry = ({ResultAction action, String? keys});

class _ActionListState extends State<ActionList> {
  final _filter = TextEditingController();
  final _focus = FocusNode(debugLabel: 'actions');
  final _scroll = ScrollController();
  var _selected = 0;

  /// The action whose [ResultAction.confirm] is showing, which the
  /// next Enter runs. Choosing another row puts it away.
  ResultAction? _asking;
  late final List<_Entry> _all = [
    if (widget.result.action is! NoAction)
      (action: widget.result.action, keys: 'Enter'),
    for (final (i, action) in widget.result.more.indexed)
      (action: action, keys: i == 0 ? '$mainKey+Enter' : null),
  ];
  late List<_Entry> _shown = _all;

  @override
  void initState() {
    super.initState();
    // Taken from the search field, which autofocus alone would leave it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focus.requestFocus();
      _sayChosen();
    });
  }

  @override
  void dispose() {
    _filter.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _narrow(String text) {
    final query = text.trim().toLowerCase();
    setState(() {
      _shown = [
        for (final entry in _all)
          if (fuzzyMatch(query, entry.action.label.toLowerCase()) != null)
            entry,
      ];
      _choose(0);
    });
    _show();
    _sayChosen();
  }

  /// Call within setState.
  void _choose(int index) {
    _selected = index;
    _asking = null;
  }

  void _run(ResultAction action) {
    final question = action.confirm;
    if (question == null || identical(action, _asking)) {
      widget.onRun(action);
      return;
    }
    setState(() => _asking = action);
    announce(context, question);
  }

  void _move(int delta) {
    if (_shown.isEmpty) return;
    setState(() => _choose((_selected + delta) % _shown.length));
    _show();
    _sayChosen();
  }

  /// Keeps the chosen row in view when there are more than fit.
  void _show() {
    final top = _selected * ActionList.rowHeight;
    reveal(_scroll, top, top + ActionList.rowHeight);
  }

  void _sayChosen() => announce(
    context,
    _shown.isEmpty
        ? 'No actions'
        : '${_shown[_selected].action.label}, '
              '${_selected + 1} of ${_shown.length}',
  );

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final firstPress = event is KeyDownEvent;
    final keys = HardwareKeyboard.instance;
    final command = keys.isControlPressed || keys.isMetaPressed;
    final cursor = _filter.selection;
    // An empty field may have no cursor yet, which counts as the start.
    final atStart = cursor.isCollapsed && cursor.baseOffset <= 0;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        _move(1);
      case LogicalKeyboardKey.arrowUp:
        _move(-1);
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        if (firstPress && _shown.isNotEmpty) {
          _run(_shown[_selected].action);
        }
      // Kept, so focus stays in the list.
      case LogicalKeyboardKey.tab:
        break;
      case LogicalKeyboardKey.escape:
        if (firstPress) widget.onClose();
      case LogicalKeyboardKey.keyK when command:
        if (firstPress) widget.onClose();
      case LogicalKeyboardKey.arrowLeft when atStart:
        if (firstPress) widget.onClose();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Widget _row(Palette palette, int i, _Entry entry) {
    final asking = identical(entry.action, _asking);
    final label = asking ? entry.action.confirm! : entry.action.label;
    return ChoiceRow(
      label: label,
      selected: i == _selected,
      height: ActionList.rowHeight,
      onHover: () => setState(() => _choose(i)),
      onTap: () => _run(entry.action),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: asking ? palette.warnText : palette.text,
                ),
              ),
            ),
            if (entry.keys case final keys? when !asking) KeyCap(keys),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    return Container(
      width: 270,
      margin: const EdgeInsets.all(8),
      padding: const EdgeInsets.only(top: 4),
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
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
              child: Text(
                widget.result.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: palette.faint),
              ),
            ),
            // Scrolls when a script gives more than the window holds;
            // the title above and the field below stay put.
            Flexible(
              child: ListView(
                controller: _scroll,
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                children: [
                  for (final (i, entry) in _shown.indexed)
                    _row(palette, i, entry),
                ],
              ),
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
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: BareField(
                controller: _filter,
                focusNode: _focus,
                onKey: _onKey,
                onChanged: _narrow,
                hint: 'Search actions',
                size: 12.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
