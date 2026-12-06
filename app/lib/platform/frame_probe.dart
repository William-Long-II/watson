import 'dart:async';

import 'package:flutter/scheduler.dart';

/// Has a frame drawn, and answers whether it reached the screen within
/// [patience]. A graphics driver that has stopped answering never lets
/// one through, while the rest of Watson carries on.
Future<bool> frameDrawn(Duration patience) {
  final binding = SchedulerBinding.instance;
  // No frame is drawn for a window nobody can see, so none is missed.
  if (!binding.framesEnabled) return Future.value(true);
  final done = Completer<bool>();
  void seen(List<FrameTiming> _) {
    if (!done.isCompleted) done.complete(true);
  }

  // Reported once a frame has been through the driver; in a release
  // build up to a second later.
  binding.addTimingsCallback(seen);
  final timer = Timer(patience, () {
    if (!done.isCompleted) done.complete(false);
  });
  binding.scheduleFrame();
  return done.future.whenComplete(() {
    timer.cancel();
    binding.removeTimingsCallback(seen);
  });
}
