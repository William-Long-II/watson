import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../platform/platform.dart';
import '../../scenes/scene.dart';
import '../../scenes/scene_start.dart';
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

const _notificationsOff =
    'macOS isn\'t letting Watson show notifications, so scenes that start '
    'by themselves won\'t say so.';

const _notificationSettings =
    'x-apple.systempreferences:com.apple.Notifications-Settings.extension';

/// What a scene's starts do, for its row: when it starts, whether it
/// may on this computer, and the last time it missed; null when it
/// has none.
String? _startWords(
  SceneStart? start,
  ScreenStart? screen, {
  required bool on,
  String? missed,
}) {
  final when = [
    if (start != null) 'at ${start.at}, ${start.dayWords}',
    if (screen != null) 'when ${screen.name} connects',
  ];
  if (when.isEmpty) return null;
  return [
    'Starts ${when.join(' and ')}${on ? '' : ' (not on this computer)'}',
    if (start != null && missed != null)
      'Missed $missed: the computer was asleep, locked or Watson was closed',
  ].join(' · ');
}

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
  final _time = TextEditingController();
  var _days = SceneStart.weekdays;

  /// The screen the scene starts with as it connects, by id and name.
  ({String id, String name})? _screen;
  String? _problem;

  /// The scene the form is changing; null when it is adding one.
  Scene? _editing;

  /// What each line typed so far will open.
  List<_Opens> _opens = const [];

  @override
  void initState() {
    super.initState();
    _steps.addListener(_look);
    _time.addListener(() => setState(() {}));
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
    _time.dispose();
    super.dispose();
  }

  void _fill(Scene? scene) {
    final start = scene == null ? null : _startOf(scene);
    final screen = scene == null ? null : _screenOf(scene);
    setState(() {
      _editing = scene;
      _problem = null;
      _days = start?.days ?? SceneStart.weekdays;
      _screen = screen == null ? null : (id: screen.screen, name: screen.name);
    });
    _keyword.text = scene?.keyword ?? '';
    _name.text = scene?.name ?? '';
    _steps.text = scene?.steps.join('\n') ?? '';
    _time.text = start?.at ?? '';
  }

  SceneStart? _startOf(Scene scene) {
    for (final start in ref.read(settingsProvider).sceneStarts) {
      if (start.belongsTo(scene.name)) return start;
    }
    return null;
  }

  ScreenStart? _screenOf(Scene scene) {
    for (final start in ref.read(settingsProvider).screenStarts) {
      if (start.belongsTo(scene.name)) return start;
    }
    return null;
  }

  /// Asks a Mac to let Watson say when a scene starts by itself, and
  /// looks again at whether it may.
  void _askToNotify() {
    unawaited(
      ref.read(desktopProvider).allowNotifications().then<void>((_) {
        if (mounted) ref.invalidate(notificationsAllowedProvider);
      }, onError: (Object _) {}),
    );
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
    final typed = _time.text.trim();
    final time = SceneStart.parseTime(typed);
    if (typed.isNotEmpty && time == null) {
      return setState(
        () => _problem = 'Write the time it starts as hh:mm, such as 09:00.',
      );
    }
    if (time != null && _days.isEmpty) {
      return setState(() => _problem = 'Choose a day for it to start on.');
    }
    final start = time == null
        ? null
        : SceneStart(
            scene: scene.name,
            hour: time.hour,
            minute: time.minute,
            days: _days,
          );
    final screen = switch (_screen) {
      (:final id, :final name) => ScreenStart(
        scene: scene.name,
        screen: id,
        name: name,
      ),
      null => null,
    };
    ref
        .read(settingsProvider.notifier)
        .setScenes(
          [
            // A changed scene keeps its place in the list.
            for (final other in scenes) other == editing ? scene : other,
            if (editing == null || !scenes.contains(editing)) scene,
          ],
          // Under an old name, a start goes as that scene is no longer
          // there.
          starts: [
            for (final other in settings.sceneStarts)
              if (!other.belongsTo(scene.name)) other,
            ?start,
          ],
          screens: [
            for (final other in settings.screenStarts)
              if (!other.belongsTo(scene.name)) other,
            ?screen,
          ],
        );
    if (start != null || screen != null) _askToNotify();
    _fill(null);
  }

  void _toggleDay(int day) => setState(
    () => _days = _days.contains(day)
        ? ({..._days}..remove(day))
        : {..._days, day},
  );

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
    final starts = ref.watch(settingsProvider.select((s) => s.sceneStarts));
    final screenStarts = ref.watch(
      settingsProvider.select((s) => s.screenStarts),
    );
    final startsOn = ref.watch(settingsProvider.select((s) => s.sceneStartsOn));
    final record = ref.read(startRecordProvider);
    final notifying = ref.watch(notificationsAllowedProvider).value ?? true;
    final editing = _editing;
    final anyKeyword = scenes.any((s) => s.keyword.isNotEmpty);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          title: 'Starting by themselves',
          children: [
            SettingsRow(
              title: 'Let scenes start by themselves on this computer',
              detail:
                  'A scene given a time below opens then on the days '
                  'chosen, and one given a screen opens as that screen is '
                  'connected. A notification says so.',
              remark:
                  'Off on each computer until it\'s turned on there, even '
                  'for starts that come from sync.',
              control: SettingsSwitch(
                label: 'Let scenes start by themselves on this computer',
                value: startsOn,
                onChanged: (on) {
                  ref.read(settingsProvider.notifier).setSceneStartsOn(on);
                  if (on) _askToNotify();
                },
              ),
            ),
            if (startsOn && !notifying)
              SettingsRow(
                title: 'Notifications are off',
                detail: _notificationsOff,
                control: SettingsButton(
                  label: 'Open Notifications',
                  onPressed: () =>
                      ref.read(openerProvider).open(_notificationSettings),
                ),
              ),
          ],
        ),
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
                remark: _startWords(
                  starts
                      .where((start) => start.belongsTo(scene.name))
                      .firstOrNull,
                  screenStarts
                      .where((start) => start.belongsTo(scene.name))
                      .firstOrNull,
                  on: startsOn,
                  missed: record.entry(scene.name)?.missedWords,
                ),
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
                const SizedBox(height: 10),
                _StartFields(
                  time: _time,
                  days: _days,
                  onDay: _toggleDay,
                  onSubmitted: _save,
                ),
                const SizedBox(height: 8),
                _ScreenFields(
                  chosen: _screen,
                  connected: [
                    for (final screen
                        in ref.watch(screensProvider).value ?? const <Screen>[])
                      if (!screen.builtIn) screen,
                  ],
                  onChoose: (screen) => setState(() => _screen = screen),
                ),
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
                                'goes. The keyword, the time and the screen are optional.',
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

