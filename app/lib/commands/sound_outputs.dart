import '../platform/platform.dart';

/// Where sound can be played, asked as the bar opens so the list is
/// there by the time anything is typed: a headset may have come or gone
/// since the bar was last up.
class SoundOutputs {
  SoundOutputs(this._control);

  final SystemControl _control;
  List<SoundOutput> _known = const [];
  Object? _latest;

  /// As last asked; empty before then.
  List<SoundOutput> get known => _known;

  /// Replaces what is known with what is there now. An answer that
  /// comes after a later look's is dropped.
  Future<void> look() async {
    final mine = _latest = Object();
    final List<SoundOutput> found;
    try {
      found = await _control.outputs();
    } on Exception {
      return;
    }
    if (identical(mine, _latest)) _known = found;
  }
}
