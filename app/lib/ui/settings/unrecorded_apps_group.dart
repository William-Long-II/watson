import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../clipboard/unrecorded_apps.dart';
import '../../state/settings.dart';
import 'controls.dart';

/// The apps whose copies the clipboard history never records, with the
/// means to add one, remove one, or go back to the usual list.
class UnrecordedAppsGroup extends ConsumerStatefulWidget {
  const UnrecordedAppsGroup({super.key});

  @override
  ConsumerState<UnrecordedAppsGroup> createState() =>
      _UnrecordedAppsGroupState();
}

class _UnrecordedAppsGroupState extends ConsumerState<UnrecordedAppsGroup> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _add(List<String> apps) {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    if (!isUnrecorded(apps, name)) {
      ref.read(settingsProvider.notifier).setUnrecordedApps([...apps, name]);
    }
    _name.clear();
  }

  @override
  Widget build(BuildContext context) {
    final apps = ref.watch(settingsProvider.select((s) => s.unrecordedApps));
    final settings = ref.read(settingsProvider.notifier);
    final missingUsual = usualUnrecordedApps.any(
      (usual) => !isUnrecorded(apps, usual),
    );
    return SettingsGroup(
      title: 'Never recorded from',
      children: [
        if (apps.isEmpty)
          const SettingsRow(
            title: 'No apps',
            detail: 'Add one below, or bring back the usual ones.',
          ),
        for (final app in apps)
          SettingsRow(
            key: ValueKey('unrecorded-$app'),
            title: app,
            control: RowButton(
              label: 'Remove $app',
              icon: Icons.close_rounded,
              onPressed: () => settings.setUnrecordedApps([
                for (final other in apps)
                  if (other != app) other,
              ]),
            ),
          ),
        SettingsRow(
          title: 'Add an app',
          detail: 'As its window or program is named, such as "KeePassXC".',
          control: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 150,
                child: SettingsInput(
                  controller: _name,
                  hint: 'App name',
                  onSubmitted: () => _add(apps),
                ),
              ),
              const SizedBox(width: 8),
              SettingsButton(label: 'Add', onPressed: () => _add(apps)),
            ],
          ),
        ),
        SettingsRow(
          title: 'The usual apps',
          detail:
              'Password managers. A copy made in a browser extension '
              'counts as the browser\'s, so it is kept unless the '
              'extension marks it private.',
          control: SettingsButton(
            label: 'Restore',
            // Brings back the usual apps only; the ones the user added stay.
            onPressed: missingUsual
                ? () => settings.setUnrecordedApps(
                    distinctApps([...usualUnrecordedApps, ...apps]),
                  )
                : null,
          ),
        ),
      ],
    );
  }
}
