import 'dart:io';

import '../clipboard/clipboard_history.dart';
import '../notes/note_store.dart';
import '../platform/platform.dart';
import '../scenes/scene.dart';

/// What pressing Enter on a result does.
sealed class ResultAction {
  const ResultAction();

  /// The verb shown beside the Enter key, such as "Open".
  String get label;

  /// What the action list asks before running one that cannot be
  /// taken back; null for the rest.
  String? get confirm => null;
}

/// An action carried out once the bar has gone, on other apps or on
/// files, never on the bar itself.
sealed class OutwardAction extends ResultAction {
  const OutwardAction();
}

/// Opens a file, shortcut or folder the way File Explorer would.
final class OpenPath extends OutwardAction {
  const OpenPath(this.path, {this.label = 'Open'});
  final String path;

  @override
  final String label;
}

/// Shows a file or folder selected in the folder that holds it.
final class ShowInFolder extends OutwardAction {
  const ShowInFolder(this.path);
  final String path;

  @override
  String get label => 'Show in folder';
}

/// Starts an app with administrator rights, once Windows has asked.
final class RunAsAdmin extends OutwardAction {
  const RunAsAdmin(this.path);
  final String path;

  @override
  String get label => 'Run as administrator';
}

/// Shows the folder an app is installed in, from its shortcut.
final class ShowInstallFolder extends OutwardAction {
  const ShowInstallFolder(this.path);
  final String path;

  @override
  String get label => 'Show install folder';
}

/// Asks which app to open a file with.
final class OpenWith extends OutwardAction {
  const OpenWith(this.path);
  final String path;

  @override
  String get label => 'Open with…';
}

/// Shows what the file manager knows about a file or folder.
final class ShowProperties extends OutwardAction {
  const ShowProperties(this.path);
  final String path;

  @override
  String get label => Platform.isMacOS ? 'Get Info' : 'Properties';
}

/// Moves a file or folder to the Recycle Bin, or the Trash.
final class TrashPath extends OutwardAction {
  const TrashPath(this.path);
  final String path;

  static final _bin = Platform.isWindows ? 'Recycle Bin' : 'Trash';

  @override
  String get label => 'Move to $_bin';

  @override
  String get confirm => 'Enter again to move it to the $_bin';
}

/// Opens a web address in the default browser.
final class OpenUrl extends OutwardAction {
  const OpenUrl(this.url, {required this.label});
  final String url;

  @override
  final String label;
}

/// Puts text on the clipboard.
final class CopyText extends OutwardAction {
  const CopyText(this.text, {this.label = 'Copy'});
  final String text;

  @override
  final String label;
}

/// Puts the picture in the PNG file at [path] on the clipboard.
final class CopyImage extends OutwardAction {
  const CopyImage(this.path);
  final String path;

  @override
  String get label => 'Copy';
}

/// Puts files on the clipboard, as copying them in the file manager
/// would.
final class CopyFiles extends OutwardAction {
  const CopyFiles(this.paths, {required this.label});
  final List<String> paths;

  @override
  final String label;
}

/// Nothing: the row is there to say something, and Enter leaves it be.
final class NoAction extends ResultAction {
  const NoAction();

  @override
  String get label => '';
}

/// Puts text on the clipboard and pastes it into the app the user
/// came from.
final class PasteText extends OutwardAction {
  const PasteText(this.text, {this.label = 'Paste'});
  final String text;

  @override
  final String label;
}

/// Puts files on the clipboard, as copying them in the file manager
/// would, and pastes them into the app the user came from.
final class PasteFiles extends OutwardAction {
  const PasteFiles(this.paths);
  final List<String> paths;

  @override
  String get label => 'Paste';
}

/// Puts the picture in the PNG file at [path] on the clipboard and
/// pastes it into the app the user came from.
final class PasteImage extends OutwardAction {
  const PasteImage(this.path);
  final String path;

  @override
  String get label => 'Paste';
}

/// Fills in a snippet's variables, then pastes it as [PasteText] would.
/// [inputs] holds what the user typed for each `{input:NAME}`; until
/// they have, the bar asks for them first.
final class PasteSnippet extends OutwardAction {
  const PasteSnippet(this.template, {this.inputs = const {}});
  final String template;
  final Map<String, String> inputs;

  @override
  String get label => 'Paste';
}

