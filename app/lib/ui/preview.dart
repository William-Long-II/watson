import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../clipboard/clipboard_history.dart';
import '../files/online_only.dart';
import '../search/result.dart';
import 'theme.dart';

/// What the preview pane shows for a row.
sealed class Preview {
  const Preview();
}

/// Text in full, as a clipboard entry or a note has it.
final class TextPreview extends Preview {
  const TextPreview(this.text);
  final String text;
}

/// A picture, from the file at [path].
final class PicturePreview extends Preview {
  const PicturePreview(this.path);
  final String path;
}

/// The paths of copied files, one a line.
final class PathsPreview extends Preview {
  const PathsPreview(this.paths);
  final List<String> paths;
}

/// A file or folder on disk, read when it is shown: a picture, the
/// start of the text in it, or what a folder holds.
final class FilePreview extends Preview {
  const FilePreview(this.path);
  final String path;
}

/// What [result] shows in the preview pane; null when it has nothing
/// more to show than its row.
Preview? previewOf(SearchResult result) {
  if (result.preview case final text?) return TextPreview(text);
  switch (result.kind) {
    case ResultKind.file:
      if (result.action case OpenPath(:final path)) return FilePreview(path);
    case ResultKind.clipboard:
      // Every entry can be deleted, so its delete action carries it.
      final entry = result.more.whereType<ForgetCopy>().firstOrNull?.entry;
      if (entry == null) return null;
      return switch (entry.kind) {
        ClipboardKind.text => TextPreview(entry.text!),
        ClipboardKind.files => PathsPreview(entry.paths),
        ClipboardKind.image => switch (result.picturePath) {
          final path? => PicturePreview(path),
          null => null,
        },
      };
    case ResultKind.note:
      if (result.action case EditNote(:final note?)) {
        return TextPreview(note.text);
      }
    default:
  }
  return null;
}

/// How much of a file is read to show it, and how much text is drawn:
/// the pane holds far less, and a long text costs time to lay out.
const previewBytes = 16 * 1024;

/// How many of a folder's entries are listed; the pane holds fewer.
const _folderEntries = 60;

/// How long a file row stays chosen before its file is read, so the
/// rows passed over on the way to another are never read.
const previewWait = Duration(milliseconds: 150);

/// What the file or folder at [path] shows in the pane: a picture, the
/// start of its text, or what a folder holds; null when it has nothing
/// to show. Only a real file or folder is read, never a named pipe or
/// a device, which may wait for ever, nor one kept only online, which
/// would be downloaded.
Future<Preview?> readFilePreview(
  String path, {
  bool Function(String path) onlineOnly = isOnlineOnly,
}) async {
  try {
    final type = await FileSystemEntity.type(path);
    if (type != FileSystemEntityType.file &&
        type != FileSystemEntityType.directory) {
      return null;
    }
    if (onlineOnly(path)) return null;
    if (type == FileSystemEntityType.directory) {
      // The first the OS gives, so a huge folder costs no more.
      final names = <String>[];
      await for (final child in Directory(path).list()) {
        names.add(p.basename(child.path));
        if (names.length == _folderEntries) break;
      }
      names.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      return names.isEmpty ? null : PathsPreview(names);
    }
    final dot = path.lastIndexOf('.');
    final extension = dot < 0 ? '' : path.substring(dot + 1).toLowerCase();
    if (pictureExtensions.contains(extension)) {
      // Flutter keeps a decoded picture by its path, so a file saved
      // again under the same name would still show the old picture.
      await _Picture.provider(path).evict();
      return PicturePreview(path);
    }
    final text = await readTextStart(path);
    return text == null || text.trim().isEmpty ? null : TextPreview(text);
  } on FileSystemException {
    // Gone, or not ours to read.
    return null;
  }
}

