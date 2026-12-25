/// Ends a process on Windows together with everything it started.
library;

import 'dart:ffi';

import 'package:ffi/ffi.dart';

/// Ends the process [pid] and every process it started, and theirs, in
/// this process rather than by starting `taskkill`, which on a busy PC
/// takes seconds just to start, leaving what it was to end running all
/// that time.
///
/// False when [pid] could not be opened to be ended, so the caller can
/// end it another way.
bool endWindowsProcessTree(int pid) {
  final root = _open(pid);
  if (root == null) return false;
  // Each handle is kept open until the end, so no process ended here can
  // hand its number to a new one while the others are looked for.
  final ended = <int, _Opened>{pid: root};
  try {
    _terminate(root.handle, 1);
    // Something can start another process before it is ended, so look
    // again until a look finds nothing new.
    for (var round = 0; round < 10; round++) {
      var found = false;
      for (final (child, parent) in _parents()) {
        final from = ended[parent];
        if (from == null || ended.containsKey(child)) continue;
        final opened = _open(child);
        if (opened == null) continue;
        // A process older than its parent was started by an earlier one
        // with the same number, since gone.
        if (opened.created < from.created) {
          _closeHandle(opened.handle);
          continue;
        }
        ended[child] = opened;
        _terminate(opened.handle, 1);
        found = true;
      }
      if (!found) break;
    }
  } finally {
    for (final opened in ended.values) {
      _closeHandle(opened.handle);
    }
  }
  return true;
}

class _Opened {
  const _Opened(this.handle, this.created);

  final int handle;

  /// When it started, as a FILETIME.
  final int created;
}

/// PROCESS_TERMINATE and PROCESS_QUERY_LIMITED_INFORMATION.
const _access = 0x0001 | 0x1000;

_Opened? _open(int pid) {
  final handle = _openProcess(_access, 0, pid);
  if (handle == 0) return null;
  final times = calloc<Uint64>(4);
  try {
    if (_getProcessTimes(handle, times, times + 1, times + 2, times + 3) == 0) {
      _closeHandle(handle);
      return null;
    }
    return _Opened(handle, times[0]);
  } finally {
    calloc.free(times);
  }
}

/// Each running process's number with its parent's.
List<(int, int)> _parents() {
  const snapProcesses = 0x2;
  final snapshot = _createSnapshot(snapProcesses, 0);
  if (snapshot == -1) return const [];
  final entry = calloc<_ProcessEntry>()..ref.size = sizeOf<_ProcessEntry>();
  try {
    final found = <(int, int)>[];
    for (
      var more = _processFirst(snapshot, entry) != 0;
      more;
      more = _processNext(snapshot, entry) != 0
    ) {
      found.add((entry.ref.processId, entry.ref.parentProcessId));
    }
    return found;
  } finally {
    calloc.free(entry);
    _closeHandle(snapshot);
  }
}

/// PROCESSENTRY32W.
final class _ProcessEntry extends Struct {
  @Uint32()
  external int size;
  @Uint32()
  external int usage;
  @Uint32()
  external int processId;
  @IntPtr()
  external int defaultHeapId;
  @Uint32()
  external int moduleId;
  @Uint32()
  external int threads;
  @Uint32()
  external int parentProcessId;
  @Int32()
  external int priority;
  @Uint32()
  external int flags;
  @Array(260)
  external Array<Uint16> exeFile;
}

final _kernel32 = DynamicLibrary.open('kernel32.dll');

final _createSnapshot = _kernel32
    .lookupFunction<IntPtr Function(Uint32, Uint32), int Function(int, int)>(
      'CreateToolhelp32Snapshot',
    );
final _processFirst = _kernel32
    .lookupFunction<
      Int32 Function(IntPtr, Pointer<_ProcessEntry>),
      int Function(int, Pointer<_ProcessEntry>)
    >('Process32FirstW');
final _processNext = _kernel32
    .lookupFunction<
      Int32 Function(IntPtr, Pointer<_ProcessEntry>),
      int Function(int, Pointer<_ProcessEntry>)
    >('Process32NextW');
final _openProcess = _kernel32
    .lookupFunction<
      IntPtr Function(Uint32, Int32, Uint32),
      int Function(int, int, int)
    >('OpenProcess');
final _terminate = _kernel32
    .lookupFunction<Int32 Function(IntPtr, Uint32), int Function(int, int)>(
      'TerminateProcess',
    );
final _getProcessTimes = _kernel32
    .lookupFunction<
      Int32 Function(
        IntPtr,
        Pointer<Uint64>,
        Pointer<Uint64>,
        Pointer<Uint64>,
        Pointer<Uint64>,
      ),
      int Function(
        int,
        Pointer<Uint64>,
        Pointer<Uint64>,
        Pointer<Uint64>,
        Pointer<Uint64>,
      )
    >('GetProcessTimes');
final _closeHandle = _kernel32
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');
