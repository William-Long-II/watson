import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../../files/file_catalog.dart';
import '../../files/files_source.dart';

/// Files across every disk, from Everything (voidtools) when it is
/// running: asked through the messages its own SDK sends, so nothing
/// more need be installed.
class EverythingFinder implements FileFinder {
  EverythingFinder({this.windows = everythingWindows});

  /// The window classes Everything answers on; 1.5 adds its own.
  final List<String> windows;

  @override
  String get name => 'Everything';

  @override
  String get reach => 'on every disk';

  @override
  bool get ready => _window(windows) != 0;

  /// The newest that match, and those whose names start with the first
  /// word however old: the newest alone would cut `readme` from `re`.
  @override
  Future<List<FileEntry>?> find(
    List<String> words,
    int limit, {
    Set<String> kinds = const {},
    bool folders = false,
  }) async {
    if (!ready) return null;
    final asks = everythingAsks(words, limit, kinds: kinds, folders: folders);
    if (asks.isEmpty) return const [];
    final windows = this.windows;
    final List<Uint8List>? replies;
    try {
      replies = await Isolate.run(() => _ask(windows, asks));
    } on Object {
      // Whatever went wrong, the walk answers instead.
      return null;
    }
    if (replies == null) return null;
    final seen = <String>{};
    return [
      for (final reply in replies)
        for (final file in readEverythingReply(reply))
          if (seen.add(file.path.toLowerCase())) file,
    ];
  }
}

/// What Everything is asked for [words] (search, order, how many): the
/// newest that match, and those that start with the first word.
List<(String, int, int)> everythingAsks(
  List<String> words,
  int limit, {
  Set<String> kinds = const {},
  bool folders = false,
}) {
  final named = everythingQuery(words);
  final query = [
    named,
    if (kinds.isNotEmpty) 'ext:${kinds.join(';')}',
    if (folders) 'folder:',
  ].where((part) => part.isNotEmpty).join(' ');
  if (query.isEmpty) return const [];
  return [
    (query, _byDateModified, limit),
    if (named.isNotEmpty) ('startwith:$query', _byName, limit ~/ 3),
  ];
}

const everythingWindows = [
  'EVERYTHING_TASKBAR_NOTIFICATION',
  'EVERYTHING_TASKBAR_NOTIFICATION_(1.5a)',
];

/// What Everything is asked for in each reply: name, folder, attributes.
const _wanted = 0x1 | 0x2 | 0x100;

/// Everything's search for names holding every one of [words]: each
/// quoted, so that none is read as an operator or a wildcard.
String everythingQuery(List<String> words) => [
  for (final word in words)
    if (word.replaceAll(RegExp('["*?]'), '') case final plain
        when plain.isNotEmpty)
      '"$plain"',
].join(' ');

/// The files and folders in a reply, less drives, hidden and system
/// files, and the names and folders the walk leaves out. Empty for a
/// reply that is not one.
List<FileEntry> readEverythingReply(Uint8List reply) {
  final data = ByteData.sublistView(reply);
  if (reply.length < 20 || data.getUint32(12, Endian.little) != _wanted) {
    return const [];
  }
  final count = data.getUint32(4, Endian.little);
  if (reply.length < 20 + count * 8) return const [];
  // Files beside each other share one folder string, as the walk's do.
  final folders = <String, String>{};
  final skippedFolders = <String, bool>{};
  final found = <FileEntry>[];
  for (var i = 0; i < count; i++) {
    final flags = data.getUint32(20 + i * 8, Endian.little);
    var at = data.getUint32(24 + i * 8, Endian.little);
    String? text() {
      if (at + 4 > reply.length) return null;
      final length = data.getUint32(at, Endian.little);
      final end = at + 4 + length * 2;
      if (end > reply.length) return null;
      final units = [
        for (var p = at + 4; p < end; p += 2) data.getUint16(p, Endian.little),
      ];
      at = end + 2;
      return String.fromCharCodes(units);
    }

    final name = text();
    final folder = text();
    if (name == null || folder == null || at + 4 > reply.length) break;
    final attributes = data.getUint32(at, Endian.little);
    if (flags & 0x2 != 0 || attributes & 0x6 != 0) continue;
    final isFolder = flags & 0x1 != 0;
    if (skippedName(name, isFolder: isFolder)) continue;
    if (skippedFolders.putIfAbsent(
      folder,
      () => inSkippedFolder(folder.split('\\')),
    )) {
      continue;
    }
    found.add(
      FileEntry(
        name: name,
        folder: folders.putIfAbsent(folder, () => folder),
        isFolder: isFolder,
      ),
    );
  }
  return found;
}

final _user32 = DynamicLibrary.open('user32.dll');

final _findWindow = _user32
    .lookupFunction<
      IntPtr Function(Pointer<Utf16>, Pointer<Utf16>),
      int Function(Pointer<Utf16>, Pointer<Utf16>)
    >('FindWindowW');
final _sendTimeout = _user32
    .lookupFunction<
      IntPtr Function(
        IntPtr,
        Uint32,
        IntPtr,
        IntPtr,
        Uint32,
        Uint32,
        Pointer<IntPtr>,
      ),
      int Function(int, int, int, int, int, int, Pointer<IntPtr>)
    >('SendMessageTimeoutW');
