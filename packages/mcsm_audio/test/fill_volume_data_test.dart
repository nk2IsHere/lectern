@Tags(['slicedata'])
library;

// Guards against a 3 s reverb-washed waterfall every 10.2 s in Ep104's
// farlandsMazeExterior: over every
// episode slice there is, (1) a timelocked single whose box is longer than
// its waveform sounds through its whole box, and (2) the instance volume
// reaches everything after the master track's fader, post-fader sends
// included, a track's own send not [O: FMOD 1.06 renders SFX_Waterfall at
// volume 0.04 28.0 dB under volume 1, reverb return included, and plays it
// without a gap].

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// A waveform's shape without decoding it: a quiet sine of its length.
class _Synth implements PcmSource {
  _Synth(this.frames, this.channels, this.sampleRate);
  @override
  final int frames, channels, sampleRate;
  @override
  int read(Float32List out, int frame, int count) {
    if (frame < 0 || frame >= frames) return 0;
    final n = math.min(count, frames - frame);
    for (var i = 0; i < n; i++) {
      final v = 0.1 * math.sin((frame + i) * 0.05);
      for (var c = 0; c < channels; c++) {
        out[i * channels + c] = v;
      }
    }
    return n;
  }
}

List<EventBank> _banks(String slice) => [
  for (final d in Directory('$slice/audio/banks').listSync())
    if (d is Directory && File('${d.path}/events.json').existsSync())
      EventBank.load(d.path),
];

EventPlayer _player(List<EventBank> banks) => EventPlayer(
  eventsOf(banks),
  (w) => _Synth(w.frames, w.channels, w.rate),
  defaultBus: fmodRootBus,
);

/// Energy of everything [p] outputs (every bus and return) per block.
double _energy(Map<String, Float32List> out) {
  var e = 0.0;
  for (final b in out.values) {
    for (final v in b) {
      e += v * v;
    }
  }
  return e;
}

void main() {
  final root = mcsmPath('converted/s1/slices');
  final slices = [
    for (final n in ['ep101', 'ep102', 'ep103', 'ep104'])
      if (File('$root/$n/manifest.json').existsSync()) '$root/$n',
  ];
  final skip = slices.isEmpty ? 'no episode slices under $root' : false;

  test('a timelocked single longer than its waveform sounds through its '
      'whole box', () {
    var checked = 0;
    final seen = <String>{};
    for (final slice in slices) {
      final banks = _banks(slice);
      for (final b in banks) {
        for (final MapEntry(key: path, value: def) in b.byPath.entries) {
          if (b.jsonByPath[path]?['kind'] != 'event' || !seen.add(path)) {
            continue;
          }
          for (final pl in def.timeline.placements) {
            final w = pl.instrument.waveform;
            if (!pl.timelocked || pl.instrument.kind != 'sample' || w == null) {
              continue;
            }
            // Its waveform's length on the timeline (48 kHz, unpitched).
            final len = w.frames * 48000 / w.rate;
            if (pl.instrument.pitch != 0 || pl.length < len + 4800) continue;
            final p = _player(banks);
            final i = p.start(path)!;
            // From the box start to its end, block by block: no block
            // inside the box (past the waveform's first pass) is silent.
            final skipTo = pl.start;
            var at = 0;
            var silent = 0;
            while (at + 1024 <= pl.end) {
              final out = p.render(1024);
              if (at >= skipTo + 1024 && _energy(out) == 0) silent++;
              at += 1024;
            }
            i.stop(fade: false);
            expect(silent, 0, reason: '$path: $silent silent blocks');
            checked++;
          }
        }
      }
    }
    print('timelocked singles longer than their waveform: $checked');
    expect(checked, greaterThan(0));
  }, skip: skip);

  test('the instance volume reaches post-fader master sends (0.04 renders '
      '28 dB under 1 in total)', () {
    var checked = 0;
    final seen = <String>{};
    for (final slice in slices) {
      final banks = _banks(slice);
      for (final b in banks) {
        for (final MapEntry(key: path, value: def) in b.byPath.entries) {
          if (def.isMixState || !seen.add(path)) continue;
          final fx = def.masterTrack.effects;
          bool isSend(EffectDef f) => f is SendEffect && !f.bypass;
          if (!fx.any((f) => isSend(f) && !f.prefader)) continue;
          if (fx.any((f) => isSend(f) && f.prefader)) continue;
          // Level-dependent effects after the fader (compressor, limiter,
          // distortion) see the volume, so the ratio isn't 28 dB there.
          if (fx.any(
            (f) =>
                f is DspEffect &&
                !f.bypass &&
                const {
                  EffectKind.distortion,
                  EffectKind.limiter,
                  EffectKind.compressor,
                }.contains(f.kind),
          )) {
            continue;
          }
          // A track's own send bypasses the master fader, so the volume
          // doesn't reach it [O: AMB_town_FairStart's track send to
          // bus:/Reverb: volume 0.04 renders ~24 dB under 1, not 28].
          if ([
            ...def.tracks,
            ...def.returns,
          ].any((t) => t.effects.any(isSend))) {
            continue;
          }
          double total(double volume) {
            final p = _player(banks);
            p.start(path)!.volume = volume;
            var e = 0.0;
            for (var k = 0; k < 48000 ~/ 1024; k++) {
              e += _energy(p.render(1024));
            }
            return e;
          }

          final full = total(1);
          if (full == 0) continue;
          final db = 10 * math.log(total(0.04) / full) / math.ln10;
          expect(db, closeTo(-27.96, 0.01), reason: path);
          checked++;
        }
      }
    }
    print('events with post-fader master sends checked: $checked');
    expect(checked, greaterThan(0));
  }, skip: skip);
}
