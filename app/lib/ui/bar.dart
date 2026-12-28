import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../search/result.dart';
import '../state/bar_controller.dart';
import '../state/icons.dart';
import '../state/providers.dart';
import 'action_list.dart';
import 'hints.dart';
import 'note_view.dart';
import 'preview.dart';
import 'settings/controls.dart';
import 'settings/settings_view.dart';
import 'theme.dart';
import 'welcome_view.dart';
import 'words.dart';

/// The whole launcher: a search row, the results under their headings
/// and a footer of key hints. ↑↓ move (and wrap), PgUp/PgDn jump, Enter
/// runs the highlighted row, Ctrl+K or → lists what else it can do,
/// Ctrl+P shows it in a pane at the right, Esc closes.
class Bar extends ConsumerStatefulWidget {
  const Bar({super.key});

  @override
  ConsumerState<Bar> createState() => _BarState();
}

class _BarState extends ConsumerState<Bar> with SingleTickerProviderStateMixin {
  /// Replaced, not cleared, to forget its undo history; see
  /// [_forgetUndo].
  var _query = TextEditingController();
  final _focus = FocusNode(debugLabel: 'bar');
  final _scroll = ScrollController();
  late final _appear = AnimationController(
    vsync: this,
    duration: Motion.appear,
    value: ref.read(barControllerProvider).visible ? 1 : 0,
  );
  int? _outlined;

  /// The result whose action list is open, if one is.
  SearchResult? _actionsOf;

  /// Whether the preview pane is open. It stays open from row to row
  /// until put away, or the bar hides.
  bool _previewing = false;

  /// Whether Ctrl (Cmd) is down, so rows show the number that opens them.
  bool _numbered = false;

  /// What the chosen row asks before doing what cannot be taken back,
  /// and of which of its actions; a second Enter or click does it.
  ({String key, String question})? _asking;

