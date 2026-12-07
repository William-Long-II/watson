import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/search/result.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/providers.dart';
import 'package:watson/state/settings.dart';
import 'package:watson/state/update_controller.dart';
import 'package:watson/ui/app.dart';
import 'package:watson/ui/settings/controls.dart';
import 'package:watson/update/release.dart';
import 'package:watson/version.dart';

import '../support/fakes.dart';

const _downloads =
    'https://github.com/William-Long-II/watson/releases/download/';
final _hash = 'ab' * 32;

String _manifest({
  String version = '9.1.0',
  String? url,
  String? sha256,
  String platform = 'windows-x64',
}) =>
    '{"version": "$version", "notes": "https://example.test/notes", '
    '"platforms": {"$platform": {"url": '
    '"${url ?? '${_downloads}v$version/Watson-$version-setup.exe'}", '
    '"sha256": "${sha256 ?? _hash}"}}}';

void main() {
  group('Version', () {
    test('is read from three numbers', () {
      expect(Version.parse('2.10.3'), const Version(2, 10, 3));
      expect(Version.parse(' v2.0.0 '), const Version(2, 0, 0));
      expect(Version.parse('2.0.0+7'), const Version(2, 0, 0));
      expect('${Version.parse('2.10.3')}', '2.10.3');
      for (final wrong in [
        '2.0',
        '2.0.0.1',
        'two',
        '2.0.0-beta',
        '',
        '2.x.0',
      ]) {
        expect(Version.parse(wrong), isNull, reason: wrong);
      }
    });

    test('is newer by its numbers, not its letters', () {
      expect(const Version(2, 10, 0) > const Version(2, 9, 9), isTrue);
      expect(const Version(3, 0, 0) > const Version(2, 99, 99), isTrue);
      expect(const Version(2, 0, 1) > const Version(2, 0, 1), isFalse);
      expect(const Version(2, 0, 0) > const Version(2, 0, 1), isFalse);
    });

    test('this build has one, and it is the one Windows is told', () {
      expect(Version.parse(watsonVersion), isNotNull);
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('\nversion: $watsonVersion+'));
    });
  });

  group('a manifest', () {
    test('gives the release for this platform', () {
      final release = releaseFrom(_manifest(), platform: 'windows-x64')!;
      expect(release.version, const Version(9, 1, 0));
      expect(release.url, '${_downloads}v9.1.0/Watson-9.1.0-setup.exe');
      expect(release.sha256, _hash);
      expect(release.notes, 'https://example.test/notes');
    });

    test('gives nothing for a platform it does not name', () {
      expect(releaseFrom(_manifest(), platform: 'macos'), isNull);
    });

    test('is refused when its installer is anywhere else', () {
      for (final url in [
        'https://evil.test/Watson-setup.exe',
        'http://github.com/William-Long-II/watson/releases/download/v9/a.exe',
        'https://github.com/someone-else/watson/releases/download/v9/a.exe',
        '$_downloads../../../other/repo/a.exe',
      ]) {
        expect(
          releaseFrom(_manifest(url: url), platform: 'windows-x64'),
          isNull,
          reason: url,
        );
      }
    });

    test('is refused without a whole hash', () {
      expect(
        releaseFrom(_manifest(sha256: 'abc'), platform: 'windows-x64'),
        isNull,
      );
      final upper = releaseFrom(
        _manifest(sha256: 'AB' * 32),
        platform: 'windows-x64',
      );
      expect(upper!.sha256, _hash);
    });

    test('is refused when it is not understood', () {
      for (final text in [
        'not json',
        '[]',
        '{}',
        '{"version": "new", "platforms": {}}',
        '{"version": "9.0.0"}',
      ]) {
        expect(releaseFrom(text, platform: 'windows-x64'), isNull);
      }
    });
  });

  group('looking for an update', () {
    late Fakes fakes;
    late ProviderContainer container;
    var now = DateTime(2026, 3, 7, 9);

    UpdateState state() => container.read(updateProvider);
    UpdateController updates() => container.read(updateProvider.notifier);
    BarState bar() => container.read(barControllerProvider);
    BarController controller() =>
        container.read(barControllerProvider.notifier);

    Future<void> start({Settings? settings, bool byHand = false}) async {
      now = DateTime(2026, 3, 7, 9);
      fakes = Fakes(now: () => now);
      if (settings != null) fakes.settings.write(settings);
      container = ProviderContainer(
        overrides: [
          ...fakes.overrides,
          updateByHandProvider.overrideWithValue(byHand),
        ],
      );
      addTearDown(container.dispose);
      await controller().start();
      await pumpEventQueue();
    }

    test('finds a newer release when Watson starts', () async {
      fakes = Fakes()..updates.publish('9.1.0');
      container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      await controller().start();
      await pumpEventQueue();

      final found = state() as UpdateAvailable;
      expect(found.release.version, const Version(9, 1, 0));
    });

    test('says nothing when it cannot look unasked', () async {
      await start();
      expect(fakes.updates.looks, 1);
      expect(state(), isA<UpdateUnknown>());
    });

    test('says why when asked to look and it cannot', () async {
      await start();
      await updates().look();

      final failed = state() as UpdateFailed;
      expect(failed.message, 'No release has been published yet.');
      expect(failed.release, isNull);
    });

    test('this version, or an older one, is not an update', () async {
      await start();
      fakes.updates.publish(watsonVersion);
      await updates().look();
      expect(state(), isA<UpdateCurrent>());

      fakes.updates.publish('1.8.0');
      await updates().look();
      expect(state(), isA<UpdateCurrent>());
    });

    test('a manifest for somewhere else is not trusted', () async {
      await start();
      fakes.updates.manifest_ = _manifest(url: 'https://evil.test/setup.exe');
      await updates().look();

      expect(
        (state() as UpdateFailed).message,
        'The release is not described as expected.',
      );
    });

    test('looks again when the bar is opened half a day later', () async {
      await start();
      fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
      await pumpEventQueue();
      expect(fakes.updates.looks, 1, reason: 'looked a moment ago');

      now = now.add(const Duration(hours: 13));
      fakes.updates.publish('9.1.0');
      fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
      await pumpEventQueue();

      expect(fakes.updates.looks, 2);
      expect(state(), isA<UpdateAvailable>());
    });

    test('does not look unasked when the user said not to', () async {
      await start(
        settings: const Settings(webOffer: false, checkForUpdates: false),
      );
      now = now.add(const Duration(days: 3));
      fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
      await pumpEventQueue();
      expect(fakes.updates.looks, 0);

      fakes.updates.publish('9.1.0');
      await updates().look();
      expect(state(), isA<UpdateAvailable>(), reason: 'asked to');
    });

    test('the setting survives being saved', () {
      const off = Settings(checkForUpdates: false);
      expect(Settings.fromJson(off.toJson()).checkForUpdates, isFalse);
      expect(Settings.fromJson(const {}).checkForUpdates, isTrue);
    });

    test('installing fetches it, starts the installer and quits', () async {
      await start();
      fakes.updates.publish('9.1.0');
      await updates().look();

      await controller().installUpdate();

      expect(fakes.updates.downloaded, [
        '${_downloads}v9.1.0/Watson-9.1.0-setup.exe',
      ]);
      expect(fakes.updates.installed, [r'C:\data\updates\setup-9.1.0.exe']);
      expect(fakes.window.quits, 1);
      expect(state(), isA<UpdateInstalling>());
    });

    test('installing takes what is newest by then', () async {
      await start();
      fakes.updates.publish('9.1.0');
      await updates().look();
      fakes.updates.publish('9.2.0');

      await controller().installUpdate();

      expect(fakes.updates.downloaded, [
        '${_downloads}v9.2.0/Watson-9.2.0-setup.exe',
      ]);
      expect((state() as UpdateInstalling).release.version.toString(), '9.2.0');
    });

    test('installing takes what was found when nobody can say '
        'what is newest', () async {
      await start();
      fakes.updates.publish('9.1.0');
      await updates().look();
      fakes.updates.manifest_ = null;

      await controller().installUpdate();

      expect(fakes.updates.downloaded, [
        '${_downloads}v9.1.0/Watson-9.1.0-setup.exe',
      ]);
    });

    test('one waiting does not stop a newer one being found', () async {
      await start();
      fakes.updates.publish('9.1.0');
      await updates().look();

      now = now.add(const Duration(hours: 13));
      fakes.updates.publish('9.2.0');
      fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
      await pumpEventQueue();

      final found = state() as UpdateAvailable;
      expect(found.release.version, const Version(9, 2, 0));
    });

    test('a packaged copy opens the page and stays open', () async {
      await start(byHand: true);
      fakes.updates.publish('9.1.0');
      await updates().look();

      await controller().installUpdate();

      expect(fakes.opener.opened, [releasePage]);
      expect(fakes.updates.downloaded, isEmpty);
      expect(fakes.updates.installed, isEmpty);
      expect(fakes.window.quits, 0);
      expect(state(), isA<UpdateAvailable>());
    });

    test('a download that fails leaves Watson open, to try again', () async {
      await start();
      fakes.updates
        ..publish('9.1.0')
        ..downloadFailure = 'The download is not the file that was published.';
      await updates().look();

      await controller().installUpdate();

      final failed = state() as UpdateFailed;
      expect(failed.message, contains('not the file that was published'));
      expect(failed.release!.version, const Version(9, 1, 0));
      expect(fakes.updates.installed, isEmpty);
      expect(fakes.window.quits, 0);

      fakes.updates.downloadFailure = null;
      await controller().installUpdate();
      expect(fakes.updates.installed, hasLength(1));
    });

    test('nothing is installed when nothing was found', () async {
      await start();
      await controller().installUpdate();
      expect(fakes.updates.downloaded, isEmpty);
      expect(fakes.window.quits, 0);
    });

    test('the bar offers the update by name, and Enter installs it', () async {
      await start();
      controller().setQuery('update');
      expect(bar().results.where((r) => r.title == 'Update Watson'), isEmpty);

      fakes.updates.publish('9.1.0');
      await updates().look();
      controller().setQuery('update');
      final row = bar().results.firstWhere((r) => r.title == 'Update Watson');
      expect(row.subtitle, 'Version 9.1.0 is ready to install');
      expect(row.kind, ResultKind.command);
      expect(row.action.label, 'Install');
      controller().select(bar().results.indexOf(row));

      await controller().openSelected();

      expect(fakes.updates.installed, hasLength(1));
      expect(fakes.window.quits, 1);
    });
  });

  group('the About page', () {
    late Fakes fakes;
    late ProviderContainer container;

    Future<void> pumpPage(WidgetTester tester, {String? published}) async {
      tester.view.physicalSize = const Size(720, 468);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      fakes = Fakes();
      if (published != null) fakes.updates.publish(published);
      container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const WatsonApp(),
        ),
      );
      await container.read(barControllerProvider.notifier).start();
      fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.comma);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      await tester.tap(find.text('About'));
      await tester.pumpAndSettle();
    }

    Future<void> press(WidgetTester tester, String label) async {
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    testWidgets('says the version, and that a newer one is ready', (
      tester,
    ) async {
      await pumpPage(tester, published: '9.1.0');

      expect(find.text('Version $watsonVersion'), findsOneWidget);
      expect(find.text('Version 9.1.0 is ready'), findsOneWidget);

      await press(tester, 'Install');

      expect(fakes.updates.installed, hasLength(1));
      expect(fakes.window.quits, 1);
    });

    testWidgets('Look now says so when there is nothing newer', (tester) async {
      await pumpPage(tester);
      expect(find.text('Not looked for yet.'), findsOneWidget);

      fakes.updates.publish(watsonVersion);
      await press(tester, 'Look now');

      expect(find.text('Watson is up to date'), findsOneWidget);
    });

    testWidgets('Look now says why it could not look', (tester) async {
      await pumpPage(tester);
      await press(tester, 'Look now');

      expect(find.text('Could not look for a newer version'), findsOneWidget);
      expect(find.text('No release has been published yet.'), findsOneWidget);
    });

    testWidgets('the switch stops Watson looking unasked', (tester) async {
      await pumpPage(tester);
      final toggle = find.byWidgetPredicate(
        (widget) =>
            widget is SettingsSwitch && widget.label == 'Look for updates',
      );
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(fakes.settings.read().checkForUpdates, isFalse);
    });
  });
}
