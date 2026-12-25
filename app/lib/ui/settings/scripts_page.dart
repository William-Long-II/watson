import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../scenes/scene.dart';
import '../../scripts/script_command.dart';
import '../../state/providers.dart';
import '../../state/settings.dart';
import '../theme.dart';
import 'controls.dart';

/// The page in Watson's repository of scripts to start from, and how to
/// add them.
const exampleScriptsPage =
    'https://github.com/William-Long-II/watson/tree/main/examples/scripts';

/// The script commands, and a form that adds one or changes one.
class ScriptsPage extends ConsumerStatefulWidget {
  const ScriptsPage({super.key});

  @override
  ConsumerState<ScriptsPage> createState() => _ScriptsPageState();
}

class _ScriptsPageState extends ConsumerState<ScriptsPage> {
  final _keyword = TextEditingController();
  final _name = TextEditingController();
  final _script = TextEditingController();
  final _interpreter = TextEditingController();
  final _icon = TextEditingController();
  bool _onEnter = false;
  String? _problem;

  /// The command the form is changing; null when it is adding one.
  ScriptCommand? _editing;

  @override
  void initState() {
    super.initState();
    for (final field in [_keyword, _script, _interpreter]) {
      field.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _keyword.dispose();
    _name.dispose();
    _script.dispose();
    _interpreter.dispose();
    _icon.dispose();
    super.dispose();
  }

  void _fill(ScriptCommand? command) {
    setState(() {
      _editing = command;
      _onEnter = command?.onEnter ?? false;
      _problem = null;
    });
    _keyword.text = command?.keyword ?? '';
    _name.text = command?.name ?? '';
    _script.text = command?.script ?? '';
    _interpreter.text = command?.interpreter ?? '';
    _icon.text = command?.icon ?? '';
  }

  /// The path as the file system wants it: a copied path often comes
  /// in quotes.
  String get _path => _unquoted(_script.text);

  static String _unquoted(String typed) {
    final text = typed.trim();
    return text.length > 1 && text.startsWith('"') && text.endsWith('"')
        ? text.substring(1, text.length - 1)
        : text;
  }

  bool _isFile(String path) =>
      ref.read(pathKindProvider)(path) == PathKind.file;

  void _save() {
    final settings = ref.read(settingsProvider);
    final scripts = settings.scripts;
    final command = ScriptCommand(
      keyword: _keyword.text.trim().toLowerCase(),
      name: _name.text.trim(),
      script: _path,
      interpreter: _interpreter.text.trim(),
      icon: _unquoted(_icon.text),
      onEnter: _onEnter,
    );
    final editing = _editing;
    final problem = command.problem(
      [
        for (final other in scripts)
          if (other != editing) other,
      ],
      reserved: {
        ...settings.keywords.all,
        for (final snippet in settings.snippets)
          if (snippet.keyword.isNotEmpty) snippet.keyword,
        for (final scene in settings.scenes)
          if (scene.keyword.isNotEmpty) scene.keyword,
        for (final search in settings.webSearches) search.keyword,
      },
      exists: _isFile,
      found: (path) => ref.read(pathKindProvider)(path) != PathKind.missing,
      home: ref.read(userFoldersProvider).home,
    );
    if (problem != null) return setState(() => _problem = problem);
    ref.read(settingsProvider.notifier).setScripts([
      // A changed command keeps its place in the list.
      for (final other in scripts) other == editing ? command : other,
      if (editing == null || !scripts.contains(editing)) command,
    ]);
    _fill(null);
  }

  void _remove(ScriptCommand command) {
    final scripts = ref.read(settingsProvider).scripts;
    ref.read(settingsProvider.notifier).setScripts([
      for (final other in scripts)
        if (other != command) other,
    ]);
    if (_editing == command) _fill(null);
  }

  /// What typing the keyword will start, or why it will start nothing.
  ({String text, bool found})? get _runs {
    final path = _path;
    if (path.isEmpty) return null;
    if (!_isFile(path)) {
      return (text: 'There is no file at $path', found: false);
    }
    final (:program, :arguments) = invocationFor(path, _interpreter.text);
    final keyword = _keyword.text.trim().toLowerCase();
    return (
      text: [
        program,
        ...arguments,
        '“what is typed after ${keyword.isEmpty ? 'the keyword' : keyword}”',
      ].join(' '),
      found: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final scripts = ref.watch(settingsProvider.select((s) => s.scripts));
    final editing = _editing;
    final runs = _runs;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          title: 'Scripts',
          children: [
            if (scripts.isEmpty)
              const SettingsRow(
                title: 'No scripts',
                detail:
                    'Add one below. It is run with what you type after its '
                    'keyword, and what it prints becomes the list.',
              ),
            for (final command in scripts)
              SettingsRow(
                key: ValueKey('script-${command.keyword}'),
                title: command.name,
                detail: command.script,
                leading: KeyCap(command.keyword),
                control: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RowButton(
                      label: 'Change ${command.name}',
                      icon: Icons.edit_outlined,
                      onPressed: () => _fill(command),
                    ),
                    const SizedBox(width: 2),
                    RowButton(
                      label: 'Remove ${command.name}',
                      icon: Icons.close_rounded,
                      onPressed: () => _remove(command),
                    ),
                  ],
                ),
              ),
            SettingsRow(
              title: 'Example scripts',
              detail:
                  'Short scripts in Python, Node.js, PowerShell and sh, '
                  'with how to add them. Read one before adding it.',
              control: SettingsButton(
                label: 'Open',
                onPressed: () =>
                    ref.read(openerProvider).open(exampleScriptsPage),
              ),
            ),
          ],
        ),
        SettingsGroup(
          title: editing == null ? 'Add a script' : 'Change “${editing.name}”',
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
                  controller: _script,
                  hint: r'The whole path of the script, such as C:\scripts\case.py',
                  mono: true,
                  onSubmitted: _save,
                ),
                const SizedBox(height: 8),
                SettingsInput(
                  controller: _interpreter,
                  hint: 'Run it with (optional), such as py -3',
                  mono: true,
                  onSubmitted: _save,
                ),
                const SizedBox(height: 8),
                SettingsInput(
                  controller: _icon,
                  hint:
                      'Icon (optional): an emoji, a picture, or a file '
                      'whose icon it shows',
                  onSubmitted: _save,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Run it only when Enter is pressed, for a script '
                        'that does something; it may take a minute',
                        style: TextStyle(fontSize: 12, color: palette.text),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SettingsSwitch(
                      label: 'Run it only when Enter is pressed',
                      value: _onEnter,
                      onChanged: (value) => setState(() => _onEnter = value),
                    ),
                  ],
                ),
                if (runs != null) ...[
                  const SizedBox(height: 8),
                  Row(
                    key: const ValueKey('script-runs'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Icon(
                          runs.found
                              ? Icons.terminal_rounded
                              : Icons.error_outline_rounded,
                          size: 14,
                          color: runs.found ? palette.dim : palette.warnText,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          runs.found ? 'Runs ${runs.text}' : runs.text,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.35,
                            color: runs.found ? palette.text : palette.warnText,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _problem ??
                            'A script runs as you, with everything you can '
                                'do. Add only ones you trust.',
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
