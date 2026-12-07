import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/notes/note_store.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/icons.dart';
import 'package:watson/state/settings.dart';
import 'package:watson/state/update_controller.dart';

import '../support/fakes.dart';

/// What goes wrong around the bar leaves it working: looks do not pile
/// up, and a failure is over when it is over.
void main() {
  late Fakes fakes;
  late ProviderContainer container;

  BarState state() => container.read(barControllerProvider);
  BarController controller() => container.read(barControllerProvider.notifier);

  Future<void> start({Settings settings = const Settings()}) async {
    fakes = Fakes(apps: ['Notepad'])..settings.write(settings);
    container = ProviderContainer(overrides: fakes.overrides);
    addTearDown(container.dispose);
    await controller().start();
    await pumpEventQueue();
  }

  group('looking for files', () {
    test('asked again while a look is under way, looks once more', () async {
      await start(settings: const Settings(files: true));
      final before = fakes.files.scans.length;
      final hold = fakes.files.hold = Completer<void>();

      final first = controller().scanFiles();
      await pumpEventQueue();
      unawaited(controller().scanFiles());
      unawaited(controller().scanFiles());
      await pumpEventQueue();
      expect(fakes.files.scans.length, before + 1);
      expect(state().filesScanning, isTrue);

      fakes.files.files = ['C:\\Users\\sam\\Documents\\late.txt'];
      hold.complete();
      await first;

      // Once more for the two that asked, and with what is there now.
      expect(fakes.files.scans.length, before + 2);
      expect(state().filesScanning, isFalse);
      expect(state().fileCount, 1);
    });

    test('a look that fails is over, and the next one looks', () async {
      await start(settings: const Settings(files: true));
      fakes.files.failure = const FileSystemException('gone');

      await controller().scanFiles();
      expect(state().filesScanning, isFalse);

      fakes.files
        ..failure = null
        ..files = ['C:\\Users\\sam\\Documents\\a.txt'];
      await controller().scanFiles();
      expect(state().fileCount, 1);
    });
  });

  test('apps asked for while a look is under way are looked for once '
      'more', () async {
    await start();
    final before = fakes.catalog.scans;
    final hold = fakes.catalog.hold = Completer<void>();

    final first = controller().scanApps();
    await pumpEventQueue();
    unawaited(controller().scanApps());
    unawaited(controller().scanApps());
    fakes.catalog.names = ['Notepad', 'Paint'];
    hold.complete();
    await first;

    expect(fakes.catalog.scans, before + 2);
    expect(state().appCount, 2);
  });

  test('icons that could not be read do not stop the next from being '
      'read', () async {
    await start();
    fakes.icons.failure = Exception('the OS said no');
    await controller().scanApps();
    await pumpEventQueue();

    fakes.icons
      ..failure = null
      ..icons['C:\\apps\\Paint.lnk'] = IconPixels(Uint8List(4), 1, 1);
    fakes.catalog.names = ['Notepad', 'Paint'];
    await controller().scanApps();
    // Decoded by the engine, in its own time.
    for (var tries = 0; tries < 100; tries++) {
      if (container.read(iconsProvider).isNotEmpty) break;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    expect(container.read(iconsProvider).keys, contains('C:\\apps\\Paint.lnk'));
  });

  group('an update', () {
    UpdateState update() => container.read(updateProvider);
    UpdateController updates() => container.read(updateProvider.notifier);

    test('that fails as nobody planned can be looked for again', () async {
      await start();
      fakes.updates
        ..publish('9.1.0')
        ..surprise = const FileSystemException('no room');

      await updates().look();
      expect(update(), isA<UpdateFailed>());

      fakes.updates.surprise = null;
      await updates().look();
      expect(update(), isA<UpdateAvailable>());
    });

    test('whose download fails so can be tried again', () async {
      await start();
      fakes.updates.publish('9.1.0');
      await updates().look();
      fakes.updates.surprise = const FileSystemException('no room');

      expect(await updates().install(), isFalse);
      expect(
        update(),
        isA<UpdateFailed>().having((f) => f.release, 'release', isNotNull),
      );

      fakes.updates.surprise = null;
      expect(await updates().install(), isTrue);
      expect(fakes.updates.installed, hasLength(1));
    });

    test('a quiet look that fails so says nothing', () async {
      await start();
      fakes.updates.surprise = const FileSystemException('no room');

      await updates().look(quiet: true);

      expect(update(), isNot(isA<UpdateFailed>()));
      expect(update(), isNot(isA<UpdateChecking>()));
    });
  });

  test('nothing is pasted when the copy before it could not be made', () async {
    await start();
    fakes.history.addText('paste me');
    controller().setQuery('cb');
    fakes.clipboard.busy = true;

    await controller().openSelected();

    // What the clipboard held before is not what was chosen.
    expect(fakes.window.pastes, 0);
    expect(fakes.window.hides, 1);
  });

  test('clipboard history turned off is history removed', () async {
    await start();
    fakes.window.emit(const ClipboardCopied('a secret'));
    expect(fakes.history.entries, hasLength(1));

    container.read(settingsProvider.notifier).setClipboardHistory(false);

    expect(fakes.history.entries, isEmpty);
  });

  test('a note its folder refused is written when next it is left', () async {
    final temp = Directory.systemTemp.createTempSync('watson-steady');
    addTearDown(() => temp.deleteSync(recursive: true));
    final folder = Directory('${temp.path}/notes');
    final store = NoteStore(now: () => DateTime(2026, 3, 7));
    await store.open(folder);
    final note = store.save(null, 'Shopping\nmilk')!;

    // Something else is where the folder was.
    folder.deleteSync(recursive: true);
    File(folder.path).writeAsStringSync('in the way');
    final edited = store.save(note, 'Shopping\nmilk, eggs')!;
    expect(store.hasUnwritten, isTrue);

    // Out of the way again; the same words are saved, as on leaving.
    File(folder.path).deleteSync();
    store.save(edited, 'Shopping\nmilk, eggs');

    expect(store.hasUnwritten, isFalse);
    expect(
      File('${folder.path}/${note.file}').readAsStringSync(),
      'Shopping\nmilk, eggs',
    );
  });
}
