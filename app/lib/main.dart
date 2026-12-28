import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

import 'ask/asker.dart';
import 'browsers/browser_profiles.dart';
import 'calc/currency_rates.dart';
import 'calc/tzif.dart';
import 'clipboard/clipboard_history.dart';
import 'files/file_catalog.dart';
import 'files/folder_watch.dart';
import 'files/recent_files.dart';
import 'notes/note_store.dart';
import 'platform/channel_platform.dart';
import 'platform/frame_probe.dart';
import 'platform/linux/linux_platform.dart';
import 'platform/linux/linux_update.dart';
import 'platform/linux/secret_service.dart';
import 'platform/macos/keychain.dart';
import 'platform/macos/mac_update.dart';
import 'platform/macos/spotlight.dart';
import 'platform/macos/macos_platform.dart';
import 'platform/windows/credentials.dart';
import 'platform/windows/everything.dart';
import 'platform/windows/icu_zones.dart';
import 'platform/windows/windows_platform.dart';
import 'scenes/scene_starter.dart';
import 'scripts/script_runner.dart';
import 'search/usage.dart';
import 'state/bar_controller.dart';
import 'state/icon_store.dart';
import 'state/providers.dart';
import 'state/settings.dart';
import 'state/settings_sync.dart';
import 'timings.dart';
import 'ui/app.dart';
import 'update/update_feed.dart';
import 'version.dart';

/// Where each OS records the files opened lately.
RecentFiles _recentFiles() {
  final env = Platform.environment;
  final home = env['HOME'] ?? '';
  final shared = env['XDG_DATA_HOME'] ?? '';
  return OsRecentFiles(
    Platform.isWindows
        ? () => windowsRecent('${env['APPDATA']}\\Microsoft\\Windows\\Recent')
        : Platform.isMacOS
        ? () => macRecent(home)
        : () => linuxRecent(
            '${shared.isEmpty ? '$home/.local/share' : shared}'
            '/recently-used.xbel',
          ),
  );
}

void main(List<String> arguments) {
  WidgetsFlutterBinding.ensureInitialized();
  // Started by a copy whose window had stopped, which says who it was.
  final restarted = arguments.any((a) => a.startsWith('--after='));

  final data = Platform.isMacOS
      ? macDataDirectory()
      : Platform.isLinux
      ? linuxDataDirectory()
      : watsonDataDirectory();
  String at(String name) => '${data.path}${Platform.pathSeparator}$name';
  if (!Platform.isWindows) {
    // What was copied, and what is opened most, are the user's alone.
    // Windows keeps each user's data folder from the others already.
    try {
      data.createSync(recursive: true);
      unawaited(
        Process.run('chmod', [
          '700',
          data.path,
        ]).then<void>((_) {}, onError: (Object _) {}),
      );
    } on FileSystemException {
      // Made, if it can be, by whatever is first written there.
    }
  }

  final container = ProviderContainer(
    overrides: [
      ...Platform.isMacOS
          ? _mac()
          : Platform.isLinux
          ? _linux()
          : _windows(),
      // Windows only, where a driver has been seen to stop; and not in
      // a copy started for that reason, or it could go round for ever.
      if (Platform.isWindows && !restarted)
        frameProbeProvider.overrideWithValue(frameDrawn),
      clipboardProvider.overrideWithValue(SystemClipboard()),
      iconStoreProvider.overrideWithValue(
        IconStore(file: File(at('icons.bin'))),
      ),
      fileCatalogProvider.overrideWithValue(
        DiskFileCatalog(kept: File(at('files.txt'))),
      ),
      watchFolderProvider.overrideWithValue(watchOnDisk),
      folderPickerProvider.overrideWithValue(ChannelFolderPicker()),
      windowSwitcherProvider.overrideWithValue(ChannelWindowSwitcher()),
      noteStoreProvider.overrideWithValue(NoteStore()),
      scriptRunnerProvider.overrideWithValue(const ProcessScriptRunner()),
      updateFeedProvider.overrideWithValue(
        HttpUpdateFeed(
          version: watsonVersion,
          folder: Directory(at('updates')),
        ),
      ),
      recentFilesProvider.overrideWithValue(_recentFiles()),
      browserProfilesProvider.overrideWith(
        (ref) =>
            () => findBrowserProfiles(
              home: ref.watch(userFoldersProvider).home,
              environment: Platform.environment,
            ),
      ),
      if (Platform.isWindows)
        fileFinderProvider.overrideWithValue(EverythingFinder())
      else if (Platform.isMacOS)
        fileFinderProvider.overrideWithValue(
          SpotlightFinder(home: Platform.environment['HOME'] ?? ''),
        ),
      zoneDataProvider.overrideWithValue(
        Platform.isWindows ? IcuZoneData() : TzifZoneData(),
      ),
      currencyRatesProvider.overrideWithValue(
        CurrencyRates(
          feed: const EcbRatesFeed(version: watsonVersion),
          file: File(at('rates.json')),
        ),
      ),
      usageStoreProvider.overrideWithValue(
        UsageStore(file: File(at('usage.json'))),
      ),
      clipboardHistoryProvider.overrideWithValue(
        ClipboardHistory(
          file: File(at('clipboard.json')),
          images: Directory(at('clipboard')),
        ),
      ),
      settingsStoreProvider.overrideWithValue(
        SettingsStore(file: File(at('settings.json'))),
      ),
      settingsSyncProvider.overrideWithValue(
        SettingsSync(file: File(at('sync.json'))),
      ),
      signInLaunchProvider.overrideWithValue(
        Platform.isLinux ? LinuxSignInLaunch() : ChannelSignInLaunch(),
      ),
      keyStoreProvider.overrideWithValue(
        Platform.isWindows
            ? const WindowsKeyStore()
            : Platform.isMacOS
            ? const MacKeyStore()
            : const LinuxKeyStore(),
      ),
      askerProvider.overrideWithValue(HttpAsker(version: watsonVersion)),
      desktopProvider.overrideWithValue(ChannelDesktop()),
      startRecordProvider.overrideWithValue(
        StartRecord(file: File(at('scene-starts.json'))),
      ),
      dataFolderProvider.overrideWithValue(data.path),
      timingsProvider.overrideWithValue(Timings.fromEnvironment(data)),
    ],
  );

  runApp(
    UncontrolledProviderScope(container: container, child: const WatsonApp()),
  );
  unawaited(
    container
        .read(barControllerProvider.notifier)
        .start(show: arguments.contains('--show')),
  );
}

