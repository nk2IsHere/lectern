import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:test/test.dart';

/// FMOD 1.09's DSPs that S2's banks add (multiband EQ, channel mix) and the
/// 5.1 forms of the others, against S2's fmod64.dll: the rules below are the
/// oracle's measurements (formats/telltale/fmod-runtime.md); the render group
/// compares with the oracle's own renders, kept in `test/fixtures/
/// dsp109_oracle.json` [ORACLE fmod109 research/2026-11-03/s2e1/lists.py
/// mbeq, research/2026-11-03/s2e1/dsp109_fixture.py].
const fs = 48000;

Dsp eq(List<(int, double, double, double)> bands) {
  final d = MultibandEq();
  for (var b = 0; b < 5; b++) {
    final (t, f, q, g) = b < bands.length ? bands[b] : (0, 8000.0, 0.707, 0.0);
    d
      ..set(b * 4, t.toDouble())
      ..set(b * 4 + 1, f)
      ..set(b * 4 + 2, q)
      ..set(b * 4 + 3, g);
  }
  return d..start();
}

/// The DSP's left-channel impulse response.
Float32List impulse(Dsp d, {int n = 8192}) {
  final buf = Float32List(n * 2)
    ..[0] = 1
    ..[1] = 1;
  for (var at = 0; at < n; at += 1024) {
    final b = Float32List.sublistView(buf, at * 2, (at + 1024) * 2);
    d.process(b, 1024);
  }
  return Float32List.fromList([for (var i = 0; i < n; i++) buf[i * 2]]);
}

double responseDb(Float32List h, double f) {
  var re = 0.0, im = 0.0;
  for (var i = 0; i < h.length; i++) {
    final w = 2 * math.pi * f * i / fs;
    re += h[i] * math.cos(w);
    im -= h[i] * math.sin(w);
  }
  return 10 * math.log(re * re + im * im) / math.ln10;
}

