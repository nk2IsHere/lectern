@Tags(['slicedata'])
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import 'support/slice.dart';

/// A stereo sine of the waveform's length, the same for every waveform.
class _Sine implements PcmSource {
  _Sine(this.frames, this.sampleRate);
  @override
  final int frames, sampleRate;
  @override
  int get channels => 2;
  @override
  int read(Float32List out, int frame, int count) {
    if (frame < 0 || frame >= frames) return 0;
    final n = math.min(count, frames - frame);
    for (var i = 0; i < n; i++) {
      final v = 0.5 * math.sin(2 * math.pi * 440 * (frame + i) / sampleRate);
      out[2 * i] = v;
      out[2 * i + 1] = v;
    }
    return n;
  }
}

const _ui = 'event:/Common/100+201 Common/Com SFX/Telltale custom SFX/UI/';
const _events = [
  '${_ui}UI_SFX_Notification',
  '${_ui}UI_SFX_Dialog_Tutorial',
  '${_ui}UI_SFX_Branch ',
];

/// The RMS level in dB of [path] at volume 0.8 over [audio]'s mixer.
double _level(SliceAudio audio, String path) {
  final engine = fmodEngine(
    audio.banks,
    audio.mixer(),
    (w) => _Sine(w.frames, w.rate),
  );
  engine
    ..apply(StartEvent(1, path))
    ..apply(channelVolume(1, 0.8));
  var sum = 0.0;
  var n = 0;
  for (var i = 0; i < 48; i++) {
    final b = engine.render(1024);
    for (final v in b) {
      sum += v * v;
    }
    n += b.length;
  }
  expect(engine.problems, isEmpty);
  return 10 * math.log(sum / n) / math.ln10;
}

void main() {
  final s2 = seasonOverlayOf(slicePath, 's2');
  final otherEpisode = convertedSlice('ep201');
  final skip = s2 == null || !File('$otherEpisode/manifest.json').existsSync()
      ? 'no S2 overlay beside $slicePath'
      : false;
  List<String> extra() => [
    '$s2/audio/banks/Master Bank',
    '$s2/audio/banks/Common',
  ];

  test("S2's notification events from S2's banks sound in an S1 slice's "
      "mixer at S2's level", () {
    final s1 = SliceAudio.load(slicePath, extraBanks: extra());
    expect(s1.mixer().problems, isEmpty);
    final own = SliceAudio.load(otherEpisode);
    for (final e in _events) {
      final host = _level(s1, e);
      final there = _level(own, e);
      expect(host, closeTo(there, 0.001), reason: e);
    }
  }, skip: skip);

  test('the extra banks add the S2 buses that their events feed and keep '
      "the slice's own events", () {
    final plain = SliceAudio.load(slicePath);
    final s1 = SliceAudio.load(slicePath, extraBanks: extra());
    final paths = {for (final b in s1.mixerDef().buses) s1.names[b.guid]};
    expect(paths, containsAll(['bus:/SFX/UI/In-game UI', 'bus:/SFX/UI']));
    expect(
      s1.mixerDef().buses.length,
      greaterThan(plain.mixerDef().buses.length),
    );
    for (final MapEntry(:key, :value) in plain.events.entries) {
      expect(s1.events[key]?.guid, value.guid, reason: key);
    }
    expect(s1.banks.last.name, 's2 Common');
  }, skip: skip);

  test("a joined bus never takes a path of the slice's own buses", () {
    final plain = SliceAudio.load(slicePath);
    final s1 = SliceAudio.load(slicePath, extraBanks: extra());
    final seen = <String>{};
    for (final b in s1.mixerDef().buses) {
      if (s1.names[b.guid] case final p?) {
        expect(seen.add(p), isTrue, reason: p);
      }
    }
    for (final MapEntry(:key, :value) in plain.names.entries) {
      expect(s1.names[key], value, reason: key);
    }
  }, skip: skip);
}
