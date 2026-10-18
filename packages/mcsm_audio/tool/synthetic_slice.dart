/// Writes a small made-up slice for the native mixer's parity check where no
/// game data exists (CI): one bank whose events cover the instrument kinds
/// (single, multi, programmer, looping), parameter automation, modulators,
/// a 3D panner and distance, and a mixer graph with buses, a return, a
/// sidechain and every DSP type; the waveforms and voice lines are raw
/// 48 kHz float32 files (`.f32`, read as they are by tool/native_parity.dart).
/// The waveforms use lib/src/libm.dart's `sin`, so every platform writes the
/// same files and the session's render has one checksum everywhere
/// (.github/workflows/native.yml).
///
/// usage: `dart run tool/synthetic_slice.dart <out dir>`, then
/// `dart run tool/native_parity.dart <out dir> <session dir>`
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_audio/src/libm.dart' as libm;

import '../test/support/event_json.dart';

void main(List<String> args) {
  final out = args.single;
  final bank = '$out/audio/banks/Synthetic';
  final voice = '$out/audio/voice';
  Directory(bank).createSync(recursive: true);
  Directory(voice).createSync(recursive: true);

  void pcm(
    String path,
    int frames,
    int channels,
    double Function(int i, int ch) f,
  ) {
    final b = Float32List(frames * channels);
    for (var i = 0; i < frames; i++) {
      for (var c = 0; c < channels; c++) {
        b[i * channels + c] = f(i, c);
      }
    }
    File(path).writeAsBytesSync(b.buffer.asUint8List());
  }

  // Deterministic noise (an LCG), so every platform writes the same files.
  var seed = 12345;
  double noise() {
    seed = (seed * 1103515245 + 12345) & 0x7fffffff;
    return seed / 0x7fffffff * 2 - 1;
  }

  pcm(
    '$bank/tone.f32',
    96000,
    1,
    (i, _) => 0.5 * libm.sin(2 * math.pi * 440 * i / 48000),
  );
  pcm(
    '$bank/chord.f32',
    72000,
    2,
    (i, c) => 0.3 * libm.sin(2 * math.pi * (c == 0 ? 330 : 495) * i / 48000),
  );
  pcm('$bank/noise.f32', 48000, 2, (i, c) => 0.25 * noise());
  pcm('$bank/click.f32', 4800, 1, (i, _) => i < 480 ? 1 - i / 480 : 0);
  for (var v = 0; v < 3; v++) {
    pcm('$voice/line$v.f32', 36000 + v * 12000, 1, (i, _) {
      final t = i / 48000;
      return 0.6 * libm.sin(2 * math.pi * (200 + 150 * v + 300 * t) * t);
    });
  }

  Map<String, Object?> stereo(Map<String, Object?> single) =>
      single..['waveform'] = {...(single['waveform'] as Map), 'channels': 2};
  Map<String, Object?> dsp(
    String guid,
    int type, [
    Map<int, double> values = const {},
    int count = 0,
  ]) => {
    'guid': guid,
    'kind': 'builtin',
    'dspType': type,
    'bypass': false,
    'prefader': false,
    'parameters': [
      for (var i = 0; i < count; i++) {'type': 0, 'value': values[i] ?? 0.0},
    ],
  };
  // PAN in surround mode with a full 3D blend: FMOD's defaults otherwise.
  const panDefaults = [
    1.0,
    0,
    0,
    360,
    0,
    0,
    1,
    60,
    0,
    255,
    0,
    0,
    1,
    20,
    0,
    0,
    0,
    0,
    0,
    0,
    3,
  ];
  final pan3d = dsp('fx-pan3d', 27, {
    for (final (i, v) in panDefaults.indexed) i: v.toDouble(),
    0: 2,
    17: 1,
  }, panDefaults.length);
  Map<String, Object?> bus(
    String guid,
    String kind,
    String? output,
    List<Map<String, Object?>> effects, {
    double volume = 0,
  }) => {
    'guid': guid,
    'kind': kind,
    'output': output,
    'outputPath': null,
    'volume': volume,
    'pitch': 0.0,
    'effects': effects,
    'sends': <Object?>[],
    'properties': <Object?>[],
  };
  final level = parameter('level');
  final events = [
    event(
      'event:/Synth/Tone',
      outputPath: 'bus:/SFX',
      placements: [
        placed(
          single('tone.f32', frames: 96000, loopCount: -1),
          start: 0,
          length: 96000,
        ),
        placed(single('click.f32', frames: 4800), start: 24000, length: 4800),
      ],
      masterEffects: [dsp('fx-trem', 22), dsp('fx-flange', 8), pan3d],
      masterProperties: [
        prop(
          0,
          mapping: volumeMap,
          automation: [
            byParameter('level', [curvePoint(0, -42), curvePoint(1, 0, 0.5)]),
          ],
        ),
      ],
      parameters: [level, parameter('distance', maximum: 30)..['type'] = 1],
    ),
    event(
      'event:/Synth/Noise',
      outputPath: 'bus:/Music',
      placements: [
        placed(
          multi([
            stereo(single('noise.f32')),
            stereo(single('chord.f32', frames: 72000)),
          ]),
          start: 0,
          length: 72000,
          timelocked: false,
        ),
      ],
      masterEffects: [dsp('fx-dist', 9), dsp('fx-hp', 5), dsp('fx-pan', 27)],
      masterProperties: [
        prop(
          0,
          mapping: volumeMap,
          modulators: [
            {'type': 'random', 'minimum': -6.0, 'maximum': 0.0},
            {
              'type': 'ahdsr',
              'initial': -42.0,
              'peak': 0.0,
              'sustain': -6.0, //
              'attack': 0.2, 'hold': 0.1, 'decay': 0.3, 'release': 0.25,
            },
          ],
        ),
      ],
      tempo: 96,
    ),
    event(
      'event:/Synth/Pitched',
      outputPath: 'bus:/SFX',
      placements: [
        placed(
          single('chord.f32', frames: 72000, pitch: 3),
          start: 0,
          length: 60000,
        ),
      ],
      masterEffects: [dsp('fx-eq', 12), dsp('fx-echo', 6)],
    ),
    // Polyphony (docs/formats/fmod-bank.md "Polyphony"): an event that
    // steals its oldest instance and one that refuses past two; a
    // scatterer stealing its oldest spawn; an async multi re-triggered by a
    // loop past its own polyphony (stealing, then refusing).
    for (final (name, behaviour) in [('PolySteal', 2), ('PolyFail', 0)])
      event(
          'event:/Synth/$name',
          outputPath: 'bus:/SFX',
          placements: [
            placed(single('chord.f32', frames: 72000), start: 0, length: 72000),
          ],
        )
        ..['maxPolyphony'] = 2
        ..['polyphonyLimitBehavior'] = behaviour,
    event(
      'event:/Synth/SpawnSteal',
      outputPath: 'bus:/SFX',
      placements: [
        placed(
          {
            ...multi([single('chord.f32', frames: 72000)]),
            'guid': 'scatter-steal',
            'kind': 'scatterer',
            'playMode': 0,
            'spawnIntervalMin': 0.15,
            'spawnIntervalMax': 0.3,
            'spawnCount': 0,
            'maxSpawnPolyphony': 1,
            'spawnPolyphonyLimitBehavior': 2,
          },
          start: 0,
          length: 96000,
          timelocked: false,
        ),
      ],
    ),
    for (final (name, behaviour) in [('InstSteal', 2), ('InstFail', 0)])
      event(
        'event:/Synth/$name',
        outputPath: 'bus:/Music',
        placements: [
          placed(
            {
              ...multi([single('tone.f32', frames: 96000)]),
              'guid': 'multi-$name',
              'maxPolyphony': 1,
              'polyphonyLimitBehavior': behaviour,
            },
            start: 0,
            length: 4800,
            timelocked: false,
          ),
          placed(single('click.f32', frames: 4800), start: 9600, length: 2400),
        ],
        transitions: [
          transition(kind: 'loop', start: 12000, end: 12000, destination: 0),
        ],
      ),
    // The event cone angle (an automatic parameter, type 2) on the volume.
    event(
      'event:/Synth/Cone',
      outputPath: 'bus:/SFX',
      placements: [
        placed(single('tone.f32', frames: 96000), start: 0, length: 96000),
      ],
      masterProperties: [
        prop(
          0,
          mapping: volumeMap,
          automation: [
            byParameter('cone', [curvePoint(0, 0), curvePoint(180, -30)]),
          ],
        ),
      ],
      parameters: [parameter('cone', maximum: 180)..['type'] = 2],
    ),
    for (final path in [
      'event:/Langs/Character 2D',
      'event:/Langs/Character 2D_Side',
    ])
      event(
        path,
        outputPath: 'bus:/Voice',
        placements: [
          placed(programmer(), start: 0, length: 48000, timelocked: false),
        ],
      ),
  ];
  final mixer = {
    'buses': [
      bus('bus-master', 'MBUS', null, [dsp('fx-limit', 11)]),
      bus('bus-sfx', 'GBUS', 'bus-master', [
        dsp('fx-lp', 3),
        dsp('fx-comp', 18),
        dsp('fx-3eq', 28),
        {
          'guid': 'fx-send',
          'kind': 'send',
          'returnBus': 'bus-verb',
          'returnPath': 'bus:/Verb',
          'level': -6.0,
        },
      ]),
      bus('bus-music', 'GBUS', 'bus-master', [
        dsp('fx-comp-music', 18),
      ], volume: -3),
      bus('bus-voice', 'GBUS', 'bus-master', [
        {
          'guid': 'fx-tap',
          'kind': 'sidechain',
          'active': true,
          'targets': ['fx-comp', 'fx-comp-music'],
        },
      ]),
      bus('bus-verb', 'RBUS', 'bus-master', [dsp('fx-verb', 19)]),
    ],
  };
  File(
    '$bank/events.json',
  ).writeAsStringSync(jsonEncode({'events': events, 'mixer': mixer}));
  File('$out/audio/events.json').writeAsStringSync(
    jsonEncode({
      'bus-master': 'bus:/',
      'bus-sfx': 'bus:/SFX',
      'bus-music': 'bus:/Music',
      'bus-voice': 'bus:/Voice',
      'bus-verb': 'bus:/Verb',
    }),
  );
  stdout.writeln('synthetic slice: $out (${events.length} events)');
}
