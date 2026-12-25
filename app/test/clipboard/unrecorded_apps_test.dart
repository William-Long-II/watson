import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/clipboard/unrecorded_apps.dart';
import 'package:watson/platform/channel_platform.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/platform/windows/windows_platform.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/settings.dart';

import '../support/fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('isUnrecorded', () {
    test('finds a name whatever its case, spaces or version', () {
      for (final app in [
        'KeePassXC',
        'keepassxc',
        'keeperpasswordmanager',
        'Keeper Password Manager',
        '1Password 7',
        '1Password 8.10.4',
        '1Password',
        'keeper-password-manager',
        'Keeper_Password_Manager',
        'org.keepassxc.KeePassXC',
      ]) {
        expect(isUnrecorded(usualUnrecordedApps, app), isTrue, reason: app);
      }
    });

    test('a name typed with .exe or .app is the program it names', () {
      expect(isUnrecorded(['Vault.exe'], 'Vault'), isTrue);
      expect(isUnrecorded(['Vault.app'], 'Vault'), isTrue);
      expect(isUnrecorded(['Vault'], 'Vault.EXE'), isTrue);
      expect(isUnrecorded(['1Password 7.exe'], '1Password'), isTrue);
      expect(isUnrecorded(['Vault.exe'], 'Bank'), isFalse);
      expect(isUnrecorded(['Vault.exe'], 'exe'), isFalse);
    });

    test('a name is the whole name, not the start of one', () {
      expect(isUnrecorded(['KeePass'], 'KeePassXC'), isFalse);
      expect(isUnrecorded(['Pass'], 'Passwords'), isFalse);
      expect(isUnrecorded(usualUnrecordedApps, 'Notepad'), isFalse);
    });

    test('an app that could not be told is never kept out', () {
      expect(isUnrecorded(usualUnrecordedApps, ''), isFalse);
      expect(isUnrecorded([''], ''), isFalse);
    });

    test('a name that is all digits keeps them', () {
      expect(isUnrecorded(['7'], '7'), isTrue);
      expect(isUnrecorded(['7'], '8'), isFalse);
    });
  });

  test('the usual list names the password managers it is meant to', () {
    expect(usualUnrecordedApps, [
      '1Password',
      'Bitwarden',
      'Dashlane',
      'Enpass',
      'KeePass',
      'KeePassium',
      'KeePassXC',
      'Keeper Password Manager',
      'Keychain Access',
      'LastPass',
      'MacPass',
      'NordPass',
      'Passwords',
      'Proton Pass',
      'RoboForm',
      'RoboTaskBarIcon',
      'Seahorse',
      'Strongbox',
    ]);
  });

  test('distinctApps drops names already covered, and blanks', () {
    expect(distinctApps(['KeePassXC', 'keepassxc', ' ', 'Vault', 'vault 2']), [
      'KeePassXC',
      'Vault',
    ]);
  });

  test('distinctApps keeps two .exe names apart', () {
    expect(distinctApps(['Vault.exe', 'Bank.exe', 'vault.app']), [
      'Vault.exe',
      'Bank.exe',
    ]);
  });

  group('the setting', () {
    Settings saved(List<String> apps) => Settings.fromJson(
      const Settings().copyWith(unrecordedApps: apps).toJson(),
    );

    test('starts with the password managers, and is saved', () {
      expect(const Settings().unrecordedApps, usualUnrecordedApps);
      expect(saved(['Vault']).unrecordedApps, ['Vault']);
      expect(saved([]).unrecordedApps, isEmpty);
      expect(Settings.fromJson({}).unrecordedApps, usualUnrecordedApps);
    });

    test('only what differs from the usual list is written', () {
      final json = const Settings()
          .copyWith(
            unrecordedApps: [
              ...usualUnrecordedApps.where((app) => app != 'KeePass'),
              'Vault',
            ],
          )
          .toJson();
      expect(json['unrecordedAdded'], ['Vault']);
      expect(json['unrecordedRemoved'], ['KeePass']);
      expect(const Settings().toJson()['unrecordedAdded'], isEmpty);
      expect(const Settings().toJson()['unrecordedRemoved'], isEmpty);
    });

    test('apps new to the usual list reach a saved file', () {
      // As a file from an older version, which had never heard of
      // Strongbox, reads now.
      final loaded = Settings.fromJson({
        'unrecordedAdded': ['Vault', 3],
        'unrecordedRemoved': ['KeePass'],
      }).unrecordedApps;
      expect(loaded, contains('Strongbox'));
      expect(loaded, isNot(contains('KeePass')));
      expect(loaded.last, 'Vault');
    });

    test('a name listed twice, by any spelling, loads once', () {
      final loaded = Settings.fromJson({
        'unrecordedAdded': ['Vault', 'vault', 'bit-warden'],
      }).unrecordedApps;
      expect(loaded.where((app) => isUnrecorded([app], 'vault')), ['Vault']);
      expect(loaded.length, usualUnrecordedApps.length + 1);
    });
  });

  group('in the bar', () {
    late Fakes fakes;
    late ProviderContainer container;

    setUp(() async {
      final images = Directory.systemTemp.createTempSync('watson_unrecorded');
      addTearDown(() => images.deleteSync(recursive: true));
      fakes = Fakes(apps: ['Calc'], clipboardImages: images)
        ..settings.write(const Settings());
      container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      await container.read(barControllerProvider.notifier).start();
    });

    Uint8List png() => Uint8List.fromList([137, 80, 78, 71, 1]);

    test('copies made in a listed app are not recorded', () {
      fakes.window
        ..emit(const ClipboardCopied('hunter2', app: 'KeePassXC'))
        ..emit(ClipboardImageCopied(png(), 1, 1, app: '1Password'))
        ..emit(const ClipboardFilesCopied([r'C:\vault.kdbx'], app: 'keepass'));
      expect(fakes.history.entries, isEmpty);
    });

    test('copies made anywhere else are', () {
      fakes.window
        ..emit(const ClipboardCopied('notes', app: 'Notepad'))
        ..emit(const ClipboardFilesCopied([r'C:\a.txt'], app: 'explorer'))
        ..emit(ClipboardImageCopied(png(), 1, 1, app: 'Paint'))
        ..emit(const ClipboardCopied('unknown'));
      expect(fakes.history.entries, hasLength(4));
    });

    test(
      'a listed app is found by its identifier when its name is translated',
      () {
        fakes.window
          ..emit(
            const ClipboardCopied(
              'hunter2',
              app: 'Mots de passe',
              appId: 'com.apple.Passwords',
            ),
          )
          ..emit(
            ClipboardImageCopied(
              png(),
              1,
              1,
              app: 'Trousseau d’accès',
              appId: 'com.apple.keychainaccess',
            ),
          )
          ..emit(
            const ClipboardFilesCopied(
              ['/vault'],
              app: 'Schlüsselbundverwaltung',
              appId: 'com.apple.keychainaccess',
            ),
          )
          ..emit(
            const ClipboardCopied(
              'notes',
              app: 'Notizen',
              appId: 'com.apple.Notes',
            ),
          );
        expect([for (final e in fakes.history.entries) e.text], ['notes']);
      },
    );

    test('an app taken off the list is recorded again', () {
      container.read(settingsProvider.notifier).setUnrecordedApps([]);
      fakes.window.emit(const ClipboardCopied('shown', app: 'KeePassXC'));
      expect(fakes.history.entries.single.text, 'shown');
    });
  });

  group('from the runner', () {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const codec = StandardMethodCodec();

    Future<List<BarWindowEvent>> receive(String method, Object args) async {
      final window = ChannelBarWindow(hotkeyCodes: windowsHotkeyCodes);
      final events = <BarWindowEvent>[];
      final listening = window.events.listen(events.add);
      await messenger.handlePlatformMessage(
        'watson/window',
        codec.encodeMethodCall(MethodCall(method, args)),
        (_) {},
      );
      await pumpEventQueue();
      await listening.cancel();
      return events;
    }

    test('each copy comes with the app it was made in', () async {
      final text = await receive('clipboard', {'text': 'hi', 'app': 'Notes'});
      expect(text.single, isA<ClipboardCopied>());
      expect((text.single as ClipboardCopied).text, 'hi');
      expect((text.single as ClipboardCopied).app, 'Notes');

      final files = await receive('clipboardFiles', {
        'paths': ['/a', '/b'],
        'app': 'Finder',
      });
      final copied = files.single as ClipboardFilesCopied;
      expect(copied.paths, ['/a', '/b']);
      expect(copied.app, 'Finder');

      final header = Uint8List(24);
      ByteData.sublistView(header)
        ..setUint32(16, 3)
        ..setUint32(20, 2);
      final image = await receive('clipboardImage', {
        'png': header,
        'app': 'Preview',
      });
      final picture = image.single as ClipboardImageCopied;
      expect((picture.width, picture.height, picture.app), (3, 2, 'Preview'));
    });

    test('a bitmap picture keeps its app too', () async {
      // One pixel, 24 bits, after a 40-byte header.
      final dib = Uint8List(44);
      ByteData.sublistView(dib)
        ..setUint32(0, 40, Endian.little)
        ..setInt32(4, 1, Endian.little)
        ..setInt32(8, 1, Endian.little)
        ..setUint16(12, 1, Endian.little)
        ..setUint16(14, 24, Endian.little)
        ..setUint32(20, 4, Endian.little);
      final image = await receive('clipboardImage', {
        'dib': dib,
        'app': 'Paint',
      });
      final picture = image.single as ClipboardImageCopied;
      expect((picture.width, picture.height, picture.app), (1, 1, 'Paint'));
    });

    test('a Mac copy comes with the app\'s bundle identifier too', () async {
      final text = await receive('clipboard', {
        'text': 'hi',
        'app': 'Notizen',
        'appId': 'com.apple.Notes',
      });
      expect((text.single as ClipboardCopied).appId, 'com.apple.Notes');

      final files = await receive('clipboardFiles', {
        'paths': ['/a'],
        'app': 'Finder',
        'appId': 'com.apple.finder',
      });
      expect((files.single as ClipboardFilesCopied).appId, 'com.apple.finder');

      final header = Uint8List(24);
      final image = await receive('clipboardImage', {
        'png': header,
        'app': 'Vorschau',
        'appId': 'com.apple.Preview',
      });
      expect((image.single as ClipboardImageCopied).appId, 'com.apple.Preview');
    });

    test('with no app said, the app is empty', () async {
      final text = await receive('clipboard', {'text': 'hi'});
      expect((text.single as ClipboardCopied).app, '');
      expect((text.single as ClipboardCopied).appId, '');
    });
  });
}
