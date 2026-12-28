import 'package:prismarine_audio/prismarine_audio.dart';
import 'sound_rules.dart';

/// An [AudioCommand] as one JSON object (a session log line's `c`), for
/// replaying a run's audio offline (tool/session_levels.dart).
Map<String, Object?> commandToJson(AudioCommand c) => switch (c) {
  StartEvent(:final id, :final path, :final seek, :final sound, :final late) =>
    {
      'op': 'start',
      'id': id,
      'path': path,
      if (seek != 0) 'seek': seek,
      'voice': ?sound,
      'resync': ?late,
      if (c.aside) 'aside': true,
    },
  SetParameter(:final id, :final name, :final value) => {
    'op': 'param',
    'id': id,
    'name': name,
    'value': value,
  },
  SetVolume(:final id, :final volume) => {
    'op': 'volume',
    'id': id,
    'value': volume,
  },
  StopEvent(:final id, :final fade, :final viaParameter, :final keepTail)
      when isChannelStop(c) =>
    {
      'op': 'stopChannel',
      'id': id,
      if (!fade) 'immediate': true,
      if (fade && viaParameter == null) 'noTrigger': true,
      if (keepTail != channelTail) 'tail': keepTail,
    },
  SetPaused(:final id, :final paused) => {
    'op': 'paused',
    'id': id,
    'value': paused,
  },
  StopEvent(:final id, :final fade) => {'op': 'stop', 'id': id, 'fade': fade},
  SetSpatial(:final id, :final azimuth, :final distance, :final cone) => {
    'op': 'spatial',
    'id': id,
    'azimuth': azimuth,
    'distance': distance,
    'cone': cone,
  },
  StartMixState(:final id, :final path) => {
    'op': 'snapshot',
    'id': id,
    'path': path,
  },
  SetMixStateParameter(:final id, :final name, :final value) => {
    'op': 'snapshotParam',
    'id': id,
    'name': name,
    'value': value,
  },
  StopMixState(:final id) => {'op': 'stopSnapshot', 'id': id},
};

/// The command [commandToJson] wrote.
AudioCommand commandFromJson(Map<String, Object?> j) {
  final id = j['id']! as int;
  double d(String k) => (j[k]! as num).toDouble();
  return switch (j['op']) {
    'start' when j['aside'] == true => StartEvent(
      id,
      j['path']! as String,
      seek: (j['seek'] as num?)?.toDouble() ?? 0,
      sound: j['voice'] as String?,
      late: (j['resync'] as num?)?.toDouble(),
      aside: true,
    ),
    'start' => startChannel(
      id,
      j['path']! as String,
      seek: (j['seek'] as num?)?.toDouble() ?? 0,
      voice: j['voice'] as String?,
      resync: (j['resync'] as num?)?.toDouble(),
    ),
    'param' => SetParameter(id, j['name']! as String, d('value')),
    'volume' => channelVolume(id, d('value')),
    'stopChannel' => stopChannel(
      id,
      immediate: j['immediate'] == true,
      trigger: j['noTrigger'] != true,
      tail: (j['tail'] as num?)?.toDouble() ?? channelTail,
    ),
    'paused' => SetPaused(id, j['value']! as bool),
    'stop' => StopEvent(id, fade: j['fade']! as bool),
    'spatial' => SetSpatial(id, d('azimuth'), d('distance'), d('cone')),
    'snapshot' => StartMixState(id, j['path']! as String),
    'snapshotParam' => SetMixStateParameter(
      id,
      j['name']! as String,
      d('value'),
    ),
    'stopSnapshot' => StopMixState(id),
    final op => throw FormatException('unknown audio command $op'),
  };
}
