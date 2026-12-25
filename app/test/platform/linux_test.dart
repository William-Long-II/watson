import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:watson/platform/linux/linux_platform.dart';
import 'package:watson/platform/linux/linux_update.dart';
import 'package:watson/platform/platform.dart';

void main() {
  test('a path shown in its folder is one item to dbus-send, comma or '
      'not', () {
    expect(
      LinuxOpener.revealAddress('/home/sam/Bills, 2026/gas bill.pdf'),
      'file:///home/sam/Bills%2C%202026/gas%20bill.pdf',
    );
  });

  test('a hotkey is X11 modifier bits and the keysym of its key', () {
    expect(linuxHotkeyCodes(Hotkey.altSpace), (modifiers: 0x08, key: 0x20));
    expect(linuxHotkeyCodes(const Hotkey(ctrl: true, shift: true, key: 'K')), (
      modifiers: 0x05,
      key: 0x6B,
    ));
    expect(linuxHotkeyCodes(const Hotkey(ctrl: true, key: '7')).key, 0x37);
    expect(linuxHotkeyCodes(const Hotkey(ctrl: true, key: 'F1')).key, 0xFFBE);
    expect(linuxHotkeyCodes(const Hotkey(ctrl: true, key: 'F12')).key, 0xFFC9);
  });

  test('data is kept where the desktop says, or under the home folder', () {
    expect(
      linuxDataDirectory({'HOME': '/home/me'}).path,
      '/home/me/.local/share/watson',
    );
    expect(
      linuxDataDirectory({'HOME': '/home/me', 'XDG_DATA_HOME': '/d'}).path,
      '/d/watson',
    );
  });

  group('parseDesktopEntry', () {
    const files = '''
# A comment
[Desktop Entry]
Type=Application
Name=Files
Name[de]=Dateien
Exec=nautilus --new-window %U
Icon=org.gnome.Nautilus

[Desktop Action new-window]
Name=New Window
Exec=nautilus --new-window
''';

    test('reads the name of an app, not of its actions', () {
      final entry = parseDesktopEntry(files)!;
      expect(entry.name, 'Files');
      expect(entry.listed, isTrue);
    });

    test('what is not an app that can be started is nothing', () {
      expect(parseDesktopEntry('[Desktop Entry]\nType=Link\nName=A'), isNull);
      expect(
        parseDesktopEntry('[Desktop Entry]\nType=Application\nName=A'),
        isNull,
      );
      expect(parseDesktopEntry('Name=A\nExec=a\nType=Application'), isNull);
      expect(parseDesktopEntry(''), isNull);
    });

    test('an entry that menus leave out is not listed', () {
      for (final line in ['NoDisplay=true', 'Hidden=true']) {
        expect(
          parseDesktopEntry('$files\n'.replaceFirst('Icon', '$line\nIcon'))
              ?.listed,
          isFalse,
          reason: line,
        );
      }
    });

    test('an entry for other desktops only is not listed', () {
      String withLine(String line) => files.replaceFirst('Icon', '$line\nIcon');
      final only = withLine('OnlyShowIn=KDE;XFCE;');
      expect(parseDesktopEntry(only, desktops: {'GNOME'})!.listed, isFalse);
      expect(parseDesktopEntry(only, desktops: {'KDE'})!.listed, isTrue);
      final not = withLine('NotShowIn=GNOME;');
      expect(parseDesktopEntry(not, desktops: {'GNOME'})!.listed, isFalse);
      expect(parseDesktopEntry(not, desktops: {'KDE'})!.listed, isTrue);
    });
  });

  test('apps are looked for in the user\'s folder first, each once', () {
    expect(
      linuxAppFolders({
        'HOME': '/home/me',
        'XDG_DATA_DIRS': '/usr/share/:/var/lib/flatpak/exports/share',
      }),
      [
        '/home/me/.local/share/applications',
        '/usr/share/applications',
        '/var/lib/flatpak/exports/share/applications',
        '/home/me/.local/share/flatpak/exports/share/applications',
        '/var/lib/snapd/desktop/applications',
      ],
    );
    expect(
      linuxAppFolders({'HOME': '/home/me'}),
      contains('/usr/share/applications'),
    );
  });

  test('user-dirs.dirs gives the folders by kind', () {
    const text = '''
# written by xdg-user-dirs-update
XDG_DESKTOP_DIR="\$HOME/Schreibtisch"
XDG_DOWNLOAD_DIR="/data/Downloads/"
XDG_TEMPLATES_DIR="\$HOME/"
''';
    expect(parseUserDirs(text, '/home/me'), {
      'DESKTOP': '/home/me/Schreibtisch',
      'DOWNLOAD': '/data/Downloads',
      'TEMPLATES': '/home/me',
    });
  });

  group('with folders on disk', () {
    late Directory temp;
    String at(String name) => '${temp.path}/$name';

    setUp(() => temp = Directory.systemTemp.createTempSync('watson_linux'));
    tearDown(() => temp.deleteSync(recursive: true));

    void desktopFile(String path, String body) {
      File(at(path))
        ..createSync(recursive: true)
        ..writeAsStringSync('[Desktop Entry]\nType=Application\n$body\n');
    }

    test(
      'the catalog lists apps, the user\'s copy standing for the system\'s',
      // XDG_DATA_DIRS is a list with colons between, and a Windows path
      // has one after its drive: "C:\x" is read as "C" and "\x", which
      // is found only when the tests happen to run on drive C.
      skip: !Platform.isLinux,
      () async {
        desktopFile('sys/applications/files.desktop', 'Name=Files\nExec=f');
        desktopFile('sys/applications/kde/tool.desktop', 'Name=Tool\nExec=t');
        desktopFile('sys/applications/gone.desktop', 'Name=Gone\nExec=g');
        desktopFile(
          'sys/applications/quiet.desktop',
          'Name=Quiet\nExec=q\nNoDisplay=true',
        );
        desktopFile('own/applications/files.desktop', 'Name=My Files\nExec=m');
        desktopFile(
          'own/applications/gone.desktop',
          'Name=Gone\nExec=g\nHidden=true',
        );
        File(at('sys/applications/readme.txt')).writeAsStringSync('no');

        final apps = await LinuxAppCatalog(
          environment: {
            'HOME': at('home'),
            'XDG_DATA_HOME': at('own'),
            'XDG_DATA_DIRS': at('sys'),
          },
        ).scan();

        expect({for (final app in apps) app.name}, {'My Files', 'Tool'});
        final files = apps.firstWhere((app) => app.name == 'My Files');
        expect(files.path, endsWith('files.desktop'));
        expect(files.path, contains('own'));
      },
    );

    test('the usual folders are the ones that are there', () {
      Directory(at('home/Documents')).createSync(recursive: true);
      Directory(at('home/Laden')).createSync();
      File(at('home/.config/user-dirs.dirs'))
        ..createSync(recursive: true)
        ..writeAsStringSync(
          'XDG_DOWNLOAD_DIR="\$HOME/Laden"\nXDG_DESKTOP_DIR="\$HOME/"\n',
        );

      final folders = linuxUserFolders({'HOME': at('home')});

      expect(folders.home, at('home'));
      expect(folders.usual, [at('home/Documents'), at('home/Laden')]);
    });

    test('start at sign-in is a file that names this copy', () async {
      final env = {'HOME': at('home')};
      final launch = LinuxSignInLaunch(
        environment: env,
        executable: '/opt/watson/watson',
      );
      expect(await launch.isEnabled(), isFalse);

      await launch.setEnabled(true);
      expect(await launch.isEnabled(), isTrue);
      final file = File(at('home/.config/autostart/watson.desktop'));
      expect(file.readAsStringSync(), contains('Exec="/opt/watson/watson"'));

      // A copy somewhere else does not count that one as its own.
      final moved = LinuxSignInLaunch(
        environment: env,
        executable: '/home/me/watson/watson',
      );
      expect(await moved.isEnabled(), isFalse);

      await launch.setEnabled(false);
      expect(file.existsSync(), isFalse);
      expect(await launch.isEnabled(), isFalse);
    });

    test('a copy with "packaged" beside it came from a package', () {
      File(at('opt/watson')).createSync(recursive: true);
      expect(linuxPackaged(executable: at('opt/watson')), isFalse);

      File(at('opt/packaged')).writeAsStringSync('deb\n');
      expect(linuxPackaged(executable: at('opt/watson')), isTrue);
    });

    test(
      'an update says so when Watson is not in a folder of its own',
      () async {
        File(at('bin/watson')).createSync(recursive: true);
        await expectLater(
          LinuxUpdateInstaller(
            executable: at('bin/watson'),
            appPid: 1,
          ).install(at('none.tar.gz')),
          throwsA(
            isA<UpdateFailure>().having(
              (f) => f.message,
              'message',
              contains('nothing to replace'),
            ),
          ),
        );
      },
    );

    group('on Linux', skip: !Platform.isLinux, () {
      late String bundle;

      /// A Watson folder that only says which version it is.
      void makeBundle(String at, String version) {
        Directory('$at/data/flutter_assets').createSync(recursive: true);
        Directory('$at/lib').createSync();
        File('$at/watson').writeAsStringSync('');
        File('$at/version').writeAsStringSync(version);
      }

      String installed() => File('$bundle/version').readAsStringSync();

      setUp(() {
        // Named as a user might rename it; the name is kept.
        bundle = at('apps/My Watson');
        makeBundle(bundle, 'old');
      });

      test('replaces the folder once Watson has closed', () async {
        makeBundle(at('made/watson'), 'new');
        final packed = await Process.run('tar', [
          '-czf',
          at('new.tar.gz'),
          '-C',
          at('made'),
          'watson',
        ]);
        expect(packed.exitCode, 0);
        // Long enough that a slow machine is still unpacking, and not
        // yet replacing, when the folder is looked at below.
        final running = await Process.start('/bin/sleep', ['6']);

        await LinuxUpdateInstaller(
          executable: '$bundle/watson',
          appPid: running.pid,
          reopen: false,
        ).install(at('new.tar.gz'));

        // Not while it runs.
        await Future<void>.delayed(const Duration(milliseconds: 700));
        expect(installed(), 'old');

        final beside = Directory(at('apps'));
        bool done() =>
            File('$bundle/version').existsSync() &&
            installed() == 'new' &&
            beside.listSync().length == 1;
        for (var i = 0; i < 150 && !done(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        expect(installed(), 'new');
        expect(beside.listSync().length, 1, reason: 'nothing is left beside');
      });

      test('leaves the folder alone when the download is not Watson', () async {
        File(at('bad.tar.gz')).writeAsStringSync('no');

        await expectLater(
          LinuxUpdateInstaller(
            executable: '$bundle/watson',
            appPid: 1,
            reopen: false,
          ).install(at('bad.tar.gz')),
          throwsA(isA<UpdateFailure>()),
        );

        expect(installed(), 'old');
        expect(Directory(at('apps')).listSync().length, 1);
      });
    });
  });

  group('the computer\'s settings', () {
    final ran = <String>[];
    final said = <String, String>{};
    final numbers = <String, String?>{};
    final control = LinuxSystemControl(
      runProgram: (program, arguments, {environment}) async {
        final line = [program, ...arguments].join(' ');
        ran.add(line);
        numbers[line] = environment?['LC_NUMERIC'];
        final answer = said[line];
        return ProcessResult(0, answer == null ? 1 : 0, answer ?? '', '');
      },
    );
    setUp(() {
      ran.clear();
      said.clear();
      numbers.clear();
    });

    test('pactl writes numbers with a dot whatever the language', () async {
      said['pactl get-default-sink'] = 'sink\n';
      await control.outputs();
      await control.level(Level.volume);
      await control.level(Level.brightness);

      expect(numbers.keys.where((line) => line.startsWith('pactl')), [
        'pactl -f json list sinks',
        'pactl get-sink-volume @DEFAULT_SINK@',
      ]);
      expect(numbers['pactl -f json list sinks'], 'C');
      expect(numbers['pactl get-sink-volume @DEFAULT_SINK@'], 'C');
      expect(numbers['brightnessctl -m -c backlight'], isNull);
    });

    test('the volume is read from pactl and set with the sound on', () async {
      said['pactl get-sink-volume @DEFAULT_SINK@'] =
          'Volume: front-left: 32768 /  50% / -18.06 dB,   '
          'front-right: 32768 /  50% / -18.06 dB\n        balance 0.00\n';
      expect(await control.level(Level.volume), 50);

      said['pactl set-sink-volume @DEFAULT_SINK@ 60%'] = '';
      await control.setLevel(Level.volume, 60);
      expect(ran.skip(1), [
        'pactl set-sink-volume @DEFAULT_SINK@ 60%',
        'pactl set-sink-mute @DEFAULT_SINK@ 0',
      ]);
    });

    test('the brightness is brightnessctl\'s; none known without it', () async {
      expect(await control.level(Level.brightness), isNull);
      said['brightnessctl -m -c backlight'] =
          'intel_backlight,backlight,400,40%,1000\n';
      expect(await control.level(Level.brightness), 40);
      await control.setLevel(Level.brightness, 75);
      expect(ran.last, 'brightnessctl -q -c backlight set 75%');
    });

    test('dark mode is GNOME\'s colour scheme', () async {
      await control.run(SystemCommand.darkMode);
      await control.run(SystemCommand.lightMode);
      expect(ran, [
        'gsettings set org.gnome.desktop.interface color-scheme prefer-dark',
        'gsettings set org.gnome.desktop.interface color-scheme default',
      ]);
    });

    test('outputs are the sinks pactl lists, by their descriptions', () async {
      said['pactl -f json list sinks'] = '''
[{"index":51,"state":"RUNNING","name":"alsa_output.pci.analog-stereo",
  "description":"Built-in Audio Analog Stereo"},
 {"index":63,"state":"SUSPENDED","name":"bluez_output.AC_80.1",
  "description":" "},
 {"index":70}]''';
      said['pactl get-default-sink'] = 'bluez_output.AC_80.1\n';
      final outputs = await control.outputs();
      expect(
        [for (final o in outputs) (o.id, o.name, o.inUse)],
        [
          (
            'alsa_output.pci.analog-stereo',
            'Built-in Audio Analog Stereo',
            false,
          ),
          ('bluez_output.AC_80.1', 'bluez_output.AC_80.1', true),
        ],
      );

      await control.useOutput('alsa_output.pci.analog-stereo');
      expect(ran.last, 'pactl set-default-sink alsa_output.pci.analog-stereo');
    });

    test(
      'no outputs where pactl is missing or says what is not JSON',
      () async {
        expect(await control.outputs(), isEmpty);
        expect(linuxSoundOutputs('Sink #51'), isEmpty);
      },
    );
  });
}
