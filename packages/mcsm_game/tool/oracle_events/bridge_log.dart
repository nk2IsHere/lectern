// The audio bridge's event starts and stops as runtime-log lines (debug_run
// and the treasure room's data test), as the S2 harness logs FMOD's.
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show EventLog;

/// The bridge's starts and stops as runtime-log lines; with [values] also
/// its volumes, parameters and 3D values (`sound_value` lines), as the
/// harness's `fmod` events log the exe's.
class BridgeLog implements AudioSink {
  BridgeLog(this.log, {this.values = false});
  final EventLog log;
  final bool values;

  /// Each started instance's event path (a restored run takes the original's).
  final paths = <int, String>{};

  @override
  void command(AudioCommand c, {double? at}) {
    final t = at ?? 0;
    switch (c) {
      case StartEvent(:final id, :final path):
        paths[id] = path;
        _add(t, path, 'start');
      case StartMixState(:final id, :final path):
        paths[id] = path;
        _add(t, path, 'start');
      // StopChannel lets a one-shot with less than 0.5 s left ring out,
      // with no FMOD stop (formats/telltale/sound-runtime.md): its own
      // state, which the comparison leaves out.
      case StopEvent(:final id) when isChannelStop(c):
        _add(t, paths[id] ?? '$id', 'stopchannel');
      case StopEvent(:final id):
        _add(t, paths[id] ?? '$id', 'stop');
      case StopMixState(:final id):
        _add(t, paths[id] ?? '$id', 'stop');
      case SetVolume(:final id, :final volume) when values:
        _value(t, id, 'volume', {'value': volume});
      case SetParameter(:final id, :final name, :final value) when values:
        _value(t, id, 'param', {'name': name, 'value': value});
      case SetMixStateParameter(:final id, :final name, :final value)
          when values:
        _value(t, id, 'param', {'name': name, 'value': value});
      case SetSpatial(:final id, :final azimuth, :final distance) when values:
        _value(t, id, 'spatial', {'azimuth': azimuth, 'distance': distance});
      default:
    }
  }

  void _value(double t, int id, String op, Map<String, Object?> v) =>
      log.lines.add({
        't': t,
        'type': 'sound_value',
        'event': paths[id] ?? '$id',
        'op': op,
        ...v,
      });

  void _add(double t, String path, String state) => log.lines.add({
    't': t,
    'type': 'sound',
    'event': path,
    'state': state,
    'bridge': true,
  });
}
