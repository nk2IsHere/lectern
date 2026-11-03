// The audio bridge's event starts and stops as runtime-log lines (debug_run
// and the treasure room's data test), as the S2 harness logs FMOD's.
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show EventLog;

/// The bridge's starts and stops as runtime-log lines.
class BridgeLog implements AudioSink {
  BridgeLog(this.log);
  final EventLog log;

  /// Each started instance's event path (a restored run takes the original's).
  final paths = <int, String>{};

  @override
  void command(AudioCommand c, {double? at}) {
    final t = at ?? 0;
    switch (c) {
      case StartEvent(:final id, :final path):
        paths[id] = path;
        _add(t, path, 'start');
      case StartSnapshot(:final id, :final path):
        paths[id] = path;
        _add(t, path, 'start');
      case StopEvent(:final id):
        _add(t, paths[id] ?? '$id', 'stop');
      // StopChannel lets a one-shot with less than 0.5 s left ring out,
      // with no FMOD stop (formats/telltale/sound-runtime.md): its own
      // state, which the comparison leaves out.
      case StopChannel(:final id):
        _add(t, paths[id] ?? '$id', 'stopchannel');
      case StopSnapshot(:final id):
        _add(t, paths[id] ?? '$id', 'stop');
      default:
    }
  }

  void _add(double t, String path, String state) => log.lines.add({
    't': t,
    'type': 'sound',
    'event': path,
    'state': state,
    'bridge': true,
  });
}
