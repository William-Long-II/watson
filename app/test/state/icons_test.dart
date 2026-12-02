import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/state/icon_store.dart';
import 'package:watson/state/icons.dart';

import '../support/fakes.dart';

/// A one-pixel icon whose colour is [shade].
IconPixels pixel(int shade) =>
    IconPixels(Uint8List.fromList([shade, shade, shade, 255]), 1, 1);

void main() {
  late Directory temp;
  late File file;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('watson_icons_test');
    file = File('${temp.path}/icons.bin');
  });

  tearDown(() => temp.deleteSync(recursive: true));

  group('IconStore', () {
    test('gives back what was written', () async {
      final store = IconStore(file: file);
      await store.write({'a.lnk': pixel(1), 'ü.lnk': pixel(2)});

      final icons = await IconStore(file: file).read();

      expect(icons.keys, ['a.lnk', 'ü.lnk']);
      expect(icons['ü.lnk']!.bytes, [2, 2, 2, 255]);
      expect(icons['ü.lnk']!.width, 1);
    });

    test('is empty when there is no file yet', () async {
      expect(await IconStore(file: file).read(), isEmpty);
    });

    test('is empty when the file is not an icon cache', () async {
      file.writeAsStringSync('not icons at all');
      expect(await IconStore(file: file).read(), isEmpty);
    });

    test('is empty when the file was cut short', () async {
      await IconStore(file: file).write({'a.lnk': pixel(1)});
      final bytes = file.readAsBytesSync();
      file.writeAsBytesSync(bytes.sublist(0, bytes.length - 2));

      expect(await IconStore(file: file).read(), isEmpty);
    });

    test('without a file keeps nothing', () async {
      final store = IconStore();
      await store.write({'a.lnk': pixel(1)});
      expect(await store.read(), isEmpty);
    });
  });

  group('IconCache', () {
    late Fakes fakes;
    late ProviderContainer container;

    void start() {
      fakes = Fakes()..iconStore = IconStore(file: file);
      container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
    }

    Future<void> load(List<String> paths) =>
        container.read(iconsProvider.notifier).load(paths);

    test('saves what the OS returned for the next launch', () async {
      start();
      fakes.icons.icons['a.lnk'] = pixel(1);

      await load(['a.lnk', 'none.lnk']);

      expect(container.read(iconsProvider).keys, ['a.lnk']);
      expect((await IconStore(file: file).read()).keys, ['a.lnk']);
    });

    test('shows saved icons without waiting for the OS', () async {
      await IconStore(file: file).write({'a.lnk': pixel(1)});
      start();
      // The OS has nothing to say yet in this test; the icon still shows.
      await load(['a.lnk']);

      expect(container.read(iconsProvider).keys, ['a.lnk']);
    });

    test('an icon that changed replaces the saved one', () async {
      await IconStore(file: file).write({'a.lnk': pixel(1)});
      start();
      fakes.icons.icons['a.lnk'] = pixel(9);

      await load(['a.lnk']);

      final saved = await IconStore(file: file).read();
      expect(saved['a.lnk']!.bytes.first, 9);
    });

    test('drops saved icons of apps that are gone', () async {
      await IconStore(file: file)
          .write({'a.lnk': pixel(1), 'gone.lnk': pixel(2)});
      start();
      fakes.icons.icons['a.lnk'] = pixel(1);

      await load(['a.lnk']);

      expect((await IconStore(file: file).read()).keys, ['a.lnk']);
    });

    test('leaves the file alone when nothing changed', () async {
      await IconStore(file: file).write({'a.lnk': pixel(1)});
      final written = file.lastModifiedSync();
      start();
      fakes.icons.icons['a.lnk'] = pixel(1);

      await load(['a.lnk']);

      expect(file.lastModifiedSync(), written);
    });
  });
}
