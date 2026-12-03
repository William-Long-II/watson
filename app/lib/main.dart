import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'platform/windows/windows_platform.dart';
import 'clipboard/clipboard_history.dart';
import 'files/file_catalog.dart';
import 'notes/note_store.dart';
import 'search/usage.dart';
import 'scripts/script_runner.dart';
import 'state/bar_controller.dart';
import 'state/icon_store.dart';
import 'state/settings.dart';
import 'state/providers.dart';
import 'timings.dart';
import 'update/update_feed.dart';
import 'version.dart';
import 'ui/app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final data = watsonDataDirectory();
  final container = ProviderContainer(
    overrides: [
      barWindowProvider.overrideWithValue(WindowsBarWindow()),
      openerProvider.overrideWithValue(WindowsOpener()),
      clipboardProvider.overrideWithValue(SystemClipboard()),
      iconSourceProvider.overrideWithValue(WindowsIconSource()),
      iconStoreProvider.overrideWithValue(
        IconStore(file: File('${data.path}\\icons.bin')),
      ),
      appCatalogProvider.overrideWithValue(WindowsAppCatalog()),
      fileCatalogProvider.overrideWithValue(DiskFileCatalog()),
      userFoldersProvider.overrideWithValue(windowsUserFolders()),
      folderPickerProvider.overrideWithValue(WindowsFolderPicker()),
      windowSwitcherProvider.overrideWithValue(WindowsWindowSwitcher()),
      noteStoreProvider.overrideWithValue(NoteStore()),
      scriptRunnerProvider.overrideWithValue(const ProcessScriptRunner()),
      updateFeedProvider.overrideWithValue(
        HttpUpdateFeed(
          version: watsonVersion,
          folder: Directory('${data.path}\\updates'),
        ),
      ),
      updateInstallerProvider.overrideWithValue(WindowsUpdateInstaller()),
      usageStoreProvider.overrideWithValue(
        UsageStore(file: File('${data.path}\\usage.json')),
      ),
      clipboardHistoryProvider.overrideWithValue(
        ClipboardHistory(
          file: File('${data.path}\\clipboard.json'),
          images: Directory('${data.path}\\clipboard'),
        ),
      ),
      settingsStoreProvider.overrideWithValue(
        SettingsStore(file: File('${data.path}\\settings.json')),
      ),
      signInLaunchProvider.overrideWithValue(WindowsSignInLaunch()),
      dataFolderProvider.overrideWithValue(data.path),
      timingsProvider.overrideWithValue(Timings.fromEnvironment(data)),
    ],
  );

  runApp(
    UncontrolledProviderScope(container: container, child: const WatsonApp()),
  );
  unawaited(container.read(barControllerProvider.notifier).start());
}
