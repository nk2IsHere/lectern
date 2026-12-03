@Tags(['slicedata'])
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

import 'support/slice.dart';

/// A waveform's shape without decoding it: a quiet sine of its length,
/// channels and rate, generated on read.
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

void main() {
  final skip = (overlayGameFile(slicePath, 'manifest.json') != null)
      ? false
      : 'no slice at $slicePath';

  test('every event cs_treeHouse_1 triggers starts and renders 2 s', () {
    final slice = SliceIndex(slicePath);
    final e = ChoreEngine(slice);
    final paths = <String>{};
    var unresolved = 0;
    e.events.listen((ev) {
      if (ev is! ResourceStarted) return;
      switch (ev.kind) {
        case ResourceKind.languageRes:
          paths.add('event:/Langs/Character 2D');
        case ResourceKind.soundEvent:
          final p = slice.eventPath(ev.nameCrc);
          p == null ? unresolved++ : paths.add(p);
        default:
      }
    });
    final c = e.play(
      'env_forestTreehouse_cs_treeHouse_1.chore',
      priority: 9900,
    );
    e.advance(0);
    while (c.active) {
      e.advance(1 / 30);
      e.evaluate();
    }
    final banks = [
      for (final d in sliceEntries(slicePath, 'audio/banks'))
        if (d.file == null)
          if (sliceDiskPath(slicePath, d.rel) case final dir
              when diskGameFile('$dir/events.json') != null)
            EventBank.load(dir),
    ];
    final p = EventPlayer(
      eventsOf(banks),
      (w) => _Synth(w.frames, w.channels, w.rate),
      defaultBus: fmodRootBus,
    );
    final voice = _Synth(328320, 1, 44100);
    var started = 0, sounding = 0;
    for (final path in paths) {
      final i = p.start(path, slot: voice);
      if (i == null) continue;
      started++;
      final buf = Float32List(2048);
      var peak = 0.0;
      for (var b = 0; b < 2 * 48000 ~/ 1024; b++) {
        buf.fillRange(0, buf.length, 0);
        i.render(buf, 1024);
        for (final v in buf) {
          expect(v.isFinite, isTrue, reason: path);
          peak = math.max(peak, v.abs());
        }
      }
      if (peak > 0) sounding++;
    }
    printOnFailure('problems: ${p.problems}');
    printOnFailure(paths.join(" | "));
    expect(paths.length, greaterThanOrEqualTo(10));
    expect(
      started,
      paths.length -
          p.problems.where((m) => m.startsWith('unknown event')).length,
    );
    // Unknown events are only the slice's known gap (104's potion bomb).
    expect(
      p.problems.where((m) => m.startsWith('unknown event')),
      everyElement(contains('SFX_witch_potionBomb')),
    );
    expect(p.problems.where((m) => m.startsWith('no sample')), isEmpty);
    expect(sounding, greaterThan(started * 0.8));
    print(paths.join(' | '));
    print(
      'cs_treeHouse_1: ${paths.length} events, $started started, '
      '$sounding sounding, $unresolved unresolved symbols; '
      'problems: ${p.problems}',
    );
  }, skip: skip);

  test('every named event in the slice\'s banks renders 1 s; what the player '
      'lacks is a named problem, never an error', () {
    final banks = [
      for (final d in sliceEntries(slicePath, 'audio/banks'))
        if (d.file == null)
          if (sliceDiskPath(slicePath, d.rel) case final dir
              when diskGameFile('$dir/events.json') != null)
            EventBank.load(dir),
    ];
    final p = EventPlayer(
      eventsOf(banks),
      (w) => _Synth(w.frames, w.channels, w.rate),
      defaultBus: fmodRootBus,
    );
    final voice = _Synth(48000, 1, 44100);
    final buf = Float32List(2048);
    var n = 0;
    for (final b in banks) {
      for (final path in b.byPath.keys) {
        if (b.jsonByPath[path]?['kind'] != 'event') continue;
        final i = p.start(path, slot: voice)!;
        for (var k = 0; k < 48000 ~/ 1024; k++) {
          buf.fillRange(0, buf.length, 0);
          i.render(buf, 1024);
        }
        expect(buf.every((v) => v.isFinite), isTrue, reason: path);
        i.stop(fade: false);
        p.render(1024);
        n++;
      }
    }
    final kinds = <String>{
      for (final m in p.problems) m.replaceAll(RegExp(r' (in|for) .*'), ''),
    };
    print('$n events; problem kinds: $kinds');
    expect(n, greaterThan(2000));
    // Outside the treehouse census (plan 3d): scatterers, nested events,
    // AHDSR, and the highpass / echo / flange DSPs (5, 6, 8).
    expect(
      kinds,
      everyElement(
        anyOf(
          isIn([
            'unsupported instrument scatterer',
            'unsupported instrument event',
            'unsupported timelocked multi',
            'unsupported modulator ahdsr',
          ]),
          matches(RegExp(r'^unsupported effect [568]$')),
        ),
      ),
    );
  }, skip: skip);
}
