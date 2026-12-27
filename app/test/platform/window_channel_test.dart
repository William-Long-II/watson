import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/platform/channel_platform.dart';
import 'package:watson/platform/macos/macos_platform.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/platform/windows/windows_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a window change is asked in the words each runner reads', () async {
    final asked = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('watson/window');
    messenger.setMockMethodCallHandler(channel, (call) async {
      asked.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    for (final change in WindowChange.values) {
      await ChannelWindowSwitcher().change(7, change);
    }
    // No window named: the one with the keyboard.
    await ChannelWindowSwitcher().change(null, WindowChange.leftHalf);

    // The runners match these names, so a rename here must be one there.
    expect([
      for (final call in asked) call.method,
    ], everyElement('changeWindow'));
    expect(
      [for (final call in asked) call.arguments],
      [
        {'window': 7, 'change': 'minimise'},
        {'window': 7, 'change': 'nextScreen'},
        {'window': 7, 'change': 'close'},
        {'window': 7, 'change': 'leftHalf'},
        {'window': 7, 'change': 'rightHalf'},
        {'window': 7, 'change': 'maximise'},
        {'window': 7, 'change': 'centre'},
        {'change': 'leftHalf'},
      ],
    );
  });

  test('what opens a step is read as one program or a list of them, and '
      'an app listed without a window is marked', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('watson/window');
    Object? answer;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'listWindows') {
        return [
          {'id': 1, 'title': 'Mail', 'program': 'App', 'path': '/M.app'},
          {
            'id': 2,
            'title': 'Notes',
            'program': 'App',
            'path': '/N.app',
            'isApp': true,
          },
        ];
      }
      return answer;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final switcher = ChannelWindowSwitcher();

    answer = r'C:\Windows\mspaint.exe';
    expect(await switcher.whatOpens('a.png'), [r'C:\Windows\mspaint.exe']);
    answer = ['/opt/google/chrome/google-chrome', 'google-chrome', ''];
    expect(await switcher.whatOpens('https://a.test'), [
      '/opt/google/chrome/google-chrome',
      'google-chrome',
    ]);
    answer = '';
    expect(await switcher.whatOpens('a.png'), isEmpty);
    answer = null;
    expect(await switcher.whatOpens('a.png'), isEmpty);
    expect(
      [for (final window in await switcher.windows()) window.isApp],
      [false, true],
    );
  });

  test('what a browser adds after a tab\'s title is left off', () {
    String title(String name) => ChannelWindowSwitcher.tabTitle(name);

    expect(title('Inbox - Memory usage - 21.0 MB'), 'Inbox');
    expect(title('Inbox - Memory usage - 1,204 MB'), 'Inbox');
    expect(title('Inbox'), 'Inbox');
    expect(title('Memory usage - a guide'), 'Memory usage - a guide');
  });

  group('the computer\'s settings', () {
    final asked = <MethodCall>[];
    Object? answer;
    setUp(() {
      asked.clear();
      answer = null;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('watson/window');
      messenger.setMockMethodCallHandler(channel, (call) async {
        asked.add(call);
        return answer;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    });
    List<(String, Object?)> calls() => [
      for (final call in asked) (call.method, call.arguments),
    ];

    test('are asked of the Windows runner in the words it reads', () async {
      final control = WindowsSystemControl();
      await control.setLevel(Level.volume, 40);
      await control.setLevel(Level.brightness, 70);
      await control.run(SystemCommand.mute);
      await control.run(SystemCommand.unmute);
      await control.run(SystemCommand.darkMode);
      await control.run(SystemCommand.lightMode);
      await control.useOutput('{0.0.0.00000000}.{abc}');
      answer = 35;
      expect(await control.level(Level.volume), 35);
      answer = null;
      expect(await control.level(Level.brightness), isNull);

      expect(calls(), [
        ('setVolume', 40),
        ('setBrightness', 70),
        ('setMuted', true),
        ('setMuted', false),
        ('setDark', true),
        ('setDark', false),
        ('useOutput', '{0.0.0.00000000}.{abc}'),
        ('getVolume', null),
        ('getBrightness', null),
      ]);
    });

    test(
      'the Mac runner is asked only the brightness and the output',
      () async {
        final control = MacSystemControl();
        answer = 64;
        expect(await control.level(Level.brightness), 64);
        await control.setLevel(Level.brightness, 20);
        await control.useOutput('73');

        expect(calls(), [
          ('getBrightness', null),
          ('setBrightness', 20),
          ('useOutput', '73'),
        ]);
      },
    );

    test('outputs come back as the runners list them; a level past the '
        'top is the top', () async {
      answer = [
        {'id': 'a', 'name': 'Speakers', 'inUse': true},
        {'id': 'b', 'name': 'Headphones', 'inUse': false},
        {'id': 'c'},
      ];
      final outputs = await WindowsSystemControl().outputs();
      expect(
        [for (final o in outputs) (o.id, o.name, o.inUse)],
        [('a', 'Speakers', true), ('b', 'Headphones', false)],
      );
      answer = 250;
      expect(await WindowsSystemControl().level(Level.volume), 100);
    });
  });
}
