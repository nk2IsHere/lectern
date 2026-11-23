/// Builders for the slice's `events.json` shapes (fmod_bank `resolveEvents`),
/// for tests.
library;

import 'dart:typed_data';

import 'package:mcsm_audio/mcsm_audio.dart';

const master = 'm0000000-0000-0000-0000-000000000000';

/// The fader MAP every S1 volume PROP carries (UI → dB).
const volumeMap = [
  [-42.0, -80.0], [-39.0, -60.0], [-36.0, -50.0], [-32.0, -40.0], //
  [-27.0, -30.0], [-20.0, -20.0], [-10.0, -10.0], [0.0, 0.0], [10.0, 10.0],
];

Map<String, Object?> waveform(String file, {int frames = 48000}) => {
  'guid': 'w-$file',
  'fsb': 0,
  'subsound': 0,
  'name': file,
  'frames': frames,
  'rate': 48000,
  'channels': 1,
  'file': file,
};

Map<String, Object?> single(
  String file, {
  int frames = 48000,
  String bus = master,
  double volume = 0,
  double pitch = 0,
  int loopCount = 0,
  int flags = 0,
  List<Map<String, Object?>> properties = const [],
}) => {
  'guid': 'i-$file-$bus',
  'kind': 'single',
  'volume': volume,
  'pitch': pitch,
  'loopCount': loopCount,
  'flags': flags,
  'output': {'bus': bus, 'channelLayout': 0, 'channelMask': 0},
  'properties': properties,
  'waveform': waveform(file, frames: frames),
};

Map<String, Object?> multi(
  List<Map<String, Object?>> entries, {
  String bus = master,
  int playMode = 2,
  List<Map<String, Object?>> properties = const [],
}) => {
  'guid': 'multi-${entries.length}-$bus',
  'kind': 'multi',
  'volume': 0.0,
  'pitch': 0.0,
  'loopCount': 0,
  'flags': 0,
  'output': {'bus': bus, 'channelLayout': 0, 'channelMask': 0},
  'properties': properties,
  'playlist': {
    'playMode': playMode,
    'selectionMode': 1,
    'entries': [
      for (final e in entries) {'weight': 1.0, 'instrument': e},
    ],
  },
};

Map<String, Object?> programmer({String bus = master}) => {
  'guid': 'prog-$bus',
  'kind': 'programmer',
  'volume': 0.0,
  'pitch': 0.0,
  'loopCount': 0,
  'flags': 0,
  'output': {'bus': bus, 'channelLayout': 0, 'channelMask': 0},
  'properties': <Object?>[],
  'name': 'Language Resource',
};

Map<String, Object?> placed(
  Map<String, Object?> instrument, {
  required int start,
  required int length,
  bool timelocked = true,
}) => {
  'start': start,
  'length': length,
  'timelocked': timelocked,
  'instrument': instrument,
};

Map<String, Object?> curvePoint(double x, double y, [double shape = 0]) => {
  'x': x,
  'y': y,
  'shape': shape,
  'type': 0,
};

Map<String, Object?> byParameter(
  String name,
  List<Map<String, Object?>> curve,
) => {
  'input': {'kind': 'parameter', 'guid': 'p-$name', 'name': name},
  'curve': curve,
};

Map<String, Object?> prop(
  int index, {
  List<List<double>>? mapping,
  List<Map<String, Object?>> automation = const [],
  List<Map<String, Object?>> modulators = const [],
}) => {
  'index': index,
  'name': index == 0 ? 'volume' : (index == 1 ? 'pitch' : null),
  'method': 2,
  'type': index == 0 ? 1 : 0,
  'mapping': mapping,
  'automation': automation,
  'modulators': modulators,
};

Map<String, Object?> track(
  String guid, {
  double volume = 0,
  List<Map<String, Object?>> properties = const [],
}) => {
  'guid': guid,
  'kind': 'GBUS',
  'output': master,
  'outputPath': null,
  'volume': volume,
  'pitch': 0.0,
  'effects': <Object?>[],
  'sends': <Object?>[],
  'properties': properties,
};

Map<String, Object?> parameter(
  String name, {
  double minimum = 0,
  double maximum = 1,
  double defaultValue = 0,
  List<Map<String, Object?>> instruments = const [],
}) => {
  'guid': 'p-$name',
  'name': name,
  'type': 0,
  'minimum': minimum,
  'maximum': maximum,
  'defaultValue': defaultValue,
  'velocity': 0.0,
  'seekSpeed': 0.0,
  'controllers': 0,
  'properties': <Object?>[],
  'instruments': instruments,
};

