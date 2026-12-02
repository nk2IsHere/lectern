@Tags(['slicedata'])
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import 'support/slice.dart';

class _Noise implements PcmSource {
  _Noise(this.frames, this.channels, this.sampleRate);
  @override
  final int frames, channels, sampleRate;
  final _r = math.Random(3);
  @override
  int read(Float32List out, int frame, int count) {
    if (frame < 0 || frame >= frames) return 0;
    final n = math.min(count, frames - frame);
    for (var i = 0; i < n * channels; i++) {
      out[i] = 0.3 * (_r.nextDouble() * 2 - 1);
    }
    return n;
  }
}

void main() {
  final skip = (overlayGameFile(slicePath, 'manifest.json') != null)
      ? false
      : 'no slice at $slicePath';

  test('the Master Bank mixer builds: 84 GBUS, 2 RBUS, 1 MBUS, 9 VCAs, 4 '
      'sidechains; every event\'s input bus output is a mixer bus', () {
    final a = SliceAudio.load(slicePath);
    final mixer = a.mixerBank!.mixer!;
    expect((mixer['vcas'] as List).length, 9);
    expect((mixer['sidechains'] as List).length, 4);
    final g = a.mixer();
    final kinds = <String, int>{};
    for (final b in (mixer['buses'] as List).cast<Map>()) {
      final k = b['kind'] as String;
      kinds[k] = (kinds[k] ?? 0) + 1;
    }
    expect(kinds, {'GBUS': 84, 'RBUS': 2, 'MBUS': 1});
    expect(g.bus('bus:/')?.def.master, isTrue);
    final missing = <String>{};
    for (final b in a.banks) {
      for (final e in b.byPath.values) {
        final out = e.inputBus?.outputPath;
        if (out != null && g.bus(out) == null) missing.add(out);
      }
    }
    expect(missing, isEmpty);
    expect(g.problems, isEmpty, reason: '${g.problems}');
  }, skip: skip);

  test('jesseTreehouse opens the reverb sends; a voice line ducks nothing at '
      'threshold 0; the master stays under the limiter\'s ceiling', () {
    final a = SliceAudio.load(slicePath);
    final g = a.mixer();
    final p = a.player((w) => _Noise(w.frames, w.channels, w.rate));
    final snap = g.startMixState('snapshot:/101 Reverbs/jesseTreehouse')!;
    expect(snap.intensity, closeTo(0.995, 1e-6));
    p.start('event:/Langs/Character 2D', slot: _Noise(48000 * 3, 1, 44100));
    p.start(
      'event:/Common/Com SFX/Telltale custom SFX/Sword/sfx_sword_Wood_Hit_multi',
    );
    var peak = 0.0, verb = 0.0;
    for (var b = 0; b < 2 * 48000 ~/ 1024; b++) {
      final out = g.render(p.render(1024), 1024);
      for (final v in out) {
        expect(v.isFinite, isTrue);
        peak = math.max(peak, v.abs());
      }
      final r = g.bus('bus:/Reverb')!.output;
      for (final v in r) {
        verb = math.max(verb, v.abs());
      }
    }
    expect(20 * math.log(peak) / math.ln10, lessThanOrEqualTo(-2 + 1e-3));
    expect(
      verb,
      greaterThan(0),
      reason: 'jesseTreehouse sends into the reverb',
    );
    expect(g.problems, isEmpty, reason: '${g.problems}');
  }, skip: skip);
}
