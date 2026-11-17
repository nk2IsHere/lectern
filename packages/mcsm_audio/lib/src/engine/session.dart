import 'engine.dart';

/// An [AudioCommand] as one JSON object (a session log line's `c`), for
/// replaying a run's audio offline (tool/session_levels.dart).
Map<String, Object?> commandToJson(AudioCommand c) => switch (c) {
  StartEvent(
    :final id,
    :final path,
    :final seek,
    :final voice,
    :final resync,
  ) =>
    {
      'op': 'start',
      'id': id,
      'path': path,
      if (seek != 0) 'seek': seek,
      'voice': ?voice,
      'resync': ?resync,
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
  StopChannel(:final id, :final immediate) => {
    'op': 'stopChannel',
    'id': id,
    if (immediate) 'immediate': true,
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
  StartSnapshot(:final id, :final path) => {
    'op': 'snapshot',
    'id': id,
    'path': path,
  },
  SetSnapshotParameter(:final id, :final name, :final value) => {
    'op': 'snapshotParam',
    'id': id,
    'name': name,
    'value': value,
  },
  StopSnapshot(:final id) => {'op': 'stopSnapshot', 'id': id},
};

/// The command [commandToJson] wrote.
AudioCommand commandFromJson(Map<String, Object?> j) {
  final id = j['id']! as int;
  double d(String k) => (j[k]! as num).toDouble();
  return switch (j['op']) {
    'start' => StartEvent(
      id,
      j['path']! as String,
      seek: (j['seek'] as num?)?.toDouble() ?? 0,
      voice: j['voice'] as String?,
      resync: (j['resync'] as num?)?.toDouble(),
    ),
    'param' => SetParameter(id, j['name']! as String, d('value')),
    'volume' => SetVolume(id, d('value')),
    'stopChannel' => StopChannel(id, immediate: j['immediate'] == true),
    'paused' => SetPaused(id, j['value']! as bool),
    'stop' => StopEvent(id, fade: j['fade']! as bool),
    'spatial' => SetSpatial(id, d('azimuth'), d('distance'), d('cone')),
    'snapshot' => StartSnapshot(id, j['path']! as String),
    'snapshotParam' => SetSnapshotParameter(
      id,
      j['name']! as String,
      d('value'),
    ),
    'stopSnapshot' => StopSnapshot(id),
    final op => throw FormatException('unknown audio command $op'),
  };
}
