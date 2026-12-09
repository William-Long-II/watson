import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../files/files_source.dart';
import '../../state/bar_controller.dart';
import '../../state/providers.dart';
import '../../state/settings.dart';
import '../words.dart';
import 'controls.dart';

/// Whether files are found, and the folders they are looked for in.
class FilesPage extends ConsumerWidget {
  const FilesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(settingsProvider.select((s) => s.files));
    final count = ref.watch(barControllerProvider.select((s) => s.fileCount));
    final scanning = ref.watch(
      barControllerProvider.select((s) => s.filesScanning),
    );
    final settings = ref.read(settingsProvider.notifier);
    final finder = ref.watch(fileFinderProvider);
    final finding = ref.watch(filesSourceProvider).finding;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          title: 'Files',
          children: [
            SettingsRow(
              title: 'Find files',
              detail:
                  'By name, not by what is in them. Enter opens a file; '
                  '$mainKey+Enter shows it in its folder.',
              control: SettingsSwitch(
                label: 'Find files',
                value: on,
                onChanged: settings.setFiles,
              ),
            ),
            if (on && finder != null)
              SettingsRow(
                title: finding
                    ? 'Found with ${finder.name}'
                    : finder.ready
                    ? '${finder.name} is not answering'
                    : '${finder.name} is not running',
                detail: finding
                    ? 'Files in ${finder.reach} are found by name through '
                          'it. The folders below are used when it is not.'
                    : 'When it is, files in ${finder.reach} are found '
                          'through it. Until then, the folders below are.',
              ),
            if (on)
              SettingsRow(
                title: scanning
                    ? 'Looking through the folders…'
                    : '$count files and folders found',
                detail: count >= fileLimit
                    ? 'That is as many as Watson keeps, and the deepest '
                          'were left out. Choose fewer folders, or '
                          'folders with less in them, to find the rest.'
                    : 'Kept up as files come and go, and looked through '
                          'in full every half hour. Hidden files, '
                          'shortcuts and node_modules are left out.',
                control: SettingsButton(
                  label: 'Look again',
                  onPressed: scanning
                      ? null
                      : ref.read(barControllerProvider.notifier).scanFiles,
                ),
              ),
          ],
        ),
        if (on) const FoldersGroup(),
      ],
    );
  }
}

/// The folders files are looked for in, with the means to add one,
/// remove one, or go back to the ones the OS gives everybody.
class FoldersGroup extends ConsumerWidget {
  const FoldersGroup({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final folders = ref.watch(fileFoldersProvider);
    final usual = ref.watch(userFoldersProvider).usual;
    final settings = ref.read(settingsProvider.notifier);

    Future<void> add() async {
      final folder = await ref.read(folderPickerProvider).pick();
      if (folder == null) return;
      final known = folders.any((f) => f.toLowerCase() == folder.toLowerCase());
      if (!known) settings.setFileFolders([...folders, folder]);
    }

    return SettingsGroup(
      title: 'Folders',
      children: [
        if (folders.isEmpty)
          const SettingsRow(
            title: 'No folders',
            detail: 'Add one below, or bring back the usual ones.',
          ),
        for (final folder in folders)
          SettingsRow(
            key: ValueKey('folder-$folder'),
            title: _name(folder),
            detail: folder,
            control: RowButton(
              label: 'Remove ${_name(folder)}',
              icon: Icons.close_rounded,
              onPressed: () => settings.setFileFolders([
                for (final other in folders)
                  if (other != folder) other,
              ]),
            ),
          ),
        SettingsRow(
          title: 'Add a folder',
          detail: 'With what is in it, six folders deep.',
          control: SettingsButton(label: 'Choose…', onPressed: add),
        ),
        SettingsRow(
          title: 'The usual folders',
          detail: [for (final folder in usual) _name(folder)].join(', '),
          control: SettingsButton(
            label: 'Restore',
            onPressed: listEquals(folders, usual)
                ? null
                : () => settings.setFileFolders(usual),
          ),
        ),
      ],
    );
  }

  /// The last part of [folder], which is what people call it.
  static String _name(String folder) {
    final at = folder.lastIndexOf(Platform.pathSeparator);
    return at < 0 || at == folder.length - 1
        ? folder
        : folder.substring(at + 1);
  }
}
