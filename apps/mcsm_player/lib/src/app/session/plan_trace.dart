// MCSM_FRAME_LOG runs: where a plan's wait goes between the UI's request
// and its arrival (`render.awaitPlan`), on the frame log's clock
// (Timeline.now, one monotonic clock for every isolate of the process).
// The build isolate writes `<MCSM_FRAME_LOG>.build`: each message it
// handled for over a millisecond (`msg <kind> <start> <us>`, the snapshots
// it applied, warm-ups and listings ahead) and each plan's stages (`build
// <id> <received> <built> <encoded> <sent>`); the UI's side goes to the
// player's log (`plan-ask`, `plan-recv <id> <received> <decoded>`).
import 'dart:developer' show Timeline;
import 'dart:io';

// alloc-cold: diagnostic runs only (MCSM_FRAME_LOG).
final class PlanTrace {
  PlanTrace._(this._out);

  /// The build isolate's trace, when MCSM_FRAME_LOG names a file.
  static PlanTrace? open() => switch (Platform.environment['MCSM_FRAME_LOG']) {
    final String path when path.isNotEmpty => PlanTrace._(
      File('$path.build').openSync(mode: FileMode.write),
    ),
    _ => null,
  };

  /// Whether the UI side traces its plans.
  static final on = Platform.environment['MCSM_FRAME_LOG'] != null;

  final RandomAccessFile _out;

  static int get now => Timeline.now;

  /// A message of [kind] handled from [start] on, when it took over 1 ms.
  void message(String kind, int start) {
    final us = Timeline.now - start;
    if (us > 1000) _out.writeStringSync('msg $kind $start $us\n');
  }

  /// Plan [id]'s stages on the build isolate.
  void build(int id, int received, int built, int encoded, int sent) =>
      _out.writeStringSync('build $id $received $built $encoded $sent\n');
}