  BarController get _controller => ref.read(barControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onAnyKey);
  }

  /// Sees every key, wherever focus is, and leaves it to others.
  bool _onAnyKey(KeyEvent event) {
    // Keys let go after the bar hid change nothing.
    final held = _numberHeld && ref.read(barControllerProvider).visible;
    if (held != _numbered) setState(() => _numbered = held);
    return false;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The outline is drawn by Windows, which has to be told its colour.
    final palette = Palette.of(context);
    if (_outlined != palette.borderRgb) {
      _outlined = palette.borderRgb;
      unawaited(ref.read(barWindowProvider).setBorderColor(palette.borderRgb));
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onAnyKey);
    _query.dispose();
    _focus.dispose();
    _scroll.dispose();
    _appear.dispose();
    super.dispose();
  }

  /// Starts the field's undo history afresh, so Ctrl+Z cannot bring
  /// back a value typed for a snippet field. The history belongs to the
  /// field's controller, so a new controller is the only way to drop it.
  void _forgetUndo() {
    final old = _query;
    setState(() => _query = TextEditingController.fromValue(old.value));
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  void _onChanged(String text) {
    final timings = ref.read(timingsProvider);
    final clock = timings.enabled ? (Stopwatch()..start()) : null;
    _controller.setQuery(text);
    if (clock == null) return;
    WidgetsBinding.instance.endOfFrame.then((_) {
      timings.ms('key', clock.elapsedMicroseconds / 1000, 'len=${text.length}');
    });
  }

  void _onShown(double nativeMs) {
    // In Settings the field is not on screen to take the keyboard.
    if (_focus.context != null) _focus.requestFocus();
    final timings = ref.read(timingsProvider);
    if (!timings.enabled) return;
    final clock = Stopwatch()..start();
    WidgetsBinding.instance.endOfFrame.then((_) {
      timings.ms('show', nativeMs + clock.elapsedMicroseconds / 1000);
    });
  }

  /// Scrolls just far enough to bring the highlighted row into view,
  /// keeping its heading visible when it is the first under one.
  void _reveal(int index) {
    var y = Metrics.listPadding;
    var i = 0;
    double? top;
    var firstInSection = false;
    for (final section in ref.read(barControllerProvider).sections) {
      y += Metrics.headerHeight;
      for (var j = 0; j < section.results.length; j++) {
        if (i == index) {
          top = y;
          firstInSection = j == 0;
        }
        y += Metrics.rowHeight;
        i++;
      }
    }
    if (top == null) return;
    final lead = firstInSection ? Metrics.headerHeight : 0.0;
    reveal(
      _scroll,
      index == 0 ? 0 : top - lead,
      top + Metrics.rowHeight + Metrics.listPadding,
    );
  }

  /// Opens the highlighted result's action list. False when it offers
  /// nothing beyond Enter.
  bool _openActions() {
    final result = ref.read(barControllerProvider).selectedResult;
    if (result == null || result.more.isEmpty) return false;
    setState(() => _actionsOf = result);
    return true;
  }

  /// Puts the action list away. The search field has the keys again
  /// once the list's own field is gone.
  void _closeActions({bool say = true}) {
    if (_actionsOf == null) return;
    setState(() => _actionsOf = null);
    if (say) _sayChosen();
  }

  void _sayChosen() {
    final state = ref.read(barControllerProvider);
    if (!state.visible) return;
    final title = state.selectedResult?.title;
    announce(
      context,
      title != null
          ? '$title, ${state.selected + 1} of ${state.results.length}'
          : state.results.isEmpty
          ? 'No results'
          : state.results.length == 1
          ? '1 result, none chosen'
          : '${state.results.length} results, none chosen',
    );
  }

  void _runAction(ResultAction action) {
    final result = _actionsOf;
    if (result == null) return;
    final said = _said(action);
    _closeActions(say: said == null);
    if (said != null) announce(context, said);
    unawaited(_controller.run(result, action));
  }

  /// What is said for [action] in place of the row's name: a deleted
  /// row is about to go, and a marked one has not changed its name.
  static String? _said(ResultAction action) => switch (action) {
    Forget() => 'Deleted',
    MarkCopy(:final marked) => marked ? 'Unmarked' : 'Marked',
    _ => null,
  };

  /// Opens the chosen row with [other], or its own action; one that
  /// asks first is done only when asked again.
  void _openChosen([ResultAction? other]) {
    final result = ref.read(barControllerProvider).selectedResult;
    final action = other ?? result?.action;
    final question = action?.confirm;
    final key = '${result?.id} ${action?.label}';
    if (question != null && _asking?.key != key) {
      setState(() => _asking = (key: key, question: question));
      announce(context, question);
      return;
    }
    _stopAsking();
    if (other is MarkCopy) announce(context, _said(other)!);
    unawaited(_controller.openSelected(other));
  }

  void _setPreviewing(bool previewing) {
    if (previewing == _previewing) return;
    setState(() => _previewing = previewing);
    announce(context, previewing ? 'Preview shown' : 'Preview hidden');
  }

  void _stopAsking() {
    if (_asking != null) setState(() => _asking = null);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final firstPress = event is KeyDownEvent;
    final cursor = _query.selection;
    final atEnd = cursor.isCollapsed && cursor.baseOffset == _query.text.length;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        _controller.move(1, wrap: true);
      case LogicalKeyboardKey.arrowUp:
        // Held down, Up moves the highlight: each query put back is
        // searched again.
        if (!firstPress || !_controller.recallEarlier()) {
          _controller.move(-1, wrap: true);
        }
      case LogicalKeyboardKey.pageDown:
        _controller.move(8);
      case LogicalKeyboardKey.pageUp:
        _controller.move(-8);
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        if (firstPress) {
          final result = ref.read(barControllerProvider).selectedResult;
          final more = result?.more ?? const <ResultAction>[];
          // Shift marks a clipboard entry; elsewhere it is plain Enter.
          final mark = HardwareKeyboard.instance.isShiftPressed
              ? more.whereType<MarkCopy>().firstOrNull
              : null;
          _openChosen(mark ?? (_commandHeld ? more.firstOrNull : null));
        }
      // Kept from the field even with no list to open: on a Mac, Ctrl+K
      // there would delete to the end of the line.
      case LogicalKeyboardKey.keyK when _commandHeld:
        if (firstPress) _openActions();
      case LogicalKeyboardKey.arrowRight when atEnd:
        // At the end of the field → has nothing else to do.
        if (!firstPress || !_openActions()) return KeyEventResult.ignored;
      // Always kept: Tab must never leave the search field.
      case LogicalKeyboardKey.tab:
        if (!firstPress) break;
        if (HardwareKeyboard.instance.isShiftPressed) {
          _controller.goUp();
        } else {
          _controller.complete();
        }
      case LogicalKeyboardKey.escape:
        // Partway through a snippet's fields, Escape goes back a step
        // rather than closing the bar, and it puts the preview away
        // first.
        if (!firstPress) break;
        if (_previewing) {
          _setPreviewing(false);
        } else if (!_controller.stopFilling()) {
          unawaited(_controller.dismiss());
        }
      case LogicalKeyboardKey.keyP when _commandHeld:
        if (firstPress) _setPreviewing(!_previewing);
      case LogicalKeyboardKey.comma when _commandHeld:
        if (firstPress) _controller.openSettings();
      case final key when _numberHeld && _digits.contains(key):
        if (!firstPress) break;
        final sections = ref.read(barControllerProvider).sections;
        final rows = _rowsInView(sections, _scroll);
        final n = _digits.indexOf(key) % 9;
        if (n < rows.length) {
          _controller.select(rows[n]);
          _openChosen();
        }
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(barControllerProvider.select((s) => s.query), (_, query) {
      // Dismissing clears the query from outside the field.
      if (_query.text != query) {
        // With the cursor at the end, ready for more typing.
        _query.value = TextEditingValue(
          text: query,
          selection: TextSelection.collapsed(offset: query.length),
        );
      }
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });
    // A snippet field asked for, taken, stopped or closed: what was
    // typed for it is not to come back with Ctrl+Z.
    ref.listen(barControllerProvider.select((s) => s.filling), (_, _) {
      _forgetUndo();
    });
    ref.listen(barControllerProvider.select((s) => s.selected), (_, index) {
      _reveal(index);
    });
    // Another row, or this one found again by other words: asked anew.
    ref.listen(
      barControllerProvider.select((s) => (s.query, s.selectedResult?.id)),
      (_, _) => _stopAsking(),
    );
    // The list belongs to one row: another chosen, it goes.
    ref.listen(barControllerProvider.select((s) => s.selectedResult?.id), (
      _,
      id,
    ) {
      // The listener below says which row it is.
      if (id != _actionsOf?.id) _closeActions(say: false);
    });
    // The keyboard stays in the field, so a screen reader is not told
    // which row is chosen unless it is said.
    ref.listen(
      barControllerProvider.select(
        (s) => (s.selectedResult?.title, s.selected, s.results.length),
      ),
      (_, _) => _sayChosen(),
    );
    ref.listen(barControllerProvider.select((s) => s.lastShown), (_, shown) {
      if (shown != null) _onShown(shown.nativeMs);
    });
    ref.listen(barControllerProvider.select((s) => s.visible), (_, visible) {
      // Hidden, the window keeps its last frame. Leaving it blank means
      // the next show starts from blank instead of flashing the old bar.
      if (visible) {
        unawaited(_appear.forward(from: 0));
      } else {
        _appear.value = 0;
        // Ctrl may be let go in another window, unseen.
        setState(() {
          _numbered = false;
          _previewing = false;
        });
        _stopAsking();
        // Clearing the query usually chooses another row, which closes
        // it too, but not when that row is first under Recent.
        _closeActions(say: false);
      }
    });

    final page = ref.watch(barControllerProvider.select((s) => s.page));
    final field = ref.watch(
      barControllerProvider.select((s) => s.filling?.field),
    );
    final palette = Palette.of(context);
    final arrive = CurvedAnimation(parent: _appear, curve: Curves.easeOut);
    return Scaffold(
      body: FadeTransition(
        opacity: arrive,
        child: ScaleTransition(
          scale: Tween(begin: 0.98, end: 1.0).animate(arrive),
          alignment: Alignment.topCenter,
          child: switch (page) {
            BarPage.settings => const SettingsView(),
            BarPage.note => const NoteView(),
            BarPage.welcome => const WelcomeView(),
            BarPage.search => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SearchRow(
                  controller: _query,
                  focusNode: _focus,
                  onKey: _onKey,
                  onChanged: _onChanged,
                  field: field,
                ),
                Container(height: 1, color: palette.line),
                Expanded(
                  child: Stack(
                    children: [
                      // The window keeps its size; the list gives up the
                      // pane's width.
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: _Results(
                              scroll: _scroll,
                              numbered: _numbered && _actionsOf == null,
                              asking: _asking?.question,
                              onOpen: (i) {
                                _controller.select(i);
                                _openChosen();
                              },
                            ),
                          ),
                          if (_previewing) ...[
                            Container(width: 1, color: palette.line),
                            const _Preview(),
                          ],
                        ],
                      ),
                      if (_actionsOf case final result?) ...[
                        // A click anywhere else puts the list away.
                        Positioned.fill(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: _closeActions,
                          ),
                        ),
                        Align(
                          alignment: Alignment.bottomRight,
                          child: ActionList(
                            key: ValueKey(result.id),
                            result: result,
                            onRun: _runAction,
                            onClose: _closeActions,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Container(height: 1, color: palette.line),
                _Footer(previewing: _previewing),
              ],
            ),
          },
        ),
      ),
    );
  }
}

