import 'dart:convert';

import '../scenes/scene.dart';
import '../web/web_search.dart';
import 'settings.dart';
import 'settings_file.dart';

/// What to attach to a bug report: the version, the system, the settings
/// and the problems Watson already shows, as one file the user can read
/// before sending it. Nothing is sent anywhere.
abstract final class Diagnostics {
  static const name = 'watson-diagnostics.json';

  /// The settings are those [SettingsFile] writes, less what is the
  /// user's own rather than Watson's: scripts (paths and commands), the
  /// apps never recorded from (which name their password managers), the
  /// text of each snippet, what each scene opens, of which only the
  /// kind is kept, and each web search's address, of which only the
  /// host is kept, with whether it takes words: a path, query string or
  /// user name can name a private page or carry a key. Quicklinks are
  /// web searches and go by the same rule.
  ///
  /// [problems] holds only what is wrong now, by what it is about.
  /// [fileFinder], when there is one in use, says how it is.
  static String write({
    required String version,
    required String os,
    required String osVersion,
    required String locale,
    required Settings settings,
    required Map<String, Object> problems,
    String? fileFinder,
  }) {
    final shared =
        jsonDecode(SettingsFile.write(settings)) as Map<String, Object?>
          ..remove('format')
          ..remove('version')
          ..remove('scripts')
          ..remove('unrecordedAdded')
          ..remove('unrecordedRemoved');
    shared['snippets'] = [
      for (final snippet in settings.snippets)
        {'name': snippet.name, 'keyword': snippet.keyword},
    ];
    shared['webSearches'] = [
      for (final search in settings.webSearches)
        {
          'keyword': search.keyword,
          'host': Uri.tryParse(search.url)?.host ?? '',
          'takesQuery': search.url.contains(WebSearch.placeholder),
        },
    ];
    shared['scenes'] = [
      for (final scene in settings.scenes)
        {
          'name': scene.name,
          'keyword': scene.keyword,
          'steps': [
            for (final step in scene.steps)
              switch (SceneStep.parse(step)) {
                OpenFile() => 'file',
                OpenLink() => 'link',
                OpenApp() => 'app',
              },
          ],
        },
    ];
    return const JsonEncoder.withIndent('  ').convert({
      'format': 'watson-diagnostics',
      'version': 1,
      'watson': version,
      'os': os,
      'osVersion': osVersion,
      'locale': locale,
      'problems': problems,
      'fileFinder': ?fileFinder,
      'settings': shared,
    });
  }
}
