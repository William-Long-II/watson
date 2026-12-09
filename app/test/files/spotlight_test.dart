import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:watson/platform/macos/spotlight.dart';

void main() {
  group("Spotlight's queries", () {
    test('every word in the name, and the first at its start', () {
      expect(spotlightAsks(['annual', 'report'], 300), [
        ('kMDItemFSName == "*annual*"cd && kMDItemFSName == "*report*"cd', 300),
        ('kMDItemFSName == "annual*"cd && kMDItemFSName == "*report*"cd', 100),
      ]);
    });

    test('a kind of file, or folders alone', () {
      expect(
        spotlightAsks(['report'], 300, kinds: {'pdf', 'docx'}).first.$1,
        'kMDItemFSName == "*report*"cd && '
        '(kMDItemFSName == "*.pdf"c || kMDItemFSName == "*.docx"c)',
      );
      expect(
        spotlightAsks(['report'], 300, folders: true).first.$1,
        'kMDItemFSName == "*report*"cd && '
        'kMDItemContentType == "public.folder"',
      );
      // A kind alone has no first word to start with.
      expect(spotlightAsks([], 300, kinds: {'pdf'}), [
        ('(kMDItemFSName == "*.pdf"c)', 300),
      ]);
    });

    test('quotes, wildcards and escapes are taken out', () {
      expect(
        spotlightAsks([r'a"b*c\d'], 9).first.$1,
        'kMDItemFSName == "*abcd*"cd',
      );
      expect(spotlightAsks(['"*'], 9), isEmpty);
      expect(spotlightAsks([], 9), isEmpty);
    });
  });

  group("Spotlight's paths", () {
    const home = '/Users/sam';
    final folders = {'/Users/sam/Documents/Projects'};

    List<(String, String, bool)> read(List<String> paths) => [
      for (final file in readSpotlight(
        paths,
        home: home,
        isFolder: folders.contains,
      ))
        (file.folder, file.name, file.isFolder),
    ];

    test('are files and folders in the home folder', () {
      expect(
        read([
          '/Users/sam/Documents/report.pdf',
          '/Users/sam/Documents/Projects',
        ]),
        [
          ('/Users/sam/Documents', 'report.pdf', false),
          ('/Users/sam/Documents', 'Projects', true),
        ],
      );
    });

    test('less Library, hidden folders and what the walk leaves out', () {
      expect(
        read([
          '/Users/sam/Library/Caches/report.txt',
          '/Users/sam/.config/report.txt',
          '/Users/sam/code/node_modules/x/report.js',
          '/Users/sam/Documents/.report.txt',
          '/Users/sam/Documents/~report.tmp',
          '/Users/samantha/report.txt',
          '/Applications/Report.app',
          '/Users/sam/Documents/kept.txt',
          '/Users/sam/Library/Mobile Documents/com~apple~CloudDocs/a.txt',
        ]),
        [
          ('/Users/sam/Documents', 'kept.txt', false),
          (
            '/Users/sam/Library/Mobile Documents/com~apple~CloudDocs',
            'a.txt',
            false,
          ),
        ],
      );
      expect(spotlightKeeps('/Users/sam/Library/x.txt', home), isFalse);
      expect(spotlightKeeps('/Users/sam/x/.y', home), isFalse);
      expect(spotlightKeeps('/Users/sam/x/y', home), isTrue);
    });

    test('in a folder that is not hidden are not stat-ed', () {
      final asked = <String>[];
      readSpotlight(
        ['/Users/sam/.git/x', '/Users/sam/Library/y', '/Users/sam/z'],
        home: home,
        isFolder: (path) {
          asked.add(path);
          return false;
        },
      );
      expect(asked, ['/Users/sam/z']);
    });
  });

  group('SpotlightFinder', () {
    test('asks both queries in the home folder, and merges them', () async {
      final asked = <List<String>>[];
      final finder = SpotlightFinder(
        home: '/Users/sam',
        isFolder: (_) => false,
        run: (arguments, limit, keep) async {
          asked.add(arguments);
          return ['/Users/sam/a/report.pdf', '/Users/sam/b/report.txt'];
        },
      );
      final found = await finder.find(['report'], 300);
      expect([for (final f in found!) f.name], ['report.pdf', 'report.txt']);
      expect(asked, [
        ['-0', '-onlyin', '/Users/sam', 'kMDItemFSName == "*report*"cd'],
        ['-0', '-onlyin', '/Users/sam', 'kMDItemFSName == "report*"cd'],
      ]);
      expect(finder.name, 'Spotlight');
      expect(finder.reach, 'in your home folder');
    });

    test('nothing when mdfind fails, so the walk answers', () async {
      final finder = SpotlightFinder(
        home: '/Users/sam',
        run: (arguments, limit, keep) async =>
            arguments.last.contains('report*"') ? null : const [],
      );
      expect(await finder.find(['report'], 300), isNull);
    });

    test('nothing asked for nothing to look for', () async {
      final finder = SpotlightFinder(
        home: '/Users/sam',
        run: (arguments, limit, keep) => throw StateError('not to be asked'),
      );
      expect(await finder.find(['*'], 300), isEmpty);
    });
  });

  test('a home folder with a slash, or none, is no matter', () {
    expect(SpotlightFinder(home: '/Users/sam/').home, '/Users/sam');
    expect(SpotlightFinder(home: '').ready, isFalse);
  });

  group('mdfind, played by a shell', () {
    Future<List<String>?> shell(String script, {int limit = 9}) => runMdfind(
      ['-c', script],
      limit,
      (path) => !path.contains('skip'),
      command: '/bin/sh',
    );

    test('its paths, less those not kept, to the limit', () async {
      expect(await shell(r'printf "/a\0/skip\0/b\0/c\0"', limit: 2), [
        '/a',
        '/b',
      ]);
    });

    test('a name with a line break in it is one name', () async {
      expect(await shell(r'printf "/x/Icon\r\0/y\nz\0"'), [
        '/x/Icon\r',
        '/y\nz',
      ]);
    });

    test('nothing when it fails, even having printed', () async {
      expect(await shell(r'printf "/a\0"; exit 3'), isNull);
      expect(await shell('exit 0'), isEmpty);
    });

    test('what it had when it takes too long, or nothing', () async {
      expect(await shell(r'printf "/a\0"; sleep 5'), ['/a']);
      expect(await shell('sleep 5'), isNull);
    });
  }, skip: Platform.isWindows ? 'no /bin/sh' : null);

  test('mdfind runs, where there is one', () async {
    final found = await runMdfind(
      ['-0', '-onlyin', Directory.systemTemp.path, 'kMDItemFSName == "*"'],
      3,
      (_) => true,
    );
    if (Platform.isMacOS) {
      expect(found, isNotNull);
      expect(found!.length, lessThanOrEqualTo(3));
    } else {
      expect(found, isNull);
    }
  });
}