/// The time a scene starts by itself, and the days it does.
class _StartFields extends StatelessWidget {
  const _StartFields({
    required this.time,
    required this.days,
    required this.onDay,
    required this.onSubmitted,
  });

  final TextEditingController time;
  final Set<int> days;
  final ValueChanged<int> onDay;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final timed = time.text.trim().isNotEmpty;
    return Wrap(
      spacing: 4,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          'Start by itself at',
          style: TextStyle(fontSize: 12, color: palette.text),
        ),
        const SizedBox(width: 4),
        SizedBox(
          width: 72,
          child: Semantics(
            label: 'Time it starts by itself',
            child: SettingsInput(
              controller: time,
              hint: 'hh:mm',
              mono: true,
              onSubmitted: onSubmitted,
            ),
          ),
        ),
        if (timed) ...[
          const SizedBox(width: 6),
          for (var day = 1; day <= 7; day++)
            _DayToggle(
              day: day,
              on: days.contains(day),
              onPressed: () => onDay(day),
            ),
        ],
      ],
    );
  }
}

/// One day a scene may start on, by its first letter.
class _DayToggle extends StatelessWidget {
  const _DayToggle({
    required this.day,
    required this.on,
    required this.onPressed,
  });

  final int day;
  final bool on;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final name = SceneStart.dayName(day);
    return Pressable(
      label: name,
      toggled: on,
      onPressed: onPressed,
      builder: (context, hovered, focused) => Container(
        width: 26,
        height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? palette.accent : palette.ink(hovered ? 0x24 : 0x14),
          shape: BoxShape.circle,
          border: focusRing(palette, focused),
        ),
        child: ExcludeSemantics(
          child: Text(
            name.substring(0, 2),
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: on ? Colors.white : palette.dim,
            ),
          ),
        ),
      ),
    );
  }
}

/// The screen a scene starts with as it is connected: one of those
/// connected now, or the one chosen before though it is not.
class _ScreenFields extends StatelessWidget {
  const _ScreenFields({
    required this.chosen,
    required this.connected,
    required this.onChoose,
  });

  final ({String id, String name})? chosen;
  final List<Screen> connected;
  final ValueChanged<({String id, String name})?> onChoose;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final chosen = this.chosen;
    final away =
        chosen != null && !connected.any((screen) => screen.id == chosen.id);
    final names = Screen.namesOf(connected);
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          'Start by itself when this screen connects',
          style: TextStyle(fontSize: 12, color: palette.text),
        ),
        const SizedBox(width: 2),
        for (final screen in connected)
          _ScreenChip(
            label: names[screen.id]!,
            on: chosen?.id == screen.id,
            onPressed: () => onChoose(
              chosen?.id == screen.id
                  ? null
                  : (id: screen.id, name: names[screen.id]!),
            ),
          ),
        if (away)
          _ScreenChip(
            label: '${chosen.name} (not connected)',
            on: true,
            onPressed: () => onChoose(null),
          ),
        if (connected.isEmpty && !away)
          Text(
            'Connect a screen to choose it; the laptop\'s own isn\'t offered.',
            style: TextStyle(fontSize: 11.5, color: palette.dim),
          ),
      ],
    );
  }
}

/// A screen that may be chosen, shaded while it is.
class _ScreenChip extends StatelessWidget {
  const _ScreenChip({
    required this.label,
    required this.on,
    required this.onPressed,
  });

  final String label;
  final bool on;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    return Pressable(
      label: label,
      toggled: on,
      onPressed: onPressed,
      builder: (context, hovered, focused) => Container(
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? palette.accent : palette.ink(hovered ? 0x24 : 0x14),
          borderRadius: BorderRadius.circular(13),
          border: focusRing(palette, focused),
        ),
        child: ExcludeSemantics(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: on ? Colors.white : palette.dim,
            ),
          ),
        ),
      ),
    );
  }
}
