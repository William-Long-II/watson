import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../scenes/scene.dart';
import '../../state/providers.dart';
import '../../state/settings.dart';
import '../theme.dart';
import 'controls.dart';

/// Whether windows may be on Wayland, where Watson sees and moves only
/// those of apps running through XWayland; tests set it to see either.
@visibleForTesting
bool scenesOnWayland =
    Platform.isLinux &&
    (Platform.environment['WAYLAND_DISPLAY'] ?? '').isNotEmpty;

const _accessibility =
    'Watson can\'t move windows until it\'s allowed under Accessibility in '
    'System Settings, Privacy & Security, so for now they open where macOS '
    'puts them.';

const _wayland =
    'Apps running natively on Wayland can\'t be moved, so their windows '
    'open where your desktop puts them.';

/// Where [place] puts a window, in words.
String placeWords(ScenePlace place) {
  final part = switch (place.part) {
    ScenePart.left => 'left half',
    ScenePart.right => 'right half',
    ScenePart.full => 'filling',
    ScenePart.centre => 'centred',
  };
  return place.screen == 0
      ? '$part, main screen'
      : '$part, screen ${place.screen}';
}

/// The scenes, and a form that adds one or changes one.
class ScenesPage extends ConsumerStatefulWidget {
  const ScenesPage({super.key});

  @override
  ConsumerState<ScenesPage> createState() => _ScenesPageState();
}

class _ScenesPageState extends ConsumerState<ScenesPage> {
  final _keyword = TextEditingController();
  final _name = TextEditingController();
  final _steps = TextEditingController();
  String? _problem;

  /// The scene the form is changing; null when it is adding one.
  Scene? _editing;

  /// What each line typed so far will open.
  List<_Opens> _opens = const [];

  @override
  void initState() {
    super.initState();
    _steps.addListener(_look);
  }

  void _look() {
    final steps = [
      for (final line in Scene.stepsFrom(_steps.text)) SceneStep.parse(line),
    ];
    setState(() => _opens = [for (final step in steps) _opensOf(step)]);
  }

  /// What [step] will open, and where its window goes if it says.
  _Opens _opensOf(SceneStep step) {
    final opens = switch (step) {
      OpenApp(:final name) => switch (ref.read(appsSourceProvider).find(name)) {
        final app? => _Opens(Icons.apps_rounded, app.name, 'app'),
        null => _Opens.nothing('No app is called “$name”'),
      },
      OpenFile(:final path) => switch (ref.read(pathKindProvider)(path)) {
        PathKind.folder => _Opens(Icons.folder_outlined, path, 'folder'),
        PathKind.file => _Opens(Icons.insert_drive_file_outlined, path, 'file'),
        PathKind.missing => _Opens.nothing('There is nothing at $path'),
      },
      OpenLink(:final address) => _Opens(
        Icons.public_rounded,
        address,
        address.toLowerCase().startsWith('http') ? 'web page' : 'link',
      ),
    };
    return switch ((step.place, opens.kind)) {
      (final place?, final kind?) => _Opens(
        opens.icon,
        opens.what,
        '$kind · ${placeWords(place)}',
        placed: true,
      ),
      _ => opens,
    };
  }

  @override
  void dispose() {
    _keyword.dispose();
    _name.dispose();
    _steps.dispose();
    super.dispose();
  }

  void _fill(Scene? scene) {
    setState(() {
      _editing = scene;
      _problem = null;
    });
    _keyword.text = scene?.keyword ?? '';
    _name.text = scene?.name ?? '';
    _steps.text = scene?.steps.join('\n') ?? '';
  }

  void _save() {
    final settings = ref.read(settingsProvider);
    final scenes = settings.scenes;
    final scene = Scene(
      keyword: _keyword.text.trim().toLowerCase(),
      name: _name.text.trim(),
      steps: Scene.stepsFrom(_steps.text),
    );
    final editing = _editing;
    final problem = scene.problem(
      [
        for (final other in scenes)
          if (other != editing) other,
      ],
      reserved: {
        ...settings.keywords.all,
        for (final snippet in settings.snippets)
          if (snippet.keyword.isNotEmpty) snippet.keyword,
        for (final script in settings.scripts) script.keyword,
        // A quicklink answers to its keyword alone, as a scene does.
        for (final search in settings.webSearches)
          if (!search.takesWords) search.keyword,
      },
      knowsApp: (name) => ref.read(appsSourceProvider).find(name) != null,
      exists: (path) => ref.read(pathKindProvider)(path) != PathKind.missing,
    );
    if (problem != null) return setState(() => _problem = problem);
    ref.read(settingsProvider.notifier).setScenes([
      // A changed scene keeps its place in the list.
      for (final other in scenes) other == editing ? scene : other,
      if (editing == null || !scenes.contains(editing)) scene,
    ]);
    _fill(null);
  }

