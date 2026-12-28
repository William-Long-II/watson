import 'dart:async';
import 'dart:io';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../platform/platform.dart';
import '../theme.dart';

/// Something clickable that Tab also reaches and Enter or Space also
/// presses. [builder] is told when the pointer is over it and when the
/// keyboard is on it.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.onPressed,
    required this.builder,
    this.label,
    this.selected,
    this.toggled,
  });

  /// Null disables it.
  final VoidCallback? onPressed;
  final Widget Function(BuildContext context, bool hovered, bool focused)
  builder;

  /// What a screen reader calls it.
  final String? label;
  final bool? selected;
  final bool? toggled;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      selected: widget.selected,
      toggled: widget.toggled,
      child: FocusableActionDetector(
        enabled: enabled,
        mouseCursor: enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => widget.onPressed?.call(),
          ),
        },
        onShowHoverHighlight: (value) => setState(() => _hovered = value),
        // Only while the keyboard is in use, so a click leaves no ring.
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          child: widget.builder(context, _hovered && enabled, _focused),
        ),
      ),
    );
  }
}

/// The outline that shows where the keyboard is.
Border focusRing(Palette palette, bool focused) => Border.all(
  color: focused ? palette.accent.withValues(alpha: 0.6) : Colors.transparent,
);

/// A page's title and a line saying what it is for.
class SettingsHeader extends StatelessWidget {
  const SettingsHeader({
    super.key,
    required this.title,
    required this.subtitle,
  });

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
              color: palette.text,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: TextStyle(fontSize: 12.5, height: 1.4, color: palette.dim),
          ),
        ],
      ),
    );
  }
}

/// A titled card of rows with a line between each.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({
    super.key,
    required this.title,
    required this.children,
    this.padding = const EdgeInsets.symmetric(horizontal: 14),
  });

  final String title;
  final List<Widget> children;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 7),
            child: Text(
              title.toUpperCase(),
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
                color: palette.dim,
              ),
            ),
          ),
          Container(
            padding: padding,
            decoration: BoxDecoration(
              color: palette.card,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: palette.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, child) in children.indexed) ...[
                  if (i > 0) Container(height: 1, color: palette.line),
                  child,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A setting: its name and a line about it on the left, its control on
/// the right, and optionally a note underneath.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.title,
    this.detail,
    this.control,
    this.note,
    this.remark,
    this.leading,
  });

  /// Before the title, such as the keyword that triggers the row.
  final Widget? leading;
  final String title;
  final String? detail;
  final Widget? control;

  /// A problem to report under the row.
  final String? note;

  /// A plain line under the row, for what is worth knowing but is no
  /// problem.
  final String? remark;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (leading != null) ...[
                SizedBox(width: 44, child: Center(child: leading)),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: palette.text,
                      ),
                    ),
                    if (detail != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        detail!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.4,
                          color: palette.dim,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (control != null) ...[const SizedBox(width: 16), control!],
            ],
          ),
          if (note != null) ...[
            const SizedBox(height: 6),
            Text(
              note!,
              style: TextStyle(fontSize: 11.5, color: palette.warnText),
            ),
          ],
          if (remark != null) ...[
            const SizedBox(height: 6),
            Text(remark!, style: TextStyle(fontSize: 11.5, color: palette.dim)),
          ],
        ],
      ),
    );
  }
}

/// An on/off switch, accent when on.
class SettingsSwitch extends StatelessWidget {
  const SettingsSwitch({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;

  /// Null while the value is not known yet.
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    return Pressable(
      label: label,
      toggled: value,
      onPressed: onChanged == null ? null : () => onChanged!(!value),
      builder: (context, hovered, focused) => Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: focusRing(palette, focused),
        ),
        child: AnimatedContainer(
          duration: Motion.toggle,
          curve: Curves.easeOut,
          width: 30,
          height: 17,
          padding: const EdgeInsets.all(2),
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          decoration: BoxDecoration(
            color: value ? palette.accent : palette.ink(0x33),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Container(
            width: 13,
            height: 13,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
          ),
        ),
      ),
    );
  }
}

