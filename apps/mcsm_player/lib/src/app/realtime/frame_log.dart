// MCSM_FRAME_LOG=<file>: a line per display frame's tick (the monotonic
// time it was entered, the frame's vsync time, the game time, and whether
// it returned at once) and per engine frame timing (vsync start, build
// start and finish, raster start and finish), all on the engine's
// monotonic clock, to tell which thread held a long gap: a late vsync or a
// long raster names the raster thread, ticks missing with timings present
// the UI isolate, both missing the platform thread. A `ui` line per tick
// gives the game's frame, the frame of the newest picture done, the
// versions of the UI models the screens show and the pictures painted,
// which time a menu's answer to a key or the pointer. A `mem` line a
// second counts the resources that a long menu session could leak
// (resource_log.dart).
import 'dart:async';
import 'dart:developer' show Timeline;
import 'dart:io';
import 'dart:ui' show FramePhase, FrameTiming;

import 'resource_log.dart';

class FrameLog {
  FrameLog._(this._out) {
    // The UI isolate's event loop: a 2 ms heartbeat, a line when it comes
    // over 10 ms late (the loop was held: Dart or the thread under it).
    var last = Timeline.now;
    Timer.periodic(const Duration(milliseconds: 2), (_) {
      final now = Timeline.now;
      if (now - last > 10000) {
        _out.writeStringSync('stall $last ${(now - last) / 1000}\n');
      }
      last = now;
    });
    startResourceLog(_out);
  }

  /// The process's one log, which the main menu and every session write.
  static final FrameLog? shared = open();

  /// A line of [what] happening now, such as a backdrop's first picture.
  // alloc-cold: a diagnostic run's log only
  void note(String what) =>
      _out.writeStringSync('note ${Timeline.now} $what\n');

  /// The log, when MCSM_FRAME_LOG names a file; null otherwise.
  static FrameLog? open() => switch (Platform.environment['MCSM_FRAME_LOG']) {
    final String path when path.isNotEmpty => FrameLog._(
      File(path).openSync(mode: FileMode.write),
    ),
    _ => null,
  };

  final RandomAccessFile _out;

  // alloc-cold: a diagnostic run's log only
  void tick(Duration vsync, double gameTime, String how) =>
      _out.writeStringSync(
        'tick ${Timeline.now} ${vsync.inMicroseconds} '
        '${gameTime.toStringAsFixed(4)} $how\n',
      );

  // alloc-cold: a diagnostic run's log only
  void ui(int frame, int done, int shown, int painted) =>
      _out.writeStringSync('ui ${Timeline.now} $frame $done $shown $painted\n');

  // alloc-cold: a diagnostic run's log only
  void timings(List<FrameTiming> ts) {
    for (final t in ts) {
      _out.writeStringSync(
        'timing ${t.timestampInMicroseconds(FramePhase.vsyncStart)} '
        '${t.timestampInMicroseconds(FramePhase.buildStart)} '
        '${t.timestampInMicroseconds(FramePhase.buildFinish)} '
        '${t.timestampInMicroseconds(FramePhase.rasterStart)} '
        '${t.timestampInMicroseconds(FramePhase.rasterFinish)} '
        '${t.frameNumber}\n',
      );
    }
  }
}