/// Takes what is typed as the value of the snippet field the bar is
/// asking for, and asks the next or pastes; see `SnippetFill`.
final class FillField extends ResultAction {
  const FillField({required this.last});

  /// Whether this is the last field, so Enter pastes.
  final bool last;

  @override
  String get label => last ? 'Paste' : 'Next';
}

/// Opens everything in a scene, one thing after another.
final class RunScene extends OutwardAction {
  const RunScene(this.scene);
  final Scene scene;

  @override
  String get label => 'Start';
}

/// Closes the windows a run of a scene opened, as their close buttons
/// would; see `SceneRuns.close`. Done with the bar open, which then
/// says what was closed and what was left alone.
final class CloseScene extends ResultAction {
  const CloseScene(this.scene);
  final Scene scene;

  @override
  String get label => 'Close ${scene.name}';
}

/// Brings an open window to the front.
final class FocusWindow extends ResultAction {
  const FocusWindow(this.id);

  /// See `OpenWindow.id`.
  final int id;

  @override
  String get label => 'Switch';
}

/// Locks, sleeps, restarts or shuts down the computer, signs out,
/// empties the bin, mutes the sound or turns dark mode on or off.
final class RunSystemCommand extends OutwardAction {
  const RunSystemCommand(this.command);

  final SystemCommand command;

  @override
  String get label => command.verb;

  @override
  String? get confirm => command.asksFirst
      ? 'Enter again to ${command.title.toLowerCase()}'
      : null;
}

/// Sets the volume or brightness [to] a level, or moves it [by] some
/// from where it stands.
final class SetLevel extends OutwardAction {
  const SetLevel(this.level, {this.to, this.by = 0});

  final Level level;

  /// From 0 to 100; null to move by [by] instead.
  final int? to;
  final int by;

  @override
  String get label => switch ((to, by)) {
    (null, > 0) => 'Turn up',
    (null, _) => 'Turn down',
    _ => 'Set',
  };
}

/// Plays sound through another output from now on.
final class UseSoundOutput extends OutwardAction {
  const UseSoundOutput(this.id);

  /// See `SoundOutput.id`.
  final String id;

  @override
  String get label => 'Use';
}

/// Minimises, moves, snaps or closes an open window.
final class ChangeWindow extends OutwardAction {
  const ChangeWindow(this.id, this.change);

  /// See `OpenWindow.id`. Null for the window the bar was opened over,
  /// which has the keyboard again by the time this is done.
  final int? id;
  final WindowChange change;

  @override
  String get label => switch (change) {
    WindowChange.minimise => 'Minimise',
    WindowChange.nextScreen => 'Move to next screen',
    WindowChange.close => 'Close window',
    WindowChange.leftHalf => 'Left half',
    WindowChange.rightHalf => 'Right half',
    WindowChange.maximise => 'Maximise',
    WindowChange.centre => 'Centre',
  };
}

/// Shows a browser tab, and brings its window to the front.
final class FocusTab extends ResultAction {
  const FocusTab(this.tab);
  final BrowserTab tab;

  @override
  String get label => 'Switch';
}

/// Opens a note to be written in: [note], or a new one that starts
/// with [text]. The window stays open.
final class EditNote extends ResultAction {
  const EditNote({this.note, this.text = ''});
  final Note? note;
  final String text;

  @override
  String get label => note == null ? 'Write' : 'Edit';
}

/// Deletes the row's own item. The bar stays open on the rest.
sealed class Forget extends ResultAction {
  const Forget();

  @override
  String get confirm => 'Enter again to delete it';
}

/// Takes one entry out of the clipboard history, and its picture with
/// it.
final class ForgetCopy extends Forget {
  const ForgetCopy(this.entry);
  final ClipboardEntry entry;

  @override
  String get label => 'Delete from history';
}

/// Pins a clipboard entry to the top of the history, or unpins it.
final class PinCopy extends ResultAction {
  const PinCopy(this.entry, {this.drops = false});
  final ClipboardEntry entry;

  /// Whether unpinning deletes the entry at once, as it is too old or
  /// past a limit, so Unpin asks first.
  final bool drops;

  @override
  String get label => entry.pinned ? 'Unpin' : 'Pin';

  @override
  String? get confirm =>
      entry.pinned && drops ? 'Enter again to unpin and delete it' : null;
}

/// Marks a clipboard entry to be pasted with the others marked, or
/// unmarks it.
final class MarkCopy extends ResultAction {
  const MarkCopy(this.entry, {this.marked = false});
  final ClipboardEntry entry;
  final bool marked;