  void _remove(Scene scene) {
    final scenes = ref.read(settingsProvider).scenes;
    ref.read(settingsProvider.notifier).setScenes([
      for (final other in scenes)
        if (other != scene) other,
    ]);
    if (_editing == scene) _fill(null);
  }

  /// Why windows will not go where the lines say, when some say.
  String? _why({required bool placed}) {
    if (!placed) return null;
    if (ref.watch(mayPlaceWindowsProvider).value == false) {
      return _accessibility;
    }
    return scenesOnWayland ? _wayland : null;
  }

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final scenes = ref.watch(settingsProvider.select((s) => s.scenes));
    final editing = _editing;
    final anyKeyword = scenes.any((s) => s.keyword.isNotEmpty);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          title: 'Scenes',
          children: [
            if (scenes.isEmpty)
              const SettingsRow(
                title: 'No scenes',
                detail:
                    'Add one below: the apps, folders and pages you open '
                    'together for a piece of work.',
              ),
            for (final scene in scenes)
              SettingsRow(
                key: ValueKey('scene-${scene.name}'),
                title: scene.name,
                detail: scene.steps.join(', '),
                // Names line up once any scene has a keyword.
                leading: scene.keyword.isNotEmpty
                    ? KeyCap(scene.keyword)
                    : (anyKeyword ? const SizedBox.shrink() : null),
                control: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RowButton(
                      label: 'Change ${scene.name}',
                      icon: Icons.edit_outlined,
                      onPressed: () => _fill(scene),
                    ),
                    const SizedBox(width: 2),
                    RowButton(
                      label: 'Remove ${scene.name}',
                      icon: Icons.close_rounded,
                      onPressed: () => _remove(scene),
                    ),
                  ],
                ),
              ),
          ],
        ),
        SettingsGroup(
          title: editing == null ? 'Add a scene' : 'Change “${editing.name}”',
          padding: const EdgeInsets.all(14),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    SizedBox(
                      width: 96,
                      child: SettingsInput(
                        controller: _keyword,
                        hint: 'Keyword',
                        mono: true,
                        onSubmitted: _save,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SettingsInput(
                        controller: _name,
                        hint: 'Name',
                        onSubmitted: _save,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SettingsInput(
                  controller: _steps,
                  hint: 'What to open, one on each line',
                  lines: 5,
                ),
                if (_opens.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    'This will open',
                    style: TextStyle(fontSize: 11.5, color: palette.dim),
                  ),
                  const SizedBox(height: 2),
                  for (final (index, opens) in _opens.indexed)
                    _OpensLine(opens, key: ValueKey('opens-$index')),
                  if (_why(placed: _opens.any((opens) => opens.placed))
                      case final why?) ...[
                    const SizedBox(height: 6),
                    Text(
                      why,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.4,
                        color: palette.dim,
                      ),
                    ),
                  ],
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _problem ??
                            'Each line is the name of an app, the whole path '
                                'of a file or folder, or a web address. End a '
                                'line with @ left, right, full or centre, and '
                                'screen 2 if you like, to say where its window '
                                'goes. The keyword is optional.',
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.4,
                          color: _problem == null
                              ? palette.dim
                              : palette.warnText,
                        ),
                      ),
                    ),
                    if (editing != null) ...[
                      const SizedBox(width: 8),
                      SettingsButton(
                        label: 'Cancel',
                        onPressed: () => _fill(null),
                      ),
                    ],
                    const SizedBox(width: 8),
                    SettingsButton(
                      label: editing == null ? 'Add' : 'Save',
                      onPressed: _save,
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

/// What one line of a scene will open, or why it will open nothing.
class _Opens {
  const _Opens(this.icon, this.what, this.kind, {this.placed = false})
    : found = true;
  const _Opens.nothing(this.what)
    : icon = Icons.error_outline_rounded,
      kind = null,
      found = false,
      placed = false;

  final IconData icon;

  /// The app, path or address; or what is wrong.
  final String what;

  /// "app", "folder" and so on.
  final String? kind;
  final bool found;

  /// Whether the line says where its window goes.
  final bool placed;
}

class _OpensLine extends StatelessWidget {
  const _OpensLine(this.opens, {super.key});

  final _Opens opens;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final color = opens.found ? palette.text : palette.warnText;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Icon(
            opens.icon,
            size: 14,
            color: opens.found ? palette.dim : palette.warnText,
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              opens.what,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: color),
            ),
          ),
          if (opens.kind case final kind?) ...[
            const SizedBox(width: 7),
            Text(kind, style: TextStyle(fontSize: 11.5, color: palette.dim)),
          ],
        ],
      ),
    );
  }
}
