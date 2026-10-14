@Tags(['oracle'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_audio_out/mcsm_audio_out.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

/// Renders our side of the SP3d oracle cases (research/2026-10-10/sp3d/
/// oracle/README.md "Measurements") to the drive for compare.py.
final slice =
    Platform.environment['MCSM_SLICE'] ??
    mcsmPath('converted/s1/slices/adv_forestTreehouse');
final out = mcsmPath('reports/3d/ours');

void render(
  String name,
  double seconds,
  String event, {
  String? voice,
  Map<String, double> params = const {},
  String? snapshot,
  double? snapshotIntensity,
}) {
  final audio = SliceAudio.load(slice);
  final samples = SliceSamples(slice);
  final e = AudioEngine(
    audio.banks,
    audio.mixer(),
    samples.waveform,
    voices: samples.voice,
  );
  if (snapshot != null) {
    e.apply(StartSnapshot(100, snapshot));
    if (snapshotIntensity != null) {
      e.apply(SetSnapshotParameter(100, 'Intensity', snapshotIntensity));
    }
  }
  e.apply(StartEvent(1, event, voice: voice));
  for (final MapEntry(:key, :value) in params.entries) {
    e.apply(SetParameter(1, key, value));
  }
  final w = WavWriter('$out/$name.wav');
  for (var i = 0; i < seconds * 48000 ~/ 1024; i++) {
    w.add(e.render(1024));
  }
  w.close();
  expect(e.problems, isEmpty, reason: '$name: ${e.problems}');
}

void main() {
  final skip =
      !File('$slice/manifest.json').existsSync() ||
      !Directory(out).existsSync();

  test('oracle cases', () {
    const music = 'event:/Music/101/mus_autoChickenFarm';
    for (final v in ['1', '0.75', '0.5']) {
      render('e2_$v', 7, music, params: {'track 1 vol': double.parse(v)});
    }
    const temple =
        'event:/101 AMB/16_env_templeHubInterior/AMB_templeHubInterior';
    for (final v in ['0', '0.3', '0.6']) {
      render('e3_$v', 6, temple, params: {'Location': double.parse(v)});
    }
    const rain = 'event:/Common/Com AMB/Mojang source amb/source_weather_rain1';
    render('e6_none', 2.5, rain);
    for (final i in ['50', '25']) {
      render(
        'e6_$i',
        2.5,
        rain,
        snapshot: 'snapshot:/Gen Mix Snapshots/SFX Mix Vol',
        snapshotIntensity: double.parse(i),
      );
    }
    render(
      'e0_sword',
      2,
      'event:/Common/Com SFX/Telltale custom SFX/Sword/sfx_sword_swing_swish_wood',
    );
    render('e7_voice', 9, 'event:/Langs/Character 2D', voice: '367345665.mp3');
    // The sword multi 12 times, 2 s apart (random takes: compared as
    // distributions).
    final audio = SliceAudio.load(slice);
    final samples = SliceSamples(slice);
    final e = AudioEngine(
      audio.banks,
      audio.mixer(),
      samples.waveform,
      seed: 7,
    );
    for (var k = 0; k < 12; k++) {
      e.schedule(
        StartEvent(
          k + 1,
          'event:/Common/Com SFX/Telltale custom SFX/Sword/sfx_sword_swing_swish_wood',
        ),
        at: k * 96000,
      );
    }
    final w = WavWriter('$out/e8_sword12.wav');
    for (var i = 0; i < 26 * 48000 ~/ 1024; i++) {
      w.add(e.render(1024));
    }
    w.close();
  }, skip: skip);

  test('oracle cases: a body hit under jesseTreehouse at 0/30/100 (D1 runs it '
      'at 30 throughout)', () {
    const hit =
        'event:/Common/Com SFX/Telltale custom SFX/Body/imp_Body_Hits_05';
    render('e9_none', 4, hit);
    for (final i in ['30', '100']) {
      render(
        'e9_$i',
        4,
        hit,
        snapshot: 'snapshot:/101 Reverbs/jesseTreehouse',
        snapshotIntensity: double.parse(i),
      );
    }
  }, skip: skip);
}