class _SearchRow extends StatelessWidget {
  const _SearchRow({
    required this.controller,
    required this.focusNode,
    required this.onKey,
    required this.onChanged,
    this.field,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final FocusOnKeyEventCallback onKey;
  final ValueChanged<String> onChanged;

  /// The snippet field being asked for, if one is.
  final String? field;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    return SizedBox(
      height: Metrics.searchHeight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Icon(
              field == null ? Icons.search_rounded : Icons.edit_rounded,
              size: 18,
              color: palette.dim,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: BareField(
                controller: controller,
                focusNode: focusNode,
                onKey: onKey,
                onChanged: onChanged,
                hint: field ?? 'Search apps, files and the web, or type a sum',
                size: 15.5,
                autofocus: true,
              ),
            ),
            const SizedBox(width: 10),
            const KeyCap('Esc'),
          ],
        ),
      ),
    );
  }
}

class _Results extends ConsumerWidget {
  const _Results({
    required this.scroll,
    required this.numbered,
    required this.asking,
    required this.onOpen,
  });

  final ScrollController scroll;

  /// Whether rows in view show the number that opens them.
  final bool numbered;

  /// What the chosen row asks before it is opened, if it is asking.
  final String? asking;
  final void Function(int index) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sections = ref.watch(barControllerProvider.select((s) => s.sections));
    final selected = ref.watch(barControllerProvider.select((s) => s.selected));
    final icons = ref.watch(iconsProvider);
    if (sections.isEmpty) return const _Empty();