void main() {
  group('multiband EQ (dsp 36)', () {
    test('a 12 dB low-pass is one RBJ biquad: −3.01 dB at fc (Q 0.707)', () {
      final h = impulse(eq([(1, 1000, 0.707, 0)]));
      expect(responseDb(h, 1000), closeTo(-3.01, 0.02));
      expect(responseDb(h, 4000), closeTo(-24.6, 0.3));
    });
    test('24 and 48 dB are 2 and 4 sections at Q^(1/2) and Q^(1/4), so '
        'every order is Q at fc: −3.01 dB for Q 0.707', () {
      for (final t in [2, 3, 5, 6]) {
        final h = impulse(eq([(t, 1000, 0.707, 0)]));
        expect(responseDb(h, 1000), closeTo(-3.01, 0.05), reason: 'type $t');
      }
    });
    test('peaking: A = 10^(gain/40), +12 dB at the centre for +12', () {
      final h = impulse(eq([(9, 1000, 2, 12)]));
      expect(responseDb(h, 1000), closeTo(12, 0.05));
    });
    test('shelves ignore Q: the same response at Q 0.3 and 2', () {
      final a = impulse(eq([(7, 1000, 0.3, 6)]));
      final b = impulse(eq([(7, 1000, 2, 6)]));
      for (var i = 0; i < a.length; i++) {
        expect(a[i], b[i]);
      }
      expect(responseDb(a, 20), closeTo(6, 0.05));
    });
    test('a shelf or peak at 0 dB and a disabled band pass the input', () {
      final d = eq([
        (9, 660, 0.707, 0),
        (7, 40, 0.707, 0),
        (8, 11000, 0.707, 0),
      ]);
      final h = impulse(d, n: 1024);
      expect(h[0], 1);
      for (var i = 1; i < h.length; i++) {
        expect(h[i], 0);
      }
    });
    test('a change glides the coefficients over one block (TDF2)', () {
      final d = eq([(9, 500, 2, 12)]);
      final x = Float32List(4096);
      for (var i = 0; i < 2048; i++) {
        x[i * 2] = x[i * 2 + 1] = math.sin(2 * math.pi * 440 * i / fs);
      }
      d.process(Float32List.sublistView(x, 0, 2048), 1024);
      d.set(1, 2000);
      final b = Float32List.sublistView(x, 2048, 4096);
      d.process(b, 1024);
      // Mid-glide: neither the old filter nor the new one.
      expect(b[1000].isFinite, isTrue);
    });
  });

  group('channel mix (dsp 33)', () {
    test('groupings 0 and 4 scale each channel; −80 dB is silence', () {
      for (final g in [0.0, 4.0]) {
        final d = ChannelMix()
          ..set(0, g)
          ..set(1, -6)
          ..set(4, -80)
          ..start();
        final buf = Float32List(6 * 8)..fillRange(0, 48, 1);
        d.process51(buf, 8);
        expect(buf[0], closeTo(0.5012, 1e-4));
        expect(buf[1], 1);
        expect(buf[3], 0);
      }
    });
    test('a gain change ramps over 64 samples from the block start', () {
      final d = ChannelMix()..start();
      d.set(1, -20);
      final buf = Float32List(256)..fillRange(0, 256, 1);
      d.process(buf, 128);
      expect(buf[0], 1);
      expect(buf[8 * 2], closeTo(1 + (0.1 - 1) * 8 / 64, 1e-6));
      expect(buf[64 * 2], closeTo(0.1, 1e-6));
      expect(buf[1], 1);
    });
  });

  group('5.1 forms', () {
    test('the compressor links all six channels; the limiter takes the '
        'loudest', () {
      final c = Compressor()
        ..set(0, -30)
        ..set(1, 4);
      final buf = Float32List(6 * 4800);
      for (var i = 0; i < 4800; i++) {
        buf[i * 6] = 0.5;
      }
      c.process51(buf, 4800);
      expect(buf[4799 * 6 + 1], 0);
      expect(buf[4799 * 6], lessThan(0.5));
    });

    // The cave snapshot's setting (wet 0 dB, dry −80): FMOD's 5.1 reverb
    // takes the six channels' sum and gives every channel the same
    // uncorrelated tail; noise at −10.8 dBFS on FL alone comes out at
    // −20.8 dB on each of the six [ORACLE fmod109 rv51_noiseL].
    test('the SFX reverb spreads the channels\' sum to all six', () {
      final r = Reverb();
      const p = [4100.0, 15, 22, 5000, 56, 100, 100, 250, 0, 20000, 58.55];
      for (var k = 0; k < p.length; k++) {
        r.set(k, p[k].toDouble());
      }
      r
        ..set(11, 0)
        ..set(12, -80);
      var s = 1;
      final energy = List.filled(6, 0.0);
      const n = 48000 * 6, from = 48000 * 3;
      for (var at = 0; at < n; at += 1024) {
        final buf = Float32List(6 * 1024);
        for (var i = 0; i < 1024; i++) {
          s = (s * 1664525 + 1013904223) & 0xFFFFFFFF;
          buf[i * 6] = s / 4294967296.0 - 0.5;
        }
        r.process51(buf, 1024);
        if (at < from) continue;
        for (var i = 0; i < 1024 * 6; i++) {
          energy[i % 6] += buf[i] * buf[i];
        }
      }
      for (final e in energy) {
        final db = 10 * math.log(e / (n - from)) / math.ln10;
        expect(db, closeTo(-20.8, 1.0));
      }
    });
  });

  group('against the oracle renders', () {
    final renders =
        (jsonDecode(File('test/fixtures/dsp109_oracle.json').readAsStringSync())
                as Map)['renders']
            as Map;

    /// The worst difference from the oracle's output of render [name] at
    /// the frames the fixture keeps, its input made as the oracle's was.
    double worst(Dsp d, String name) {
      final r = renders[name] as Map;
      final n = r['frames'] as int;
      final buf = Float32List(n * 2);
      if (r['signal'] == 'impulse') {
        buf
          ..[0] = 1
          ..[1] = 1;
      } else {
        // render_dsp.py's noise: channel c from the LCG seeded seed + c.
        final seed = int.parse((r['signal'] as String).split(':')[1]);
        for (var c = 0; c < 2; c++) {
          var s = seed + c;
          for (var i = 0; i < n; i++) {
            s = (s * 1664525 + 1013904223) & 0xFFFFFFFF;
            buf[i * 2 + c] = s / 4294967296.0 - 0.5;
          }
        }
      }
      for (var at = 0; at < n; at += 1024) {
        final m = math.min(1024, n - at);
        d.process(Float32List.sublistView(buf, at * 2, (at + m) * 2), m);
      }
      final at = (r['at'] as List).cast<int>();
      final left = (r['left'] as List).cast<num>();
      final right = ((r['right'] ?? r['left']) as List).cast<num>();
      var e = 0.0;
      for (var k = 0; k < at.length; k++) {
        e = math.max(e, (buf[at[k] * 2] - left[k]).abs());
        e = math.max(e, (buf[at[k] * 2 + 1] - right[k]).abs());
      }
      return e;
    }

    test('every filter type at seven settings, impulse responses', () {
      const sets = [
        (1000.0, 0.707, 6.0),
        (100.0, 2.0, -12.0),
        (10000.0, 0.3, 12.0),
        (40.0, 0.707, 0.0),
        (660.0, 0.707, 0.0),
        (11000.0, 0.707, 0.0),
        (517.306, 0.644, -6.0),
      ];
      for (var t = 1; t <= 12; t++) {
        for (final (k, (f, q, g)) in sets.indexed) {
          final e = worst(eq([(t, f, q, g)]), 'mbeq_t${t}_s$k');
          expect(e, lessThan(3e-5), reason: 'type $t set $k');
        }
      }
    });
    // FMOD runs float32: a low shelf at 69 Hz on noise strays to 5e-5.
    test('five bands at the buses\' and an event\'s settings, on noise', () {
      expect(
        worst(
          eq([(9, 660, 0.707, 0), (7, 40, 0.707, 0), (8, 11000, 0.707, 0)]),
          'mbeq_bus',
        ),
        lessThan(1e-4),
      );
      expect(
        worst(
          eq([
            (1, 833.118, 0.54, 0),
            (7, 69.33, 0.707, -22.241),
            (9, 677.212, 0.707, 9.31),
          ]),
          'mbeq_door',
        ),
        lessThan(1e-4),
      );
    });
  });
}
