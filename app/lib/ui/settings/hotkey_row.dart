import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../platform/platform.dart';
import '../../state/bar_controller.dart';
import 'controls.dart';

/// The hotkey that opens Watson, and the means to choose another.
class HotkeyRow extends ConsumerStatefulWidget {
  const HotkeyRow({super.key});

  @override
  ConsumerState<HotkeyRow> createState() => _HotkeyRowState();
}

class _HotkeyRowState extends ConsumerState<HotkeyRow> {
  /// The combination another app turned out to hold, if the last
  /// attempt failed.
  Hotkey? _refused;

  @override
  Widget build(BuildContext context) {
    final controller = ref.read(barControllerProvider.notifier);
    final hotkey = ref.watch(barControllerProvider.select((s) => s.hotkey));
    final taken = ref.watch(barControllerProvider.select((s) => s.hotkeyTaken));

    final String? note;
    if (_refused case final refused?) {
      note =
          '${refused.label} is used by another app. '
          'Still using ${hotkey.label}.';
    } else if (taken) {
      note =
          '${hotkey.label} is used by another app, so it cannot open '
          'Watson. Choose another.';
    } else {
      note = null;
    }

    return SettingsRow(
      title: 'Open Watson',
      detail:
          'Click, then press '
          '${Platform.isMacOS ? 'Cmd, Ctrl, Option' : 'Ctrl, Alt'} or Shift '
          'with a letter, '
          'a digit, Space or F1 to F12.',
      note: note,
      control: HotkeyRecorder(
        hotkey: hotkey,
        onStart: () {
          setState(() => _refused = null);
          unawaited(controller.suspendHotkey());
        },
        onCancel: () => unawaited(controller.resumeHotkey()),
        onRecorded: (chosen) async {
          final ok = await controller.changeHotkey(chosen);
          if (mounted) setState(() => _refused = ok ? null : chosen);
        },
      ),
    );
  }
}