    final controller = ref.read(barControllerProvider.notifier);
    Widget list(List<int> inView) {
      final rows = <Widget>[];
      var index = 0;
      for (final section in sections) {
        rows.add(_Header(section.title));
        for (final result in section.results) {
          final i = index++;
          final number = inView.indexOf(i) + 1;
          rows.add(
            ResultRow(
              key: ValueKey('row-${section.title}-${result.id}'),
              result: result,
              icon: icons[result.iconPath],
              selected: i == selected,
              number: number > 0 ? number : null,
              asking: i == selected ? asking : null,
              onHover: () => controller.select(i),
              onTap: () => onOpen(i),
            ),
          );
        }
      }
      // At most fifty rows, so they are all built; headings make the
      // heights uneven, which a lazy list would have to measure.
      return ListView(
        controller: scroll,
        padding: const EdgeInsets.symmetric(vertical: Metrics.listPadding),
        children: rows,
      );
    }

    // Built the same way either way, or the list would be made anew and
    // lose its scroll. Which rows are in view changes as it scrolls.
    return ListenableBuilder(
      listenable: numbered ? scroll : const AlwaysStoppedAnimation(0),
      builder: (_, _) =>
          list(numbered ? _rowsInView(sections, scroll) : const []),
    );
  }
}

/// The rows at least half in view, at most nine: those Ctrl+1 to
/// Ctrl+9 open. Heights are fixed, so where each row is needs no
/// measuring.
List<int> _rowsInView(List<ResultSection> sections, ScrollController scroll) {
  if (!scroll.hasClients) return const [];
  final top = scroll.offset;
  final bottom = top + scroll.position.viewportDimension;
  final rows = <int>[];
  var y = Metrics.listPadding;
  var index = 0;
  for (final section in sections) {
    y += Metrics.headerHeight;
    for (var i = 0; i < section.results.length; i++, index++) {
      final middle = y + Metrics.rowHeight / 2;
      if (middle > bottom || rows.length == 9) return rows;
      if (middle >= top) rows.add(index);
      y += Metrics.rowHeight;
    }
  }
  return rows;
}

