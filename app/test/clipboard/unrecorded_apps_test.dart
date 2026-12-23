import 'dart:io';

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
        '1Password',
      ]) {
        expect(isUnrecorded(usualUnrecordedApps, app), isTrue, reason: app);
      }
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

  group('the setting', () {
    test('starts with the password managers, and is saved', () {
      expect(const Settings().unrecordedApps, usualUnrecordedApps);
      final mine = const Settings().copyWith(unrecordedApps: ['Vault']);
      expect(Settings.fromJson(mine.toJson()).unrecordedApps, ['Vault']);
    });

    test('an emptied list stays empty; a missing one is the usual', () {
      final none = const Settings().copyWith(unrecordedApps: []).toJson();
      expect(Settings.fromJson(none).unrecordedApps, isEmpty);
      expect(Settings.fromJson({}).unrecordedApps, usualUnrecordedApps);
      expect(
        Settings.fromJson({
          'unrecordedApps': ['Vault', 3],
        }).unrecordedApps,
        ['Vault'],
      );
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

    test('with no app said, the app is empty', () async {
      final text = await receive('clipboard', {'text': 'hi'});
      expect((text.single as ClipboardCopied).app, '');
    });
  });
}
