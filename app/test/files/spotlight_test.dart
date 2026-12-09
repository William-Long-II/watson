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
        ]),
        [('/Users/sam/Documents', 'kept.txt', false)],
      );
    });
  });

  group('SpotlightFinder', () {
    test('asks both queries in the home folder, and merges them', () async {
      final asked = <List<String>>[];
      final finder = SpotlightFinder(
        home: '/Users/sam',
        isFolder: (_) => false,
        run: (arguments, limit) async {
          asked.add(arguments);
          return ['/Users/sam/a/report.pdf', '/Users/sam/b/report.txt'];
        },
      );
      final found = await finder.find(['report'], 300);
      expect([for (final f in found!) f.name], ['report.pdf', 'report.txt']);
      expect(asked, [
        ['-onlyin', '/Users/sam', 'kMDItemFSName == "*report*"cd'],
        ['-onlyin', '/Users/sam', 'kMDItemFSName == "report*"cd'],
      ]);
      expect(finder.name, 'Spotlight');
      expect(finder.reach, 'your home folder');
    });

    test('nothing when mdfind fails, so the walk answers', () async {
      final finder = SpotlightFinder(
        home: '/Users/sam',
        run: (arguments, limit) async =>
            arguments.last.contains('report*"') ? null : const [],
      );
      expect(await finder.find(['report'], 300), isNull);
    });

    test('nothing asked for nothing to look for', () async {
      final finder = SpotlightFinder(
        home: '/Users/sam',
        run: (arguments, limit) => throw StateError('not to be asked'),
      );
      expect(await finder.find(['*'], 300), isEmpty);
    });
  });

  test('mdfind runs, where there is one', () async {
    final found = await runMdfind([
      '-onlyin',
      Directory.systemTemp.path,
      'kMDItemFSName == "*"',
    ], 3);
    if (Platform.isMacOS) {
      expect(found, isNotNull);
      expect(found!.length, lessThanOrEqualTo(3));
    } else {
      expect(found, isNull);
    }
  });
}
