/// What is at a path a scene names.
enum PathKind { file, folder, missing }

/// The part of a screen a scene puts a window in.
enum ScenePart { left, right, full, centre }

/// Where a scene puts the window a step opens: a part of a screen.
class ScenePlace {
  const ScenePlace(this.part, {this.screen = 0});

  final ScenePart part;

  /// 0 for the OS's main screen; otherwise the screen's number, counted
  /// from 1 left to right as the screens are arranged. A screen that is
  /// not there means the main one.
  final int screen;

  static final _words = RegExp(
    r'^(left|right|full|centre|center)(?:\s+(?:(main)|screen\s+([1-9]\d?)))?$',
  );

  /// The place [text] names, such as `left` or `right screen 2`; null
  /// when it names none.
  static ScenePlace? parse(String text) {
    final match = _words.firstMatch(text.trim().toLowerCase());
    if (match == null) return null;
    final part = switch (match[1]) {
      'left' => ScenePart.left,
      'right' => ScenePart.right,
      'full' => ScenePart.full,
      _ => ScenePart.centre,
    };
    return ScenePlace(part, screen: int.tryParse(match[3] ?? '') ?? 0);
  }

  @override
  bool operator ==(Object other) =>
      other is ScenePlace && other.part == part && other.screen == screen;

  @override
  int get hashCode => Object.hash(part, screen);

  @override
  String toString() => screen == 0 ? part.name : '${part.name} screen $screen';
}

/// One thing a scene opens, and where its window goes, if anywhere.
sealed class SceneStep {
  const SceneStep({this.place});

  /// Where the window this step opens is put; null to leave it where
  /// it opens.
  final ScenePlace? place;

  static final _scheme = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.\-]+:\S');
  static final _drive = RegExp(r'^[a-zA-Z]:[\\/]');

  /// What [line] asks for: a web address or other link when it starts
  /// with a scheme such as `https:` or `mailto:`, a file or folder when
  /// it is a whole path, and otherwise an app by its name. A line that
  /// ends in ` @ ` and a place, as in `Mail @ left screen 2`, says
  /// where the window goes; ` @ ` followed by anything else is part of
  /// what the line opens.
  static SceneStep parse(String line) {
    var text = line.trim();
    ScenePlace? place;
    final at = text.lastIndexOf(' @ ');
    if (at > 0) {
      place = ScenePlace.parse(text.substring(at + 3));
      if (place != null) text = text.substring(0, at).trim();
    }
    if (_drive.hasMatch(text) ||
        text.startsWith(r'\\') ||
        text.startsWith('/')) {
      return OpenFile(text, place: place);
    }
    if (_scheme.hasMatch(text)) return OpenLink(text, place: place);
    return OpenApp(text, place: place);
  }
}

/// A web address, or any other link the OS knows how to open.
final class OpenLink extends SceneStep {
  const OpenLink(this.address, {super.place});
  final String address;
}

/// A file or folder, by its whole path.
final class OpenFile extends SceneStep {
  const OpenFile(this.path, {super.place});
  final String path;
}

/// An installed app, by the name the bar lists it under.
final class OpenApp extends SceneStep {
  const OpenApp(this.name, {super.place});
  final String name;
}

/// Several things opened together under one name: the apps, folders
/// and pages for a piece of work.
class Scene {
  const Scene({required this.name, required this.steps, this.keyword = ''});

  /// What it is found by in the bar.
  final String name;

  /// Optional short word that brings it straight to the top. Lower
  /// case, no spaces.
  final String keyword;

  /// What to open, in order, each as the user wrote it; see
  /// [SceneStep.parse].
  final List<String> steps;

  /// The lines of [text] that say something.
  static List<String> stepsFrom(String text) => [
    for (final line in text.split('\n'))
      if (line.trim().isNotEmpty) line.trim(),
  ];

  /// What is wrong with this scene, in words for the user; null when it
  /// can be used. [others] are the scenes it must not clash with and
  /// [reserved] the keywords that already mean something. [knowsApp]
  /// and [exists], when given, check that each step can be opened.
  String? problem(
    Iterable<Scene> others, {
    Set<String> reserved = const {},
    bool Function(String name)? knowsApp,
    bool Function(String path)? exists,
  }) {
    if (name.isEmpty) return 'Give it a name to find it by.';
    if (steps.isEmpty) return 'Give it something to open.';
    if (keyword.contains(RegExp(r'\s'))) {
      return 'A keyword cannot contain a space.';
    }
    if (reserved.contains(keyword)) {
      return '“$keyword” already means something in the bar.';
    }
    final lower = name.toLowerCase();
    if (others.any((other) => other.name.toLowerCase() == lower)) {
      return 'Another scene is already called “$name”.';
    }
    if (keyword.isNotEmpty && others.any((other) => other.keyword == keyword)) {
      return '“$keyword” is already the keyword for another scene.';
    }
    for (final step in steps) {
      switch (SceneStep.parse(step)) {
        case OpenApp(:final name):
          if (knowsApp != null && !knowsApp(name)) {
            return 'No app is called “$name”. Use its name as the bar '
                'lists it, a whole path, or an address.';
          }
        case OpenFile(:final path):
          if (exists != null && !exists(path)) {
            return 'There is nothing at $path.';
          }
        case OpenLink():
          break;
      }
    }
    return null;
  }

  Map<String, Object> toJson() => {
    'name': name,
    'keyword': keyword,
    'steps': steps,
  };

  /// Null when [json] is not a scene this version can use.
  static Scene? fromJson(Object? json) {
    if (json is! Map) return null;
    final name = json['name'];
    final keyword = json['keyword'];
    final steps = json['steps'];
    if (name is! String || steps is! List) return null;
    final scene = Scene(
      name: name,
      steps: stepsFrom(steps.whereType<String>().join('\n')),
      keyword: keyword is String ? keyword : '',
    );
    return scene.problem(const []) == null ? scene : null;
  }

  @override
  bool operator ==(Object other) =>
      other is Scene &&
      other.name == name &&
      other.keyword == keyword &&
      other.steps.length == steps.length &&
      [for (final (i, step) in steps.indexed) step == other.steps[i]]
          .every((same) => same);

  @override
  int get hashCode => Object.hash(name, keyword, Object.hashAll(steps));
}
