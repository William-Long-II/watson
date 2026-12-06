import 'dart:async';
import 'dart:io';

/// Something came to be at [path], or is there no longer. A change to
/// what a file holds is neither.
class FolderEvent {
  const FolderEvent(this.path, {required this.created});

  final String path;

  /// False when it was removed.
  final bool created;
}

/// Tells of what comes and goes in [folder], and below it when
/// [recursive]. Null when this folder cannot be watched that way.
typedef WatchFolder = Stream<FolderEvent>? Function(
  String folder, {
  required bool recursive,
});

/// [WatchFolder] as the OS reports it. Linux cannot watch below a
/// folder, and a folder that is not there cannot be watched at all.
Stream<FolderEvent>? watchOnDisk(String folder, {required bool recursive}) {
  if (recursive && Platform.isLinux) return null;
  final directory = Directory(folder);
  if (!directory.existsSync()) return null;
  const kinds =
      FileSystemEvent.create | FileSystemEvent.delete | FileSystemEvent.move;
  return directory
      .watch(events: kinds, recursive: recursive)
      .expand(
        (event) => switch (event) {
          FileSystemCreateEvent() => [FolderEvent(event.path, created: true)],
          FileSystemDeleteEvent() => [FolderEvent(event.path, created: false)],
          FileSystemMoveEvent(:final destination) => [
            FolderEvent(event.path, created: false),
            if (destination != null) FolderEvent(destination, created: true),
          ],
          _ => const <FolderEvent>[],
        },
      );
}

/// Watches folders and hands on what happened in them a little later,
/// all at once: an installer or an unzip is thousands of events.
class FolderWatch {
  FolderWatch(
    this._watch, {
    required this.recursive,
    required this.onEvents,
    this.wanted,
    this.wait = const Duration(seconds: 1),
  });

  final WatchFolder _watch;
  final bool recursive;

  /// Given the events since the last time, in order. Past [most] of
  /// them only the first [most] are kept, which says "look for yourself".
  final void Function(List<FolderEvent> events) onEvents;

  /// Events it answers false to are dropped on arrival.
  final bool Function(FolderEvent event)? wanted;
  final Duration wait;

  static const most = 500;

  final _watching = <StreamSubscription<FolderEvent>>[];
  var _waiting = <FolderEvent>[];
  Timer? _timer;
  var _whole = false;

  /// Whether every folder asked for is being watched, so that nothing
  /// in them changes unseen.
  bool get whole => _whole;

  /// Watches [folders] in place of any watched before.
  void watch(List<String> folders) {
    stop();
    _whole = folders.isNotEmpty;
    for (final folder in folders) {
      final events = _watch(folder, recursive: recursive);
      if (events == null) {
        _whole = false;
        continue;
      }
      _watching.add(
        events.listen(
          _take,
          // The OS gave up on this folder; a look at the whole of it
          // is what is left.
          onError: (Object _) => _whole = false,
          onDone: () => _whole = false,
          cancelOnError: true,
        ),
      );
    }
  }

  void _take(FolderEvent event) {
    if (!(wanted?.call(event) ?? true)) return;
    if (_waiting.length <= most) _waiting.add(event);
    _timer ??= Timer(wait, () {
      _timer = null;
      final events = _waiting;
      _waiting = [];
      onEvents(events);
    });
  }

  void stop() {
    for (final subscription in _watching) {
      unawaited(subscription.cancel());
    }
    _watching.clear();
    _timer?.cancel();
    _timer = null;
    _waiting = [];
    _whole = false;
  }
}