List<Override> _windows() => [
  barWindowProvider.overrideWithValue(
    ChannelBarWindow(hotkeyCodes: windowsHotkeyCodes),
  ),
  keyWatchProvider.overrideWithValue(ChannelKeyWatch()),
  openerProvider.overrideWithValue(WindowsOpener()),
  systemControlProvider.overrideWithValue(WindowsSystemControl()),
  iconSourceProvider.overrideWithValue(WindowsIconSource()),
  appCatalogProvider.overrideWithValue(WindowsAppCatalog()),
  userFoldersProvider.overrideWithValue(windowsUserFolders()),
  updateInstallerProvider.overrideWithValue(
    WindowsUpdateInstaller(signerOf: windowsSignerOf),
  ),
];

List<Override> _mac() => [
  barWindowProvider.overrideWithValue(
    ChannelBarWindow(hotkeyCodes: macHotkeyCodes),
  ),
  openerProvider.overrideWithValue(MacOpener()),
  systemControlProvider.overrideWithValue(MacSystemControl()),
  iconSourceProvider.overrideWithValue(ChannelIconSource()),
  appCatalogProvider.overrideWithValue(MacAppCatalog()),
  userFoldersProvider.overrideWithValue(macUserFolders()),
  updateInstallerProvider.overrideWithValue(MacUpdateInstaller()),
  updatePlatformProvider.overrideWithValue('macos'),
];

List<Override> _linux() => [
  barWindowProvider.overrideWithValue(
    ChannelBarWindow(hotkeyCodes: linuxHotkeyCodes),
  ),
  openerProvider.overrideWithValue(LinuxOpener()),
  systemControlProvider.overrideWithValue(LinuxSystemControl()),
  iconSourceProvider.overrideWithValue(ChannelIconSource()),
  appCatalogProvider.overrideWithValue(LinuxAppCatalog()),
  userFoldersProvider.overrideWithValue(linuxUserFolders()),
  updateInstallerProvider.overrideWithValue(LinuxUpdateInstaller()),
  updatePlatformProvider.overrideWithValue('linux-x64'),
  updateByHandProvider.overrideWithValue(linuxPackaged()),
];
