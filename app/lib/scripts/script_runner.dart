import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../platform/platform.dart';
import '../platform/windows/process_tree.dart';
import 'script_command.dart';

/// Runs scripts as processes of the user's own, with no window.
class ProcessScriptRunner implements ScriptRunner {
  const ProcessScriptRunner();

  /// More than this printed is a script gone wrong.
  static const _most = 1024 * 1024;

  /// How long is waited, once it has ended, for the last of what it
  /// printed.
  static const _afterExit = Duration(seconds: 1);

  /// As much of what it wrote to stderr as an error row keeps.
  static const _mostError = 16 * 1024;

  static const _newline = 0x0A;

  @override
  Future<String> run(
    String program,
    List<String> arguments, {
    required String query,
    required Duration timeout,
    Future<void>? stop,
    bool Function(String printed)? onLines,
  }) async {
    final script = arguments.isEmpty ? program : arguments.last;
    final folder = File(script).parent;
    // Batch files, and anything else the shell knows how to start.
    final inShell =
        !program.toLowerCase().endsWith('.exe') && arguments.isEmpty;
    final Process process;
    try {
      process = await Process.start(
        program,
        // The shell would read the words as part of its command, so a
        // `&` in them would start another: there they are only in the
        // environment.
        [...arguments, if (!inShell || !Platform.isWindows) query],
        workingDirectory: folder.existsSync() ? folder.path : null,
        environment: {'WATSON_QUERY': query},
        runInShell: inShell,
      );
    } on ProcessException catch (error) {
      throw ScriptFailure('Could not start $program: ${error.message}');
    }
    unawaited(process.stdin.close().catchError((Object _) {}));

    var tooMuch = false;
    var stopped = false;
    final printed = BytesBuilder(copy: false);
    final errors = BytesBuilder(copy: false);
    var onLinesWanted = onLines != null;
    final out = process.stdout.listen((bytes) {
      if (tooMuch) return;
      final from = printed.length;
      printed.add(bytes);
      if (printed.length > _most) {
        tooMuch = true;
        _end(process);
        return;
      }
      if (!onLinesWanted || stopped) return;
      final end = bytes.lastIndexOf(_newline);
      if (end < 0) return;
      // A newline is never part of a longer character, so the lines up
      // to one are whole UTF-8 when the script's output is.
      onLinesWanted = onLines!(
        utf8.decode(
          Uint8List.sublistView(printed.toBytes(), 0, from + end + 1),
          allowMalformed: true,
        ),
      );
    });
    // Read to the end, so a script that says a lot there is not left
    // waiting for room.
    final err = process.stderr.listen((bytes) {
      if (errors.length < _mostError) errors.add(bytes);
    });

    // Asked for now: a stream that has ended tells nobody who asks after.
    final read = Future.wait([out.asFuture<void>(), err.asFuture<void>()]);

    // Once the script has ended its number is free for another program
    // to be given, so a stop that comes while its last output is awaited
    // ends nothing.
    var exited = false;
    unawaited(process.exitCode.then((_) => exited = true));
    unawaited(
      stop?.then((_) {
        stopped = true;
        if (!exited) _end(process);
      }),
    );
    final int code;
    try {
      code = await process.exitCode.timeout(timeout);
      // Something the script started may hold its output open long
      // after it has ended; what was printed by then is all of it.
      await read.timeout(
        _afterExit,
        onTimeout: () {
          unawaited(out.cancel());
          unawaited(err.cancel());
          return const [];
        },
      );
    } on TimeoutException {
      _end(process);
      unawaited(out.cancel());
      unawaited(err.cancel());
      throw ScriptTimedOut(timeout);
    }
    if (stopped) throw const ScriptFailure('Stopped.');
    if (tooMuch) throw const ScriptFailure('It printed more than 1 MB.');
    if (code != 0) {
      final said = utf8.decode(errors.takeBytes(), allowMalformed: true).trim();
      throw ScriptFailure(
        said.isEmpty ? 'It ended with status $code.' : 'Status $code: $said',
      );
    }
    try {
      return utf8.decode(printed.takeBytes());
    } on FormatException {
      throw const ScriptFailure('What it printed is not UTF-8.');
    }
  }

  /// Ends [process] and, on Windows, what it started: ending only the
  /// shell a batch file runs in leaves the programs it started running.
  static void _end(Process process) {
    if (!Platform.isWindows) {
      process.kill();
      return;
    }
    if (!endWindowsProcessTree(process.pid)) process.kill();
  }
}
