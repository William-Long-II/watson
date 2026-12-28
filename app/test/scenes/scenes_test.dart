import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/scenes/scene.dart';
import 'package:watson/scenes/scene_start.dart';
import 'package:watson/scenes/scene_starter.dart';
import 'package:watson/scenes/scenes_source.dart';
import 'package:watson/search/keywords.dart';
import 'package:watson/search/result.dart';
import 'package:watson/snippets/snippet.dart';
import 'package:watson/state/action_runner.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/settings.dart';
import 'package:watson/state/providers.dart';
import 'package:watson/ui/app.dart';
import 'package:watson/ui/settings/controls.dart';
import 'package:watson/ui/settings/scenes_page.dart';

import '../support/fakes.dart';

const _work = Scene(
  name: 'Morning work',
  keyword: 'mw',
  steps: ['Paint', 'https://mail.test/inbox', r'C:\Users\sam\Documents'],
);
const _music = Scene(name: 'Music', steps: ['Calc']);

OpenWindow _paint(int id) => OpenWindow(
  id: id,
  title: 'Paint $id',
  program: 'mspaint.exe',
  path: r'C:\Windows\mspaint.exe',
);

void main() {
  group('a step', () {
    test('is a link when it starts with a scheme', () {
      expect(SceneStep.parse(' https://a.test/x '), isA<OpenLink>());
      expect(SceneStep.parse('mailto:sam@a.test'), isA<OpenLink>());
      expect(SceneStep.parse('ms-settings:display'), isA<OpenLink>());
    });

    test('is a file when it is a whole path', () {
      final drive = SceneStep.parse(r'C:\Users\sam\plan.txt');
      expect((drive as OpenFile).path, r'C:\Users\sam\plan.txt');
      expect(SceneStep.parse('d:/work'), isA<OpenFile>());
      expect(SceneStep.parse(r'\\server\share'), isA<OpenFile>());
    });

    test('is otherwise an app, by name', () {
      expect((SceneStep.parse(' Paint ') as OpenApp).name, 'Paint');
      expect(SceneStep.parse('Notes: daily'), isA<OpenApp>());
      expect(SceneStep.parse('github.com'), isA<OpenApp>());
    });
  });

  group('where a step puts its window', () {
    test('is read from the end of the line, after an @', () {
      final app = SceneStep.parse('Visual Studio Code @ left');
      expect((app as OpenApp).name, 'Visual Studio Code');
      expect(app.place, const ScenePlace(ScenePart.left));

      final folder = SceneStep.parse(r'C:\Work\notes @ right screen 2');
      expect((folder as OpenFile).path, r'C:\Work\notes');
      expect(folder.place, const ScenePlace(ScenePart.right, screen: 2));

      final page = SceneStep.parse('https://mail.test @ Full Main');
      expect((page as OpenLink).address, 'https://mail.test');
      expect(page.place, const ScenePlace(ScenePart.full));

      expect(
        SceneStep.parse('Spotify @ centre screen 3').place,
        const ScenePlace(ScenePart.centre, screen: 3),
      );
      expect(
        SceneStep.parse('Spotify @ center').place,
        const ScenePlace(ScenePart.centre),
      );
    });

    test('is none when the line does not end in a place', () {
      final mail = SceneStep.parse('mailto:sam@a.test');
      expect((mail as OpenLink).address, 'mailto:sam@a.test');
      expect(mail.place, isNull);
      expect(SceneStep.parse('Paint').place, isNull);

      final named = SceneStep.parse('Notes @ Home');
      expect((named as OpenApp).name, 'Notes @ Home');
      expect(named.place, isNull);
      expect(
        (SceneStep.parse('Paint @ left screen 0') as OpenApp).name,
        'Paint @ left screen 0',
      );
    });

    test('a place spelt wrong is caught as an app with no such name', () {
      const scene = Scene(name: 'A', steps: ['Paint @ lfet']);
      expect(
        scene.problem(const [], knowsApp: (name) => name == 'Paint'),
        startsWith('No app is called “Paint @ lfet”'),
      );
      const right = Scene(name: 'A', steps: ['Paint @ left screen 2']);
      expect(
        right.problem(const [], knowsApp: (name) => name == 'Paint'),
        isNull,
      );
    });

    test('is kept as written when the scene is saved', () {
      const scene = Scene(name: 'A', steps: ['Paint @ right screen 2']);
      expect(Scene.fromJson(scene.toJson()), scene);
    });
  });

  group('Scene', () {
    test('takes its steps from the lines that say something', () {
      expect(Scene.stepsFrom('  Paint \r\n\n https://a.test\n   \n'), [
        'Paint',
        'https://a.test',
      ]);
    });

    test('says what is wrong with it', () {
      String? problem(Scene scene) => scene.problem(
        const [_work],
        reserved: const {'sn', 'sig'},
        knowsApp: (name) => name == 'Paint',
        exists: (path) => path == r'C:\here',
      );

      expect(problem(const Scene(name: 'A', steps: ['Paint'])), isNull);
      expect(
        problem(const Scene(name: '', steps: ['Paint'])),
        contains('name'),
      );
      expect(
        problem(const Scene(name: 'A', steps: [])),
        'Give it something to open.',
      );
      expect(
        problem(const Scene(name: 'A', keyword: 'a b', steps: ['Paint'])),
        contains('space'),
      );
      expect(
        problem(const Scene(name: 'A', keyword: 'sig', steps: ['Paint'])),
        contains('already means something'),
      );
      expect(
        problem(const Scene(name: 'morning WORK', steps: ['Paint'])),
        contains('already called'),
      );
      expect(
        problem(const Scene(name: 'A', keyword: 'mw', steps: ['Paint'])),
        contains('another scene'),
      );
      expect(
        problem(const Scene(name: 'A', steps: ['Paint', 'Pian'])),
        startsWith('No app is called “Pian”.'),
      );
      expect(
        problem(const Scene(name: 'A', steps: [r'C:\here', r'C:\gone'])),
        r'There is nothing at C:\gone.',
      );
      expect(
        problem(const Scene(name: 'A', steps: ['https://anything.test'])),
        isNull,
      );
    });

    test('survives being saved; nonsense is dropped', () {
      expect(Scene.fromJson(_work.toJson()), _work);
      expect(Scene.fromJson({'name': 'A'}), isNull);
      expect(Scene.fromJson({'name': 'A', 'steps': <String>[]}), isNull);
      expect(Scene.fromJson('nonsense'), isNull);

      final settings = Settings.fromJson(
        const Settings(scenes: [_work, _music]).toJson(),
      );
      expect(settings.scenes, [_work, _music]);
      expect(Settings.fromJson(const {}).scenes, isEmpty);
    });

    test('differs when a step does', () {
      const other = Scene(name: 'Music', steps: ['Paint']);
      expect(other == _music, isFalse);
      expect(const Scene(name: 'Music', steps: ['Calc']), _music);
    });
  });

  group('ScenesSource', () {
    final source = ScenesSource(const [_work, _music]);
    List<String> titles(String query) => [
      for (final result in source.search(query)) result.title,
    ];

    test('finds a scene by its name', () {
      final result = source.search('morn').single;
      expect(result.title, 'Morning work');
      expect(result.kind, ResultKind.scene);
      expect((result.action as RunScene).scene, _work);
      expect(result.action.label, 'Start');
      expect(result.highlights, [0, 1, 2, 3]);
      expect(result.exclusive, isFalse);
      expect(
        result.subtitle,
        r'mw · Paint, https://mail.test/inbox, C:\Users\sam\Documents',
      );
    });

    test('a long list of steps is cut, never inside an emoji', () {
      final long = ScenesSource([
        Scene(name: 'Long', steps: ['${'a' * 78}😀', 'more']),
      ]);
      expect(long.search('long').single.subtitle, '${'a' * 78}…');
    });

    test('but not by letters scattered through it', () {
      expect(titles('mgk'), isEmpty);
      expect(titles(''), isEmpty);
    });

    test('puts one first when its keyword is typed whole', () {
      final result = source.search('mw').single;
      expect(result.score, ScenesSource.keywordScore);
      expect(titles('m'), contains('Music'));
    });

    test('lists them all, in order, under the keyword and a space', () {
      final results = source.search('sc ');
      expect(titles('sc '), ['Morning work', 'Music']);
      expect(results.every((result) => result.exclusive), isTrue);
      expect(results.first.score, greaterThan(results.last.score));
      expect(titles('sc'), isEmpty, reason: 'the space is what asks');
    });

    test('narrows the list by name, keyword or what is opened', () {
      expect(titles('sc mus'), ['Music']);
      expect(titles('sc mw'), ['Morning work']);
      expect(titles('sc mail.test'), ['Morning work']);
      expect(titles('sc zebra'), ['No scene has “zebra”']);
    });

    test('says so when there are none', () {
      final empty = ScenesSource(const []).search('sc ').single;
      expect(empty.title, 'No scenes yet');
      expect(empty.action, isA<NoAction>());
    });

    test('answers to another keyword when given one', () {
      final moved = ScenesSource(const [_music], keyword: 'go');
      expect(moved.search('go ').single.title, 'Music');
      expect(moved.search('sc '), isEmpty);
    });
  });

  group('in the bar', () {
    late Fakes fakes;
    late ProviderContainer container;

    BarState state() => container.read(barControllerProvider);
    BarController controller() =>
        container.read(barControllerProvider.notifier);

    Future<void> start({
      List<Scene> scenes = const [_work, _music],
      Map<String, String> paths = const {},
    }) async {
      fakes = Fakes(apps: ['Paint', 'Calc', 'Google Chrome'])
        ..catalog.paths = paths
        ..settings.write(Settings(webOffer: false, scenes: scenes));
      container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      await controller().start();
      fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
      await pumpEventQueue();
    }

    test('Enter opens everything in the scene, in order', () async {
      await start();
      controller().setQuery('mw');
      expect(state().results.first.title, 'Morning work');

      await controller().openSelected();

      expect(fakes.opener.opened, [
        r'C:\apps\Paint.lnk',
        'https://mail.test/inbox',
        r'C:\Users\sam\Documents',
      ]);
      expect(fakes.window.hides, 1);
    });

    test('a window is put where its line says, once it opens', () async {
      await start(
        scenes: const [
          Scene(name: 'Desk', steps: ['Paint @ left', 'Calc']),
        ],
      );
      const paint = OpenWindow(
        id: 7,
        title: 'Untitled - Paint',
        program: 'Paint',
        path: r'C:\Windows\mspaint.exe',
      );
      fakes.switcher
        ..programs = {
          r'C:\apps\Paint.lnk': [r'C:\Windows\mspaint.exe'],
        }
        ..onLook = (looks) {
          // Paint's window shows on the third look.
          if (looks == 2) fakes.switcher.open = [paint];
        };
      controller().setQuery('desk');

      await controller().openSelected();

      expect(fakes.opener.opened, [r'C:\apps\Paint.lnk', r'C:\apps\Calc.lnk']);
      expect(fakes.switcher.placed, [
        (7, ScenePart.left, 0),
        (7, ScenePart.left, 0),
      ]);
    });

    test('in a scene with places, a line with none keeps its window from '
        'a later line', () async {
      await start(
        scenes: const [
          Scene(name: 'Desk', steps: ['Paint', 'Paint @ left']),
        ],
      );
      final from = fakes.switcher.looks;
      fakes.switcher
        ..programs = {
          r'C:\apps\Paint.lnk': [r'C:\Windows\mspaint.exe'],
        }
        ..onLook = (looks) {
          // The first line's window shows only once both are waiting.
          if (looks == from + 4) fakes.switcher.open = [_paint(1)];
          if (looks == from + 9) {
            fakes.switcher.open = [_paint(2), _paint(1)];
          }
        };
      controller().setQuery('desk');

      await controller().openSelected();

      expect(fakes.switcher.placed.toSet(), {(2, ScenePart.left, 0)});
    });

    test('a Store app is told by its package', () async {
      const id = r'shell:AppsFolder\Microsoft.Paint_8wekyb3d8bbwe!App';
      await start(
        scenes: const [
          Scene(name: 'Desk', steps: ['Paint @ right']),
        ],
        paths: {'Paint': id},
      );
      final from = fakes.switcher.looks;
      fakes.switcher.onLook = (looks) {
        if (looks == from + 2) {
          fakes.switcher.open = [
            const OpenWindow(
              id: 4,
              title: 'Untitled - Paint',
              program: 'mspaint.exe',
              path:
                  r'C:\Program Files\WindowsApps\Microsoft.Paint_11.2410.0_'
                  r'x64__8wekyb3d8bbwe\PaintApp\mspaint.exe',
            ),
          ];
        }
      };
      controller().setQuery('desk');

      await controller().openSelected();

      expect(fakes.opener.opened, [id]);
      expect(fakes.switcher.placed.first, (4, ScenePart.right, 0));
    });

    test('a screen that is not there means the main one', () async {
      await start(
        scenes: const [
          Scene(name: 'Desk', steps: ['Paint @ right screen 3']),
        ],
      );
      final from = fakes.switcher.looks;
      fakes
        ..screens = 2
        ..switcher.onLook = (looks) {
          // After the look the step begins with.
          if (looks == from + 1) {
            fakes.switcher.open = [
              const OpenWindow(id: 7, title: 'P', program: 'Paint', path: ''),
            ];
          }
        };
      controller().setQuery('desk');

      await controller().openSelected();

      expect(fakes.switcher.placed.first, (7, ScenePart.right, 0));
    });

    test('a window that cannot be placed still opens', () async {
      await start(
        scenes: const [
          Scene(name: 'Desk', steps: ['Paint @ left', 'Calc @ right']),
        ],
      );
      fakes.switcher.whatOpensFails = true;
      controller().setQuery('desk');

      await controller().openSelected();

      expect(fakes.opener.opened, [r'C:\apps\Paint.lnk', r'C:\apps\Calc.lnk']);
      expect(fakes.switcher.placed, isEmpty);
    });

    test('a line with no place is watched for its window, but not '
        'placed', () async {
      await start();
      fakes.switcher.programs = {
        r'C:\apps\Paint.lnk': [r'C:\Windows\mspaint.exe'],
      };
      final from = fakes.switcher.looks;
      fakes.switcher.onLook = (looks) {
        if (looks == from + 2) fakes.switcher.open = [_paint(3)];
      };
      controller().setQuery('mw');
      await controller().openSelected();

      expect(fakes.switcher.placed, isEmpty);
      expect(fakes.switcher.looks, greaterThan(from + 2));
    });

    group('closing', () {
      const desk = Scene(name: 'Desk', steps: ['Paint', 'Calc']);
      final mine = _paint(2);
      final theirs = _paint(1);

      /// Runs Desk with [theirs] open already; Paint opens [mine], and
      /// Calc no window Watson can tell.
      Future<void> runDesk() async {
        await start(scenes: const [desk]);
        fakes.switcher
          ..open = [theirs]
          ..programs = {
            r'C:\apps\Paint.lnk': [r'C:\Windows\mspaint.exe'],
          };
        final from = fakes.switcher.looks;
        fakes.switcher.onLook = (looks) {
          if (looks == from + 2) fakes.switcher.open = [mine, theirs];
        };
        controller().setQuery('desk');
        await controller().openSelected();
        fakes.switcher.onLook = null;
        fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
        await pumpEventQueue();
      }

      CloseScene? closeAction() =>
          state().results.first.more.whereType<CloseScene>().firstOrNull;

      test('is not offered before the scene has run', () async {
        await start(scenes: const [desk]);
        controller().setQuery('desk');

        expect(state().results.first.title, 'Desk');
        expect(closeAction(), isNull);
      });

      test('closes only the windows the run opened, and says what was '
          'left alone', () async {
        await runDesk();
        controller().setQuery('desk');
        final close = closeAction();
        expect(close?.label, 'Close Desk');
        fakes.switcher.onChange = () => fakes.switcher.open = [theirs];

        await controller().run(state().results.first, close!);

        expect(fakes.switcher.changed, [(2, WindowChange.close)]);
        final row = state().results.single;
        expect(row.title, 'Closed 1 window of Desk');
        expect(row.subtitle, 'Left alone: Calc (no new window came)');
        expect(fakes.window.hides, 1, reason: 'the bar stays to say so');

        controller().setQuery('desk');
        expect(closeAction(), isNull, reason: 'nothing of Desk is open');
      });

      test('a window still open after asking stays the scene\'s', () async {
        await runDesk();
        controller().setQuery('desk');

        // The app asked to save, and the user kept it.
        await controller().run(state().results.first, closeAction()!);

        expect(state().results.single.title, 'Closed nothing of Desk');
        expect(
          state().results.single.subtitle,
          startsWith('Still open: mspaint.exe'),
        );
        controller().setQuery('desk');
        expect(closeAction(), isNotNull);
      });

      test('a second run adds to what closing closes', () async {
        await runDesk();
        final from = fakes.switcher.looks;
        fakes.switcher.onLook = (looks) {
          if (looks == from + 2) {
            fakes.switcher.open = [_paint(5), mine, theirs];
          }
        };
        controller().setQuery('desk');
        await controller().openSelected();
        fakes.switcher.onLook = null;
        fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
        await pumpEventQueue();
        controller().setQuery('desk');

        await controller().run(state().results.first, closeAction()!);

        expect(fakes.switcher.changed, [
          (2, WindowChange.close),
          (5, WindowChange.close),
        ]);
      });

      test('an app already open that the scene brings forward is left '
          'alone', () async {
        const front = Scene(name: 'Front', steps: ['Paint']);
        await start(scenes: const [front]);
        final other = _paint(9);
        fakes.switcher
          ..open = [theirs]
          ..programs = {
            r'C:\apps\Paint.lnk': [r'C:\Windows\mspaint.exe'],
          };
        controller().setQuery('front');
        await controller().openSelected();
        // The user opens another Paint window themselves.
        fakes.switcher.open = [other, theirs];
        fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
        await pumpEventQueue();
        controller().setQuery('front');

        expect(closeAction(), isNull);
        await controller().run(state().results.first, const CloseScene(front));

        expect(fakes.switcher.changed, isEmpty);
        expect(
          state().results.single.subtitle,
          'Left alone: Paint (it was open before the scene)',
        );
      });

      test('the closing row is not shown once other words are typed', () async {
        await runDesk();
        controller().setQuery('desk');
        fakes.switcher.onChange = () {
          fakes.switcher.open = [theirs];
          controller().setQuery('paint');
        };

        await controller().run(state().results.first, closeAction()!);

        expect(fakes.switcher.changed, [(2, WindowChange.close)]);
        expect(state().query, 'paint');
        expect(
          state().results.map((result) => result.title),
          isNot(contains('Closed 1 window of Desk')),
        );
      });

      test('the closing row is not shown once the bar has closed', () async {
        await runDesk();
        controller().setQuery('desk');
        fakes.switcher.onChange = () {
          fakes.switcher.open = [theirs];
          // An app asking to save takes the keyboard, and the bar goes.
          unawaited(controller().dismiss());
        };

        await controller().run(state().results.first, closeAction()!);
        await pumpEventQueue();
        fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
        await pumpEventQueue();

        expect(state().visible, isTrue);
        expect(
          state().results.map((result) => result.title),
          isNot(contains('Closed 1 window of Desk')),
        );
      });
    });

    test('an app is found by part of its name', () async {
      await start(
        scenes: const [
          Scene(name: 'Web', steps: ['chrome']),
        ],
      );
      controller().setQuery('sc ');
      await controller().openSelected();

      expect(fakes.opener.opened, [r'C:\apps\Google Chrome.lnk']);
    });

    test('an app that has gone is passed over', () async {
      await start(
        scenes: const [
          Scene(name: 'Old', steps: ['Removed App', 'Calc']),
        ],
      );
      controller().setQuery('old');
      await controller().openSelected();

      expect(fakes.opener.opened, [r'C:\apps\Calc.lnk']);
    });

    test('a scene sits under an app that matches as well', () async {
      await start(
        scenes: const [
          Scene(name: 'Painting', steps: ['Paint']),
        ],
      );
      controller().setQuery('pai');

      expect(
        [
          for (final result in state().results)
            if (result.kind != ResultKind.command) result.title,
        ],
        ['Paint', 'Painting'],
      );
    });

    test('the Scenes command types the keyword in use', () async {
      await start();
      container
          .read(settingsProvider.notifier)
          .setKeywords(const Keywords().change(Keyword.scenes, 'go'));
      controller().setQuery('scenes');
      final command = state().results.firstWhere(
        (result) => result.kind == ResultKind.command,
      );
      expect(command.subtitle, 'Or type go and a space');
      controller().select(state().results.indexOf(command));

      await controller().openSelected();

      expect(state().query, 'go ');
      expect(state().results.first.title, 'Morning work');
    });
  });

  group('the Scenes page', () {
    late Fakes fakes;
    late ProviderContainer container;

    Future<void> pumpPage(
      WidgetTester tester, {
      Settings? settings,
      List<Screen> screens = const [],
    }) async {
      tester.view.physicalSize = const Size(720, 468);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      fakes = Fakes(apps: ['Calc', 'Paint'])
        ..existing.addAll([r'C:\work', r'C:\work\plan.txt'])
        ..desktop.connected = [...screens];
      if (settings != null) fakes.settings.write(settings);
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
      await tester.tap(find.text('Scenes'));
      await tester.pumpAndSettle();
    }

    final fields = find.byType(TextField, skipOffstage: false);

    Future<void> press(WidgetTester tester, String label) async {
      // What was typed may have made the form taller.
      await tester.pump();
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    testWidgets('a scene is added, changed and removed', (tester) async {
      await pumpPage(tester);
      expect(find.text('No scenes'), findsOneWidget);

      await tester.enterText(fields.at(0), 'Dev');
      await tester.enterText(fields.at(1), 'Coding');
      await press(tester, 'Add');
      expect(find.text('Give it something to open.'), findsOneWidget);

      await tester.enterText(fields.at(2), 'Paint\n\nC:\\work\n');
      await press(tester, 'Add');
      final added = fakes.settings.read().scenes.single;
      expect((added.keyword, added.name), ('dev', 'Coding'));
      expect(added.steps, ['Paint', r'C:\work']);

      await tester.ensureVisible(find.bySemanticsLabel('Change Coding'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Change Coding'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(fields.at(2)).controller!.text,
        ['Paint', r'C:\work'].join('\n'),
      );
      await tester.enterText(fields.at(1), 'Programming');
      await press(tester, 'Save');
      expect(fakes.settings.read().scenes.single.name, 'Programming');

      await tester.ensureVisible(find.bySemanticsLabel('Remove Programming'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Remove Programming'));
      await tester.pumpAndSettle();
      expect(fakes.settings.read().scenes, isEmpty);
    });

    testWidgets('each line says what it will open, as it is typed', (
      tester,
    ) async {
      await pumpPage(tester);
      expect(find.text('This will open'), findsNothing);

      await tester.enterText(
        fields.at(2),
        'pain\nC:\\work\nC:\\work\\plan.txt\nhttps://a.test\nmailto:sam@a.test',
      );
      await tester.pump();

      String line(int index) => tester
          .widgetList<Text>(
            find.descendant(
              of: find.byKey(ValueKey('opens-$index'), skipOffstage: false),
              matching: find.byType(Text, skipOffstage: false),
            ),
          )
          .map((text) => text.data)
          .join(' | ');
      expect(line(0), 'Paint | app');
      expect(line(1), r'C:\work | folder');
      expect(line(2), r'C:\work\plan.txt | file');
      expect(line(3), 'https://a.test | web page');
      expect(line(4), 'mailto:sam@a.test | link');

      await tester.enterText(fields.at(2), 'Photoshop\nC:\\gone');
      await tester.pump();
      expect(line(0), 'No app is called “Photoshop”');
      expect(line(1), r'There is nothing at C:\gone');

      await tester.enterText(fields.at(2), '');
      await tester.pump();
      expect(find.text('This will open'), findsNothing);
    });

    testWidgets('each line says where its window goes, if it says', (
      tester,
    ) async {
      await pumpPage(tester);
      await tester.enterText(
        fields.at(2),
        'pain @ left\nC:\\work @ full screen 2\nhttps://a.test',
      );
      await tester.pump();

      String line(int index) => tester
          .widgetList<Text>(
            find.descendant(
              of: find.byKey(ValueKey('opens-$index'), skipOffstage: false),
              matching: find.byType(Text, skipOffstage: false),
            ),
          )
          .map((text) => text.data)
          .join(' | ');
      expect(line(0), 'Paint | app · left half, main screen');
      expect(line(1), r'C:\work | folder · filling, screen 2');
      expect(line(2), 'https://a.test | web page');
      expect(
        find.textContaining('natively on Wayland', skipOffstage: false),
        findsNothing,
      );
    });

    testWidgets('on Wayland, a place says what cannot be moved', (
      tester,
    ) async {
      scenesOnWayland = true;
      addTearDown(() => scenesOnWayland = false);
      await pumpPage(tester);
      final note = find.textContaining(
        'natively on Wayland can\'t be moved',
        skipOffstage: false,
      );

      await tester.enterText(fields.at(2), 'Paint');
      await tester.pump();
      expect(note, findsNothing, reason: 'only once a line has a place');

      await tester.enterText(fields.at(2), 'Paint @ right');
      await tester.pump();
      expect(note, findsOneWidget);
    });

    testWidgets('a place says when macOS does not let windows be moved', (
      tester,
    ) async {
      await pumpPage(tester);
      fakes.switcher.mayPlaceWindows = false;
      final note = find.textContaining(
        'allowed under Accessibility',
        skipOffstage: false,
      );

      await tester.enterText(fields.at(2), 'Paint');
      await tester.pumpAndSettle();
      expect(note, findsNothing, reason: 'only once a line has a place');

      await tester.enterText(fields.at(2), 'Paint @ right');
      await tester.pumpAndSettle();
      expect(note, findsOneWidget);

      fakes.switcher.mayPlaceWindows = true;
      container.invalidate(mayPlaceWindowsProvider);
      await tester.pumpAndSettle();
      expect(note, findsNothing, reason: 'nothing to say once allowed');
    });

    testWidgets('an app that is not installed is not accepted', (tester) async {
      await pumpPage(tester);

      await tester.enterText(fields.at(1), 'Coding');
      await tester.enterText(fields.at(2), 'Paint\nPhotoshop');
      await press(tester, 'Add');

      expect(
        find.textContaining('No app is called “Photoshop”.'),
        findsOneWidget,
      );
      expect(fakes.settings.read().scenes, isEmpty);
    });

    testWidgets('nor a path with nothing at it', (tester) async {
      await pumpPage(tester);

      await tester.enterText(fields.at(1), 'Coding');
      await tester.enterText(fields.at(2), r'C:\nowhere');
      await press(tester, 'Add');

      expect(find.text(r'There is nothing at C:\nowhere.'), findsOneWidget);
    });

    testWidgets('nor a keyword a list or a snippet has', (tester) async {
      await pumpPage(
        tester,
        settings: const Settings(
          snippets: [Snippet(name: 'Signature', keyword: 'sig', text: 'x')],
        ),
      );
      await tester.enterText(fields.at(1), 'Coding');
      await tester.enterText(fields.at(2), 'Paint');

      for (final keyword in ['sig', 'sc', 'f']) {
        // Pressing Add scrolled the form, and the field with it.
        await tester.ensureVisible(fields.at(0));
        await tester.pumpAndSettle();
        await tester.enterText(fields.at(0), keyword);
        await press(tester, 'Add');
        expect(
          find.text('“$keyword” already means something in the bar.'),
          findsOneWidget,
        );
      }
      expect(fakes.settings.read().scenes, isEmpty);
    });

    Future<void> tapLabel(WidgetTester tester, String label) async {
      await tester.ensureVisible(find.bySemanticsLabel(label));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel(label));
      await tester.pumpAndSettle();
    }

    Future<void> flip(WidgetTester tester) async {
      final toggle = find.byWidgetPredicate(
        (widget) =>
            widget is SettingsSwitch &&
            widget.label == 'Let scenes start by themselves on this computer',
      );
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
    }

    testWidgets('a time and its days go with the scene, renamed or not', (
      tester,
    ) async {
      await pumpPage(tester);
      await tester.enterText(fields.at(1), 'Coding');
      await tester.enterText(fields.at(2), 'Paint');
      await tester.enterText(fields.at(3), '9:30');
      await tester.pump();
      await tapLabel(tester, 'Friday');
      await press(tester, 'Add');

      final start = fakes.settings.read().sceneStarts.single;
      expect(start.toJson(), {
        'scene': 'Coding',
        'at': '09:30',
        'days': [1, 2, 3, 4],
      });
      expect(
        find.text('Starts at 09:30, Mon, Tue, Wed, Thu (not on this computer)'),
        findsOneWidget,
      );

      await tapLabel(tester, 'Change Coding');
      expect(tester.widget<TextField>(fields.at(3)).controller!.text, '09:30');
      await tester.enterText(fields.at(1), 'Programming');
      await press(tester, 'Save');
      expect(fakes.settings.read().sceneStarts.single.scene, 'Programming');

      await tapLabel(tester, 'Change Programming');
      await tester.enterText(fields.at(3), '');
      await press(tester, 'Save');
      expect(fakes.settings.read().sceneStarts, isEmpty);
    });

    testWidgets('a scene removed takes its time with it', (tester) async {
      await pumpPage(
        tester,
        settings: const Settings(
          scenes: [_music],
          sceneStarts: [SceneStart(scene: 'Music', hour: 18, minute: 0)],
        ),
      );
      await tapLabel(tester, 'Remove Music');
      expect(fakes.settings.read().sceneStarts, isEmpty);
    });

    testWidgets('a time that is no time, or has no day, is not accepted', (
      tester,
    ) async {
      await pumpPage(tester);
      await tester.enterText(fields.at(1), 'Coding');
      await tester.enterText(fields.at(2), 'Paint');
      await tester.enterText(fields.at(3), '9 am');
      await press(tester, 'Add');
      expect(
        find.text('Write the time it starts as hh:mm, such as 09:00.'),
        findsOneWidget,
      );

      await tester.enterText(fields.at(3), '09:00');
      await tester.pump();
      for (final day in [
        'Monday',
        'Tuesday',
        'Wednesday',
        'Thursday',
        'Friday',
      ]) {
        await tapLabel(tester, day);
      }
      await press(tester, 'Add');
      expect(find.text('Choose a day for it to start on.'), findsOneWidget);
      expect(fakes.settings.read().scenes, isEmpty);
    });

    testWidgets('scenes start by themselves only once turned on here', (
      tester,
    ) async {
      await pumpPage(tester);
      await flip(tester);
      expect(fakes.settings.read().sceneStartsOn, isTrue);
      expect(fakes.desktop.asks, 1);
      expect(find.text('Notifications are off'), findsNothing);
      await flip(tester);
      expect(fakes.settings.read().sceneStartsOn, isFalse);
    });

    testWidgets('a Mac that will not show notifications is said so', (
      tester,
    ) async {
      await pumpPage(tester);
      fakes.desktop
        ..allowed = false
        ..allowsWhenAsked = false;
      await flip(tester);
      expect(find.text('Notifications are off'), findsOneWidget);

      await press(tester, 'Open Notifications');
      expect(
        fakes.opener.opened.last,
        'x-apple.systempreferences:'
        'com.apple.Notifications-Settings.extension',
      );
      container.read(settingsProvider.notifier).setSceneStartsOn(false);
    });

    testWidgets('a time missed is said under its scene', (tester) async {
      const start = SceneStart(scene: 'Music', hour: 18, minute: 0);
      await pumpPage(
        tester,
        settings: const Settings(scenes: [_music], sceneStarts: [start]),
      );
      container
          .read(startRecordProvider)
          .put(
            'Music',
            StartEntry(
              setting: start.setting,
              armed: DateTime(2026, 12, 1),
              due: '2026-12-28 18:00',
              missed: true,
            ),
          );
      container.read(settingsProvider.notifier).setSceneStartsOn(true);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Starts at 18:00, Monday to Friday · Missed Monday 18:00: the '
          'computer was asleep, locked or Watson was closed',
        ),
        findsOneWidget,
      );
      container.read(settingsProvider.notifier).setSceneStartsOn(false);
    });

    const dell = Screen(id: 'DEL:41A2:12345', name: 'DELL U2723QE');
    const laptop = Screen(id: 'BOE:0A1B', name: 'Built-in', builtIn: true);

    testWidgets('a screen connected now can be chosen to start a scene', (
      tester,
    ) async {
      await pumpPage(tester, screens: const [laptop, dell]);
      // The laptop's own screen is always there, so never offered.
      expect(find.bySemanticsLabel('Built-in'), findsNothing);
      await tester.enterText(fields.at(1), 'Desk');
      await tester.enterText(fields.at(2), 'Paint');
      await tapLabel(tester, 'DELL U2723QE');
      await press(tester, 'Add');

      expect(fakes.settings.read().screenStarts.single.toJson(), {
        'scene': 'Desk',
        'screen': {'id': 'DEL:41A2:12345', 'name': 'DELL U2723QE'},
      });
      expect(fakes.settings.read().sceneStarts, isEmpty);
      expect(fakes.desktop.asks, 1);
      expect(
        find.text('Starts when DELL U2723QE connects (not on this computer)'),
        findsOneWidget,
      );

      // Chosen again, it is let go.
      await tapLabel(tester, 'Change Desk');
      await tapLabel(tester, 'DELL U2723QE');
      await press(tester, 'Save');
      expect(fakes.settings.read().screenStarts, isEmpty);
    });

    testWidgets('a time and a screen are both said under the scene', (
      tester,
    ) async {
      await pumpPage(
        tester,
        settings: const Settings(
          scenes: [_music],
          sceneStarts: [SceneStart(scene: 'Music', hour: 18, minute: 0)],
          screenStarts: [
            ScreenStart(
              scene: 'Music',
              screen: 'DEL:41A2:12345',
              name: 'DELL U2723QE',
            ),
          ],
          sceneStartsOn: true,
        ),
      );
      expect(
        find.text(
          'Starts at 18:00, Monday to Friday and when DELL U2723QE connects',
        ),
        findsOneWidget,
      );
      container.read(settingsProvider.notifier).setSceneStartsOn(false);
    });

    testWidgets('a screen chosen before is kept though not connected now', (
      tester,
    ) async {
      await pumpPage(
        tester,
        settings: const Settings(
          scenes: [_music],
          screenStarts: [
            ScreenStart(
              scene: 'Music',
              screen: 'DEL:41A2:12345',
              name: 'DELL U2723QE',
            ),
          ],
        ),
      );
      await tapLabel(tester, 'Change Music');
      expect(find.text('DELL U2723QE (not connected)'), findsOneWidget);
      await tester.enterText(fields.at(1), 'Records');
      await press(tester, 'Save');
      final start = fakes.settings.read().screenStarts.single;
      expect(start.scene, 'Records');
      expect(start.screen, 'DEL:41A2:12345');

      // Let go, nothing is offered until a screen is connected.
      await tapLabel(tester, 'Change Records');
      await tapLabel(tester, 'DELL U2723QE (not connected)');
      expect(
        find.text(
          'Connect a screen to choose it; the laptop\'s own isn\'t offered.',
        ),
        findsOneWidget,
      );
      fakes.desktop.connected = const [dell];
      fakes.window.emit(const ScreensChanged());
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('DELL U2723QE'), findsOneWidget);
    });
  });

  group('a scene that starts by itself', () {
    const start = SceneStart(scene: 'Work', hour: 9, minute: 0);
    const work = Scene(
      name: 'Work',
      steps: ['Paint', 'Gone app', 'nothing-takes:this'],
    );
    late Fakes fakes;
    late ProviderContainer container;

    var clock = DateTime(2026);

    Future<void> run({required DateTime now, bool on = true}) async {
      clock = now;
      fakes = Fakes(apps: ['Paint'], now: () => clock);
      fakes.opener.refused.add('nothing-takes:this');
      fakes.settings.write(
        Settings(
          webOffer: false,
          scenes: const [work],
          sceneStarts: const [start],
          sceneStartsOn: on,
        ),
      );
      final record = StartRecord()
        ..onSince = DateTime(2026, 12, 28, 8)
        ..put(
          'Work',
          StartEntry(setting: start.setting, armed: DateTime(2026, 12, 28, 8)),
        );
      container = ProviderContainer(
        overrides: [
          ...fakes.overrides,
          startRecordProvider.overrideWithValue(record),
        ],
      );
      addTearDown(container.dispose);
      await container.read(barControllerProvider.notifier).start();
      await pumpEventQueue();
    }

    test('starts with Watson when it is due, and says so', () async {
      await run(now: DateTime(2026, 12, 28, 9, 5));
      expect(fakes.opener.opened, [r'C:\apps\Paint.lnk', 'nothing-takes:this']);
      final shown = fakes.desktop.shown.single;
      expect(shown.title, 'Watson started “Work”');
      expect(
        shown.body,
        'Due at 09:00, started late at 09:05. 2 of 3 things didn\'t open.',
      );

      // Looked at again, it is not run twice.
      await container.read(sceneStarterProvider).check();
      expect(fakes.opener.opened, hasLength(2));
    });

    test('not on a computer where it is not turned on', () async {
      await run(now: DateTime(2026, 12, 28, 9, 5), on: false);
      expect(fakes.opener.opened, isEmpty);
      expect(fakes.desktop.shown, isEmpty);
    });

    test('not when the scene was opened by hand a moment ago', () async {
      await run(now: DateTime(2026, 12, 28, 8, 58));
      await container.read(actionRunnerProvider).run(const RunScene(work));
      expect(fakes.opener.opened, hasLength(2));
      // Moments later, the time comes.
      clock = DateTime(2026, 12, 28, 9);
      await container.read(sceneStarterProvider).check();
      expect(fakes.opener.opened, hasLength(2));
      expect(fakes.desktop.shown, isEmpty);
    });

    test(
      'starts with Watson when its screen came while it was closed',
      () async {
        clock = DateTime(2026, 12, 28, 12);
        fakes = Fakes(apps: ['Paint'], now: () => clock)
          ..desktop.connected = const [
            Screen(id: 'DEL:41A2:12345', name: 'DELL U2723QE'),
          ];
        fakes.settings.write(
          const Settings(
            webOffer: false,
            scenes: [
              Scene(name: 'Desk', steps: ['Paint']),
            ],
            screenStarts: [
              ScreenStart(
                scene: 'Desk',
                screen: 'DEL:41A2:12345',
                name: 'DELL U2723QE',
              ),
            ],
            sceneStartsOn: true,
          ),
        );
        final record = StartRecord()
          ..onSince = DateTime(2026, 12, 28, 8)
          ..screens = {};
        container = ProviderContainer(
          overrides: [
            ...fakes.overrides,
            startRecordProvider.overrideWithValue(record),
          ],
        );
        addTearDown(container.dispose);
        await container.read(barControllerProvider.notifier).start();
        await pumpEventQueue();
        expect(fakes.opener.opened, [r'C:\apps\Paint.lnk']);
        expect(fakes.desktop.shown.single.body, 'DELL U2723QE was connected.');
        expect(record.screens, {'DEL:41A2:12345'});
      },
    );

    test('clicking its notification opens the bar on the scene', () async {
      await run(now: DateTime(2026, 12, 28, 9, 5));
      fakes.window.emit(const NotificationClicked('Work'));
      await pumpEventQueue();
      expect(fakes.window.shows, 1);
      final state = container.read(barControllerProvider);
      expect(state.query, 'Work');
      expect(state.results.first.title, 'Work');

      // One for a scene no longer there opens nothing.
      fakes.window.emit(const NotificationClicked('Gone'));
      await pumpEventQueue();
      expect(fakes.window.shows, 1);
    });
  });

  group('others give way to scenes', () {
    test('a snippet cannot take the keyword of a scene', () {
      const snippet = Snippet(name: 'A', keyword: 'mw', text: 'x');
      expect(
        snippet.problem(const [], reserved: {_work.keyword}),
        contains('already means'),
      );
    });

    test('a list cannot either', () {
      expect(
        const Keywords().problem(
          Keyword.notes,
          'mw',
          taken: const {'mw': 'the scene Morning work'},
        ),
        '“mw” is already the keyword for the scene Morning work.',
      );
    });
  });
}