const _digits = [
  LogicalKeyboardKey.digit1,
  LogicalKeyboardKey.digit2,
  LogicalKeyboardKey.digit3,
  LogicalKeyboardKey.digit4,
  LogicalKeyboardKey.digit5,
  LogicalKeyboardKey.digit6,
  LogicalKeyboardKey.digit7,
  LogicalKeyboardKey.digit8,
  LogicalKeyboardKey.digit9,
  LogicalKeyboardKey.numpad1,
  LogicalKeyboardKey.numpad2,
  LogicalKeyboardKey.numpad3,
  LogicalKeyboardKey.numpad4,
  LogicalKeyboardKey.numpad5,
  LogicalKeyboardKey.numpad6,
  LogicalKeyboardKey.numpad7,
  LogicalKeyboardKey.numpad8,
  LogicalKeyboardKey.numpad9,
];

class _Header extends StatelessWidget {
  const _Header(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: Metrics.headerHeight,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
        child: Text(
          title.toUpperCase(),
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.8,
            color: Palette.of(context).faint,
          ),
        ),
      ),
    );
  }
}

/// One result in the list: its icon, title (cut short with "…" when it is
/// too long), subtitle, and at the right what Enter or a number does.
class ResultRow extends StatelessWidget {
  const ResultRow({
    super.key,
    required this.result,
    required this.icon,
    required this.selected,
    required this.number,
    required this.asking,
    required this.onHover,
    required this.onTap,
  });

  final SearchResult result;
  final ui.Image? icon;
  final bool selected;

  /// Shown, while Ctrl (Cmd) is down, in place of what Enter does.
  final int? number;

  /// Said in place of what Enter does, until Enter is pressed again.
  final String? asking;
  final VoidCallback onHover;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final subtitle = result.subtitle;
    return ChoiceRow(
      label: result.title,
      selected: selected,
      height: Metrics.rowHeight,
      onHover: onHover,
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 2.5,
            height: 18,
            decoration: BoxDecoration(
              color: selected ? palette.accent : null,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox.square(
            dimension: Metrics.iconSize,
            child: icon == null
                ? switch (result.kind) {
                    // Shown until the app's own icon is read.
                    ResultKind.app => DecoratedBox(
                      decoration: BoxDecoration(
                        color: palette.ink(0x0F),
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                    ResultKind.window => Icon(
                      Icons.web_asset_rounded,
                      size: Metrics.iconSize - 2,
                      color: palette.dim,
                    ),
                    ResultKind.ask => Icon(
                      Icons.auto_awesome_outlined,
                      size: Metrics.iconSize - 2,
                      color: palette.dim,
                    ),
                    ResultKind.tab => Icon(
                      Icons.tab_rounded,
                      size: Metrics.iconSize - 2,
                      color: palette.dim,
                    ),
                    ResultKind.bookmark => Icon(
                      Icons.bookmark_border_rounded,
                      size: Metrics.iconSize - 2,
                      color: palette.dim,
                    ),
                    ResultKind.history => Icon(
                      Icons.history_rounded,
                      size: Metrics.iconSize - 2,
                      color: palette.dim,
                    ),
                    ResultKind.file => Icon(
                      Icons.insert_drive_file_outlined,
                      size: Metrics.iconSize - 3,
                      color: palette.dim,
                    ),
                    ResultKind.note => Icon(
                      Icons.sticky_note_2_outlined,
                      size: Metrics.iconSize - 2,
                      color: palette.dim,
                    ),
                    ResultKind.calculator => Icon(
                      Icons.calculate_outlined,
                      size: Metrics.iconSize,
                      color: palette.accent,
                    ),
                    ResultKind.clipboard => _clipboardIcon(result, palette),
                    ResultKind.scene => Icon(
                      Icons.layers_outlined,
                      size: Metrics.iconSize - 2,
                      color: palette.dim,
                    ),
                    ResultKind.script => _scriptIcon(result, palette),
                    ResultKind.snippet => Icon(
                      Icons.notes_rounded,
                      size: Metrics.iconSize - 2,
                      color: palette.dim,
                    ),
                    ResultKind.emoji => _character(result.emoji ?? '', palette),
                    ResultKind.command => Icon(
                      Icons.bolt_rounded,
                      size: Metrics.iconSize - 1,
                      color: palette.accent,
                    ),
                    ResultKind.web => Icon(
                      Icons.public_rounded,
                      size: Metrics.iconSize - 2,
                      color: palette.dim,
                    ),
                  }
                : RawImage(image: icon, filterQuality: FilterQuality.medium),
          ),
          const SizedBox(width: 10),
          // The title as long as it is, the rest for the subtitle; a
          // title too long for the row, as in the list beside the
          // preview, is cut short before the keys at the right are.
          Expanded(
            child: LayoutBuilder(
              builder: (_, room) => Row(
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: room.maxWidth),
                    child: _Title(result: result, selected: selected),
                  ),
                  if (subtitle != null && subtitle.isNotEmpty)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 10),
                        child: Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: mono(size: 11.5, color: palette.faint),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          // A question outranks the number: it says what the key will do.
          if (asking case final asking?) ...[
            const SizedBox(width: 10),
            Text(
              asking,
              style: TextStyle(fontSize: 11.5, color: palette.warnText),
            ),
          ] else if (number != null) ...[
            const SizedBox(width: 10),
            KeyCap('$number'),
          ] else if (selected && result.action.label.isNotEmpty) ...[
            const SizedBox(width: 10),
            const KeyCap('Enter'),
            const SizedBox(width: 6),
            // A script names its own actions, so the label may be long.
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Text(
                result.action.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: palette.text),
              ),
            ),
          ],
          const SizedBox(width: 10),
        ],
      ),
    );
  }
}