/// The start of the file at [path] as text, or null when it is not
/// text: it holds a zero byte, or is not UTF-8, as text files in
/// other encodings mostly are not either.
Future<String?> readTextStart(String path) async {
  final file = await File(path).open();
  try {
    final bytes = await file.read(previewBytes);
    if (bytes.contains(0)) return null;
    // A character cut at the end of what was read is not a fault.
    var end = bytes.length;
    if (end == previewBytes) {
      while (end > 0 && bytes[end - 1] & 0xC0 == 0x80) {
        end--;
      }
      if (end > 0 && bytes[end - 1] >= 0xC0) end--;
    }
    try {
      return utf8.decode(bytes.sublist(0, end)).replaceAll('\r\n', '\n');
    } on FormatException {
      return null;
    }
  } finally {
    await file.close();
  }
}

/// [text] cut to at most [previewBytes] code units, on a whole
/// character: half of an emoji left at the end cannot be drawn.
String cutText(String text) {
  if (text.length <= previewBytes) return text;
  var end = previewBytes;
  if (text.codeUnitAt(end - 1) & 0xFC00 == 0xD800) end--;
  return text.substring(0, end);
}

/// The pane at the right of the list that shows the chosen row.
class PreviewPane extends StatelessWidget {
  const PreviewPane({
    super.key,
    required this.result,
    this.readFile = readFilePreview,
  });

  /// The chosen row; null when there are no rows.
  final SearchResult? result;

  /// Reads a file row's file, [previewWait] after it is chosen.
  @visibleForTesting
  final Future<Preview?> Function(String path) readFile;

  static const width = 300.0;

  @override
  Widget build(BuildContext context) {
    final preview = switch (result) {
      final result? => previewOf(result),
      null => null,
    };
    return SizedBox(
      width: width,
      child: ClipRect(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: switch (preview) {
            null => const _Nothing(),
            TextPreview(:final text) => _Text(text),
            PicturePreview(:final path) => _Picture(path),
            PathsPreview(:final paths) => _Text(paths.join('\n')),
            FilePreview(:final path) => _File(
              key: ValueKey(path),
              path: path,
              read: readFile,
            ),
          },
        ),
      ),
    );
  }
}

class _Nothing extends StatelessWidget {
  const _Nothing();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        'Nothing to preview',
        style: TextStyle(fontSize: 12, color: Palette.of(context).faint),
      ),
    );
  }
}

class _Text extends StatelessWidget {
  const _Text(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final shown = cutText(text);
    // The keys stay in the search field, so the pane is not scrolled:
    // it shows the start, clipped where the pane ends.
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      child: Text(
        shown,
        style: mono(size: 11.5, color: Palette.of(context).text),
      ),
    );
  }
}

class _Picture extends StatelessWidget {
  const _Picture(this.path);

  final String path;

  /// The picture at [path], decoded no bigger than the pane draws it
  /// on a sharp screen.
  static ImageProvider provider(String path) => ResizeImage(
    FileImage(File(path)),
    width: (PreviewPane.width * 2).round(),
  );

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: Image(
        image: provider(path),
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => const _Nothing(),
      ),
    );
  }
}

/// A file read once, [previewWait] after it is first shown; never
/// when another row is chosen before then.
class _File extends StatefulWidget {
  const _File({super.key, required this.path, required this.read});

  final String path;
  final Future<Preview?> Function(String path) read;

  @override
  State<_File> createState() => _FileState();
}

class _FileState extends State<_File> {
  final _shown = Completer<Preview?>();
  late final Future<Preview?> _read = _shown.future;
  late final Timer _wait;

  @override
  void initState() {
    super.initState();
    _wait = Timer(previewWait, () => _shown.complete(widget.read(widget.path)));
  }

  @override
  void dispose() {
    _wait.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _read,
      builder: (context, read) {
        if (read.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }
        return switch (read.data) {
          TextPreview(:final text) => _Text(text),
          PicturePreview(:final path) => _Picture(path),
          PathsPreview(:final paths) => _Text(paths.join('\n')),
          _ => const _Nothing(),
        };
      },
    );
  }
}