final _createWindow = _user32
    .lookupFunction<
      IntPtr Function(
        Uint32,
        Pointer<Utf16>,
        Pointer<Utf16>,
        Uint32,
        Int32,
        Int32,
        Int32,
        Int32,
        IntPtr,
        IntPtr,
        IntPtr,
        Pointer<Void>,
      ),
      int Function(
        int,
        Pointer<Utf16>,
        Pointer<Utf16>,
        int,
        int,
        int,
        int,
        int,
        int,
        int,
        int,
        Pointer<Void>,
      )
    >('CreateWindowExW');
final _setWindowLong = _user32
    .lookupFunction<
      IntPtr Function(IntPtr, Int32, IntPtr),
      int Function(int, int, int)
    >('SetWindowLongPtrW');
final _defaultProc = _user32
    .lookupFunction<
      IntPtr Function(IntPtr, Uint32, IntPtr, IntPtr),
      int Function(int, int, int, int)
    >('DefWindowProcW');
final _destroyWindow = _user32
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('DestroyWindow');
final _peek = _user32
    .lookupFunction<
      Int32 Function(Pointer<Uint8>, IntPtr, Uint32, Uint32, Uint32),
      int Function(Pointer<Uint8>, int, int, int, int)
    >('PeekMessageW');
final _dispatch = _user32
    .lookupFunction<
      IntPtr Function(Pointer<Uint8>),
      int Function(Pointer<Uint8>)
    >('DispatchMessageW');
final _wait = _user32
    .lookupFunction<
      Uint32 Function(Uint32, Pointer<IntPtr>, Int32, Uint32, Uint32),
      int Function(int, Pointer<IntPtr>, int, int, int)
    >('MsgWaitForMultipleObjects');

const _copyData = 0x4A;
const _isLoaded = 401;
const _query2 = 18;
const _byName = 1;
const _byDateModified = 14;

/// The id the reply comes back under: "WTSN".
const _replyId = 0x5754534E;

/// The first of [windows] that is open, or 0.
int _window(List<String> windows) {
  for (final name in windows) {
    final text = name.toNativeUtf16();
    final window = _findWindow(text, nullptr);
    calloc.free(text);
    if (window != 0) return window;
  }
  return 0;
}

/// The reply landed by [_proc], to the ask numbered [_expecting]; one
/// round of asks runs in each isolate.
Uint8List? _reply;
int _expecting = 0;

int _proc(int window, int message, int wParam, int lParam) {
  if (message != _copyData) {
    return _defaultProc(window, message, wParam, lParam);
  }
  final data = Pointer<Uint8>.fromAddress(lParam);
  final id = data.cast<IntPtr>().value;
  // Only the ask now waiting, and only its first reply.
  if (id != _expecting || _reply != null) return 0;
  final size = (data + 8).cast<Uint32>().value;
  final bytes = Pointer<Uint8>.fromAddress((data + 16).cast<IntPtr>().value);
  _reply = Uint8List.fromList(bytes.asTypedList(size));
  return 1;
}

/// Asks Everything each of [asks] (words, order, how many) in turn and
/// waits up to a second for each reply, in one go: the reply window and
/// its callback live on this thread. Null if one goes unanswered.
List<Uint8List>? _ask(List<String> windows, List<(String, int, int)> asks) {
  final everything = _window(windows);
  if (everything == 0) return null;
  final result = calloc<IntPtr>();
  final callback =
      NativeCallable<
        IntPtr Function(IntPtr, Uint32, IntPtr, IntPtr)
      >.isolateLocal(_proc, exceptionalReturn: 0);
  final kind = 'STATIC'.toNativeUtf16();
  final message = calloc<Uint8>(64);
  Pointer<Uint8>? asked;
  var window = 0;
  try {
    // Still reading its index: nothing to ask yet.
    final answered = _sendTimeout(
      everything,
      0x400,
      _isLoaded,
      0,
      2,
      200,
      result,
    );
    if (answered == 0 || result.value == 0) return null;

    window = _createWindow(0, kind, nullptr, 0, 0, 0, 0, 0, -3, 0, 0, nullptr);
    if (window == 0) return null;
    _setWindowLong(window, -4, callback.nativeFunction.address);

    final replies = <Uint8List>[];
    for (final (i, (query, order, limit)) in asks.indexed) {
      final units = query.codeUnits;
      final size = 28 + (units.length + 1) * 2;
      if (asked != null) calloc.free(asked);
      asked = calloc<Uint8>(size + 24);
      final head = asked.cast<Uint32>();
      head[0] = window;
      head[1] = _expecting = _replyId + i;
      head[4] = limit;
      head[5] = _wanted;
      head[6] = order;
      final text = (asked + 28).cast<Uint16>();
      for (var c = 0; c < units.length; c++) {
        text[c] = units[c];
      }
      final copy = asked + size;
      copy.cast<IntPtr>().value = _query2;
      (copy + 8).cast<Uint32>().value = size;
      (copy + 16).cast<IntPtr>().value = asked.address;
      _reply = null;
      final sent = _sendTimeout(
        everything,
        _copyData,
        window,
        copy.address,
        2,
        1000,
        result,
      );
      if (sent == 0) return null;

      final deadline = DateTime.now().add(const Duration(seconds: 1));
      while (_reply == null) {
        final left = deadline.difference(DateTime.now()).inMilliseconds;
        if (left <= 0) return null;
        _wait(0, nullptr, 0, left, 0x4FF);
        while (_peek(message, window, 0, 0, 1) != 0) {
          _dispatch(message);
        }
      }
      replies.add(_reply!);
    }
    return replies;
  } finally {
    if (window != 0) _destroyWindow(window);
    callback.close();
    calloc.free(kind);
    calloc.free(message);
    calloc.free(result);
    if (asked != null) calloc.free(asked);
  }
}