/// A result's title with the letters the query matched picked out.
class _Title extends StatelessWidget {
  const _Title({required this.result, required this.selected});

  final SearchResult result;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final base = TextStyle(
      fontSize: 13.5,
      color: palette.text,
      fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
    );
    final matched = base.copyWith(
      color: palette.accent,
      fontWeight: FontWeight.w600,
    );
    final title = result.title;
    final hits = result.highlights.toSet();
    final spans = <TextSpan>[];
    var start = 0;
    for (var i = 1; i <= title.length; i++) {
      // Close a run where the matched-ness changes, and at the end.
      if (i < title.length && hits.contains(i) == hits.contains(start)) {
        continue;
      }
      spans.add(
        TextSpan(
          text: title.substring(start, i),
          style: hits.contains(start) ? matched : base,
        ),
      );
      start = i;
    }
    return Text.rich(
      TextSpan(children: spans),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _Empty extends ConsumerWidget {
  const _Empty();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = Palette.of(context);
    final indexing = ref.watch(barControllerProvider.select((s) => s.indexing));
    final query = ref.watch(
      barControllerProvider.select((s) => s.query.trim()),
    );
    final String headline;
    final String? advice;
    if (indexing) {
      headline = 'Finding your apps…';
      advice = null;
    } else if (query.isEmpty) {
      headline = 'No apps found';
      advice = 'Watson lists the apps in $appsPlace.';
    } else {
      headline = 'No matches for “$query”';
      advice = 'Try part of the name, or its initials.';
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(headline, style: TextStyle(fontSize: 13, color: palette.dim)),
          if (advice != null) ...[
            const SizedBox(height: 4),
            Text(advice, style: TextStyle(fontSize: 12, color: palette.faint)),
          ],
        ],
      ),
    );
  }
}

/// The pane, for whichever row is chosen.
class _Preview extends ConsumerWidget {
  const _Preview();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final result = ref.watch(
      barControllerProvider.select((s) => s.selectedResult),
    );
    return PreviewPane(result: result);
  }
}

class _Footer extends ConsumerWidget {
  const _Footer({required this.previewing});

  /// Whether the preview pane is open.
  final bool previewing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = Palette.of(context);
    final taken = ref.watch(barControllerProvider.select((s) => s.hotkeyTaken));
    final hotkey = ref.watch(barControllerProvider.select((s) => s.hotkey));
    final action = ref.watch(
      barControllerProvider.select((s) => s.selectedResult?.action.label),
    );
    final second = ref.watch(
      barControllerProvider.select(
        (s) => s.selectedResult?.more.firstOrNull?.label,
      ),
    );
    final filling = ref.watch(
      barControllerProvider.select((s) => s.filling != null),
    );
    final previewable = ref.watch(
      barControllerProvider.select(
        (s) => s.selectedResult != null && previewOf(s.selectedResult!) != null,
      ),
    );