  @override
  String get label => marked ? 'Unmark' : 'Mark';
}

/// Deletes a note and its file.
final class ForgetNote extends Forget {
  const ForgetNote(this.note);
  final Note note;

  @override
  String get label => 'Delete note';
}

/// Copies the whole of a note, as its file has it when copied.
final class CopyNote extends OutwardAction {
  const CopyNote(this.note);
  final Note note;

  @override
  String get label => 'Copy note';
}

/// Replaces what is typed in the bar, which stays open.
final class ShowQuery extends ResultAction {
  const ShowQuery(this.query);
  final String query;

  @override
  String get label => 'Show';
}

/// Runs the script command with [keyword], one set to run on Enter,
/// with [words]; the bar stays open to say how it went.
final class RunScript extends ResultAction {
  const RunScript(this.keyword, this.words);
  final String keyword;
  final String words;

  @override
  String get label => 'Run';
}

/// Sends [words] to the AI chosen in Settings; the answer comes into
/// the bar. [again] after a question that got no answer.
final class AskAi extends ResultAction {
  const AskAi(this.words, {this.again = false});
  final String words;
  final bool again;

  @override
  String get label => again ? 'Ask again' : 'Ask';
}

/// Something Watson does itself. [askSettings] opens Settings at Ask an
/// AI.
enum BarCommand { settings, askSettings, quit, update, reindex }

final class RunCommand extends ResultAction {
  const RunCommand(this.command);
  final BarCommand command;

  @override
  String get label => switch (command) {
    BarCommand.settings => 'Open',
    BarCommand.askSettings => 'Open Settings',
    BarCommand.quit => 'Quit',
    BarCommand.update => 'Install',
    BarCommand.reindex => 'Look again',
  };
}

enum ResultKind {
  app('Apps'),
  window('Windows'),
  tab('Browser tabs'),
  bookmark('Bookmarks'),
  history('History'),
  file('Files'),
  note('Notes'),
  calculator('Calculator'),
  web('Web'),
  clipboard('Clipboard'),
  snippet('Snippets'),
  emoji('Emoji and symbols'),
  scene('Scenes'),
  script('Scripts'),
  ask('Ask an AI'),
  command('Watson');

  const ResultKind(this.sectionTitle);

  /// The heading results of this kind are listed under.
  final String sectionTitle;
}

/// One row in the bar.
class SearchResult {
  const SearchResult({
    required this.id,
    required this.title,
    required this.kind,
    required this.action,
    required this.score,
    this.subtitle,
    this.highlights = const [],
    this.iconPath,
    this.picturePath,
    this.emoji,
    this.preview,
    this.remembered = true,
    this.exclusive = false,
    this.more = const [],
    this.completion,
  });

  /// Stable across runs; usage counts are kept under it.
  final String id;
  final String title;

  /// Quieter text after the title, such as the folder an app is in.
  final String? subtitle;
  final ResultKind kind;
  final ResultAction action;

  /// How well the title matched the query; see `FuzzyMatch.score`.
  final int score;

  /// Indexes into [title] of the characters the query matched.
  final List<int> highlights;

  /// The file whose shell icon represents this result, if any.
  final String? iconPath;

  /// An image file to show small in place of an icon, if any.
  final String? picturePath;

  /// One character, such as an emoji, to show in place of an icon.
  final String? emoji;

  /// Text the preview pane shows for this row, given by whatever made
  /// it; when null, the pane goes by its kind.
  final String? preview;

  /// Whether opening this counts towards usage. False for answers,
  /// which are never the same thing twice.
  final bool remembered;

  /// Whether this answers a keyword the user typed on purpose. When any
  /// result is exclusive, only the exclusive ones are shown.
  final bool exclusive;

  /// What else can be done with it, offered in its action list after
  /// [action]. The first is also Ctrl+Enter.
  final List<ResultAction> more;

  /// What Tab puts in the bar instead of what was typed. A row that
  /// shows a query has that query without this.
  final String? completion;
}

/// The image files Watson draws as they are, rather than by the icon
/// the OS gives them: those Flutter can read. A script's icon and the
/// preview of a file both go by them.
const pictureExtensions = {'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'ico'};

/// Results under one heading.
class ResultSection {
  const ResultSection(this.title, this.results);
  final String title;
  final List<SearchResult> results;
}