Map<String, Object?> transition({
  required String kind,
  required int start,
  required int end,
  required int destination,
  String? parameter,
  double minimum = 0,
  double maximum = 1,
  int unit = 0,
  int multiplier = 0,
}) => {
  'guid': 't-$kind-$start-$end',
  'kind': kind,
  'start': start,
  'end': end,
  'destination': 'marker-$destination',
  'destinationPosition': destination,
  'condition': parameter == null
      ? null
      : {'parameter': 'p-$parameter', 'minimum': minimum, 'maximum': maximum},
  'quantization': {'unit': unit, 'multiplier': multiplier},
  'chancePercent': 100.0,
  'flags': 0,
  'legacyBool': kind == 'transition' && start == end,
  'transitionTimeline': null,
};

Map<String, Object?> event(
  String path, {
  List<Map<String, Object?>> placements = const [],
  List<Map<String, Object?>> tracks = const [],
  List<Map<String, Object?>> masterProperties = const [],
  List<Map<String, Object?>> masterEffects = const [],
  int masterLayout = 3,
  List<Map<String, Object?>> parameters = const [],
  List<Map<String, Object?>> transitions = const [],
  double tempo = 120,
  String outputPath = 'bus:/Test',
}) {
  var end = 0;
  for (final p in placements) {
    final e = (p['start'] as int) + (p['length'] as int);
    if (e > end) end = e;
  }
  return {
    'guid': 'e-$path',
    'path': path,
    'kind': 'event',
    'referencedBy': 0,
    'inputBus': {
      'guid': 'ib-$path',
      'kind': 'IBUS',
      'output': 'out',
      'outputPath': outputPath,
      'volume': 0.0,
      'pitch': 0.0,
      'effects': <Object?>[],
      'sends': <Object?>[],
      'properties': <Object?>[],
    },
    'masterTrack': {
      'guid': master,
      'kind': 'MBUS',
      'volume': 0.0,
      'pitch': 0.0,
      'inputChannelLayout': masterLayout,
      'effects': masterEffects,
      'sends': <Object?>[],
      'properties': masterProperties,
    },
    'tracks': tracks,
    'returns': <Object?>[],
    'properties': <Object?>[],
    'parameters': parameters,
    'timeline': {
      'guid': 'tl-$path',
      'instruments': placements,
      'end': end,
      'markers': <Object?>[],
      'tempoMarkers': [
        {
          'guid': 'tempo',
          'timeSignatureA': 4,
          'timeSignatureB': 4,
          'position': 0,
          'tempo': tempo,
        },
      ],
      'legacyU32s': <Object?>[],
      'transitions': transitions,
    },
  };
}

/// A bank of [events] whose waveforms come from [samples] (by file name).
EventPlayer player(
  List<Map<String, Object?>> events,
  Map<String, PcmSource> samples, {
  int seed = 1,
  int formatVersion = 0x3F,
}) => EventPlayer(
  eventsOf([
    EventBank.fromJson(
      {'events': events},
      name: 'Test',
      formatVersion: formatVersion,
    ),
  ]),
  (w) => samples[fmodWaveformFile(w)],
  seed: seed,
  defaultBus: fmodRootBus,
);

/// [frames] of a constant [value] (48 kHz; stereo unless [mono]: a mono
/// source upmixes at 0.7071 into the fixtures' stereo buses).
PcmSource constant(double value, int frames, {bool mono = false}) =>
    MemoryPcmSource(
      Float32List(frames * (mono ? 1 : 2))
        ..fillRange(0, frames * (mono ? 1 : 2), value),
      channels: mono ? 1 : 2,
      sampleRate: 48000,
    );

/// A stereo ramp: frame i holds i / [frames].
PcmSource ramp(int frames) => MemoryPcmSource(
  Float32List.fromList([
    for (var i = 0; i < frames; i++) ...[i / frames, i / frames],
  ]),
  channels: 2,
  sampleRate: 48000,
);

/// Renders [instance] for [frames] in blocks of [block]; left channel.
List<double> renderLeft(
  EventInstance instance,
  int frames, {
  int block = 1024,
}) {
  final out = <double>[];
  final buf = Float32List(block * 2);
  for (var at = 0; at < frames; at += block) {
    final n = frames - at < block ? frames - at : block;
    buf.fillRange(0, buf.length, 0);
    instance.render(buf, n);
    for (var i = 0; i < n; i++) {
      out.add(buf[i * 2]);
    }
  }
  return out;
}