    Widget pair(String keys, String label) => Padding(
      padding: const EdgeInsets.only(right: 14),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          KeyCap(keys),
          const SizedBox(width: 5),
          // A script's labels may be long; the hints after it stay.
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 160),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: palette.faint),
            ),
          ),
        ],
      ),
    );

    return SizedBox(
      height: Metrics.footerHeight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            // The warning on the right matters more, so hints that do
            // not fit beside it are left out whole, the least needed
            // first: what Esc does, then the preview key, stay longest.
            Expanded(
              child: Hints(
                hints: [
                  Hint(5, pair('↑↓', 'Move')),
                  if (action != null && action.isNotEmpty)
                    Hint(2, pair('Enter', action)),
                  if (second != null) ...[
                    Hint(4, pair('$mainKey+Enter', second)),
                    Hint(3, pair('$mainKey+K', 'Actions')),
                  ],
                  Hint(
                    0,
                    pair('Esc', filling || previewing ? 'Back' : 'Close'),
                  ),
                  if (previewing)
                    Hint(1, pair('$mainKey+P', 'Hide preview'))
                  else if (previewable)
                    Hint(1, pair('$mainKey+P', 'Preview')),
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (taken)
              Text(
                '${hotkey.label} is used by another app',
                style: TextStyle(fontSize: 11.5, color: palette.warnText),
              )
            else
              Text(hotkey.label, style: mono(size: 11, color: palette.faint)),
            const SizedBox(width: 10),
            // Not a Tab stop: Tab must never leave the search field.
            Tooltip(
              message: 'Settings ($mainKey+,)',
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: ref.read(barControllerProvider.notifier).openSettings,
                  child: Semantics(
                    button: true,
                    label: 'Settings',
                    child: Icon(
                      Icons.settings_outlined,
                      size: 15,
                      color: palette.faint,
                    ),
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

/// One character, such as an emoji, drawn as an icon.
Widget _character(String text, Palette palette) => FittedBox(
  child: Text(
    text,
    style: TextStyle(
      fontSize: Metrics.iconSize - 2,
      height: 1,
      color: palette.text,
    ),
  ),
);

/// What a script asked its row to show; the Scripts icon when it asked
/// for none, or for a picture that is missing or cannot be read. A
/// file the OS has no icon for comes here too, by having none.
Widget _scriptIcon(SearchResult result, Palette palette) {
  final standing = Icon(
    Icons.terminal_rounded,
    size: Metrics.iconSize - 2,
    color: palette.dim,
  );
  if (result.emoji case final emoji?) return _character(emoji, palette);
  if (result.picturePath case final path?) {
    return Image.file(
      File(path),
      fit: BoxFit.contain,
      // Decoded at the size it is drawn, not the size it was made.
      cacheWidth: 96,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, _, _) => standing,
    );
  }
  return standing;
}

/// A small copy of a copied picture, a page for copied files, and a
/// clipboard for text.
Widget _clipboardIcon(SearchResult result, Palette palette) {
  Widget icon(IconData data) =>
      Icon(data, size: Metrics.iconSize - 3, color: palette.dim);
  if (result.picturePath case final path?) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: Image.file(
        File(path),
        fit: BoxFit.cover,
        // Decoded at the size it is drawn, not the size it was copied.
        cacheWidth: 96,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => icon(Icons.image_outlined),
      ),
    );
  }
  return icon(
    result.action is PasteFiles
        ? Icons.insert_drive_file_outlined
        : Icons.content_paste_rounded,
  );
}

/// Ctrl, or Command as a Mac has it, is down.
bool get _commandHeld =>
    HardwareKeyboard.instance.isControlPressed ||
    HardwareKeyboard.instance.isMetaPressed;

/// Ctrl (Cmd) is down to open a row by number. Windows gives AltGr as
/// Ctrl and Alt, and AltGr and a digit types a character.
bool get _numberHeld => _commandHeld && !HardwareKeyboard.instance.isAltPressed;