/// A key or keyword drawn as a small outlined cap.
class KeyCap extends StatelessWidget {
  const KeyCap(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        border: Border.all(color: palette.line),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(label, style: mono(size: 10.5, color: palette.faint)),
    );
  }
}

/// A text field in the style of the other controls: one line, or
/// [lines] of them.
class SettingsInput extends StatelessWidget {
  const SettingsInput({
    super.key,
    required this.controller,
    required this.hint,
    this.mono = false,
    this.lines = 1,
    this.onSubmitted,
    this.onChanged,
    this.obscure = false,
  });

  final TextEditingController controller;
  final String hint;

  /// Whether what is typed is shown as dots, as for a key.
  final bool obscure;

  /// For things typed exactly: keywords and addresses.
  final bool mono;

  /// With more than one, Enter starts a new line.
  final int lines;
  final VoidCallback? onSubmitted;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    TextStyle style(Color color) => TextStyle(
      fontFamily: mono ? monoFamily : null,
      fontSize: mono ? 11.5 : 12.5,
      color: color,
    );
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(7),
      borderSide: BorderSide(color: color),
    );
    return SizedBox(
      height: lines == 1 ? 30 : null,
      child: TextField(
        controller: controller,
        minLines: lines,
        maxLines: lines,
        onSubmitted: (_) => onSubmitted?.call(),
        onChanged: onChanged,
        obscureText: obscure,
        enableSuggestions: !obscure,
        autocorrect: !obscure,
        cursorColor: palette.accent,
        cursorWidth: 1.5,
        style: style(palette.text),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: palette.ink(0x14),
          hoverColor: Colors.transparent,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 8,
          ),
          hintText: hint,
          hintStyle: style(palette.faint),
          enabledBorder: border(Colors.transparent),
          focusedBorder: border(palette.accent.withValues(alpha: 0.6)),
        ),
      ),
    );
  }
}

/// A small quiet button, as beside "Window size and position".
class SettingsButton extends StatelessWidget {
  const SettingsButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    return Pressable(
      label: label,
      onPressed: onPressed,
      builder: (context, hovered, focused) => Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: palette.ink(hovered ? 0x24 : 0x14),
          borderRadius: BorderRadius.circular(7),
          border: focusRing(palette, focused),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: onPressed == null ? palette.faint : palette.text,
          ),
        ),
      ),
    );
  }
}

/// Shows the hotkey; click it and press a new combination to change it.
class HotkeyRecorder extends StatefulWidget {
  const HotkeyRecorder({
    super.key,
    required this.hotkey,
    required this.onStart,
    required this.onCancel,
    required this.onRecorded,
  });

  final Hotkey hotkey;

  /// Listening began: the current hotkey must stop opening the bar.
  final VoidCallback onStart;

  /// Listening ended with nothing chosen.
  final VoidCallback onCancel;
  final ValueChanged<Hotkey> onRecorded;

  @override
  State<HotkeyRecorder> createState() => _HotkeyRecorderState();
}

