import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/apps/apps_source.dart';
import 'package:watson/search/result.dart';
import 'package:watson/state/bar_controller.dart';

import '../support/fakes.dart';

void main() {
  late Fakes fakes;
  late ProviderContainer container;

  BarState state() => container.read(barControllerProvider);
  BarController controller() => container.read(barControllerProvider.notifier);

  Future<void> start() async {
    fakes = Fakes(apps: ['Notepad']);
    container = ProviderContainer(overrides: fakes.overrides);
    addTearDown(container.dispose);
    await controller().start();
  }

  List<String> labels(List<ResultAction> actions) => [
    for (final action in actions) action.label,
  ];

  test('an app offers what the OS can do with it', () async {
    await start();
    controller().setQuery('notep');

    expect(labels(state().selectedResult!.more), [
      if (Platform.isWindows) ...[
        'Show install folder',
        'Run as administrator',
        'Uninstall in Settings',
      ],
      if (Platform.isMacOS) 'Show in folder',
    ]);
  });

  test('a packaged app offers nothing on Windows', () {
    final calculator = AppEntry(
      name: 'Calculator',
      path: r'shell:AppsFolder\Microsoft.WindowsCalculator_8wekyb3d8bbwe!App',
    );

    expect(labels(calculator.more), [if (Platform.isMacOS) 'Show in folder']);
  });

  test(
    'a shortcut is one whatever case its name ends in',
    skip: !Platform.isWindows,
    () {
      final shouty = AppEntry(name: 'Tool', path: 'C:/apps/TOOL.LNK');

      expect(labels(shouty.more), contains('Run as administrator'));
    },
  );

  test('opening an app learns what was typed for it', () async {
    await start();
    controller().setQuery('Note');
    final id = state().selectedResult!.id;

    await controller().openSelected();

    expect(fakes.usage.weightsAfter('no')?.call(id), 1);
    expect(fakes.usage.weightsAfter('x'), isNull);
  });

  test('the list is made once for each app', () async {
    await start();
    controller().setQuery('notep');
    final first = state().selectedResult!.more;
    controller().setQuery('notepa');

    expect(identical(state().selectedResult!.more, first), isTrue);
  });

  test('each of those reaches the app it is on', () async {
    await start();
    controller().setQuery('notep');
    final app = state().selectedResult!;
    final path = (app.action as OpenPath).path;

    for (final action in app.more) {
      await controller().run(app, action);
    }

    expect(fakes.opener.installShown, Platform.isWindows ? [path] : isEmpty);
    expect(fakes.opener.adminRuns, Platform.isWindows ? [path] : isEmpty);
    expect(
      fakes.opener.opened,
      Platform.isWindows ? ['ms-settings:appsfeatures'] : isEmpty,
    );
    expect(fakes.opener.revealed, Platform.isMacOS ? [path] : isEmpty);
  });
}
