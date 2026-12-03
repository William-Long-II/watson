import 'dart:io';

/// Records how long the bar takes to show and to answer a keystroke, for
/// `tool/drive.ps1`. Off unless the `WATSON_TIMINGS` environment
/// variable is `1`.
class Timings {
  /// Writes to `timings.log` in [directory] when the variable is set.
  factory Timings.fromEnvironment(Directory directory) {
    if (Platform.environment['WATSON_TIMINGS'] != '1') {
      return const Timings.off();
    }
    directory.createSync(recursive: true);
    return Timings._(
      File('${directory.path}${Platform.pathSeparator}timings.log').openWrite(),
    );
  }

  const Timings.off() : _sink = null;

  const Timings._(this._sink);

  final IOSink? _sink;

  bool get enabled => _sink != null;

  void ms(String event, double value, [String detail = '']) {
    _sink?.writeln(' $event ${value.toStringAsFixed(2)}ms $detail'.trimRight());
  }
}