class _HotkeyRecorderState extends State<HotkeyRecorder> {
  final _focus = FocusNode(debugLabel: 'hotkey');
  bool _recording = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      // Tabbing or clicking away gives up, like Esc.
      if (!_focus.hasFocus && _recording) _stop(cancelled: true);
    });
  }

  @override
  void dispose() {
    if (_recording) widget.onCancel();
    _focus.dispose();
    super.dispose();
  }

  void _start() {
    if (_recording) return;
    setState(() => _recording = true);
    _focus.requestFocus();
    widget.onStart();
  }

  void _stop({required bool cancelled}) {
    if (!_recording) return;
    if (mounted) setState(() => _recording = false);
    if (cancelled) widget.onCancel();
  }

  /// The name [Hotkey] uses for [key], or null if it cannot end one.
  static String? _keyName(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.space) return 'Space';
    final name = key.keyLabel.toUpperCase();
    return Hotkey.isKey(name) && name != 'SPACE' ? name : null;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!_recording) {
      if (event is KeyDownEvent &&
          (event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.space)) {
        _start();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (event is! KeyDownEvent) return KeyEventResult.handled;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      _stop(cancelled: true);
      return KeyEventResult.handled;
    }
    final name = _keyName(event.logicalKey);
    if (name == null) return KeyEventResult.handled;
    final keys = HardwareKeyboard.instance;
    final hotkey = Hotkey(
      ctrl: keys.isControlPressed,
      alt: keys.isAltPressed,
      shift: keys.isShiftPressed,
      // Windows keeps the Windows key for itself.
      cmd: Platform.isMacOS && keys.isMetaPressed,
      key: name,
    );
    // A bare key is ignored; the prompt says a modifier is needed.
    if (!hotkey.isUsable) return KeyEventResult.handled;
    _stop(cancelled: false);
    widget.onRecorded(hotkey);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    return Semantics(
      button: true,
      label: _recording
          ? 'Press the new hotkey'
          : 'Hotkey ${widget.hotkey.label}. Activate to change.',
      child: Focus(
        focusNode: _focus,
        onKeyEvent: _onKey,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _start,
            child: ListenableBuilder(
              listenable: _focus,
              builder: (context, _) => Container(
                height: 28,
                constraints: const BoxConstraints(minWidth: 96),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: palette.ink(0x14),
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: _recording
                        ? palette.accent
                        : focusRing(palette, _focus.hasFocus).top.color,
                  ),
                ),
                child: Text(
                  _recording ? 'Press keys…' : widget.hotkey.label,
                  style: mono(
                    size: 11.5,
                    color: _recording ? palette.accent : palette.text,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small icon at the end of a row.
class RowButton extends StatelessWidget {
  const RowButton({
    super.key,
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

/// Tells a screen reader [text], when one is listening.
void announce(BuildContext context, String text) {
  if (!SemanticsBinding.instance.semanticsEnabled) return;
  unawaited(
    SemanticsService.sendAnnouncement(
      View.of(context),
      text,
      TextDirection.ltr,
    ),
  );
}

/// Scrolls [scroll] just far enough to bring the span from [start] to
/// [end] into view, as the chosen row of a list moves.
void reveal(ScrollController scroll, double start, double end) {
  if (!scroll.hasClients) return;
  final view = scroll.position;
  final double target;
  if (start < view.pixels) {
    target = start;
  } else if (end > view.pixels + view.viewportDimension) {
    target = end - view.viewportDimension;
  } else {
    return;
  }
  scroll.jumpTo(target.clamp(0.0, view.maxScrollExtent));
}

/// One row of a list chosen from by keys or pointer: the chosen one is
/// shaded, the pointer moving over a row chooses it, a click runs it.
class ChoiceRow extends StatelessWidget {
  const ChoiceRow({
    super.key,
    required this.label,
    required this.selected,
    required this.height,
    required this.onHover,
    required this.onTap,
    required this.child,
  });

  final String label;
  final bool selected;
  final double height;
  final VoidCallback onHover;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      // onHover, not onEnter: rows sliding under a still pointer while
      // the user arrows through the list must not steal the highlight.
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
            height: height,
            margin: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: selected ? Palette.of(context).rowSelected : null,
              borderRadius: BorderRadius.circular(7),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// A one-line field with no border or fill, whose keys go first to
/// [onKey]: the bar's search field and the action list's.
class BareField extends StatelessWidget {
  const BareField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onKey,
    required this.onChanged,
    required this.hint,
    required this.size,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final FocusOnKeyEventCallback onKey;
  final ValueChanged<String> onChanged;
  final String hint;
  final double size;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    return Focus(
      onKeyEvent: onKey,
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        autofocus: autofocus,
        onChanged: onChanged,
        cursorColor: palette.accent,
        cursorWidth: 1.5,
        style: TextStyle(fontSize: size, color: palette.text, height: 1.2),
        decoration: InputDecoration(
          isCollapsed: true,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          filled: false,
          hintText: hint,
          hintStyle: TextStyle(
            fontSize: size,
            color: palette.faint,
            height: 1.2,
          ),
        ),
      ),
    );
  }
}
