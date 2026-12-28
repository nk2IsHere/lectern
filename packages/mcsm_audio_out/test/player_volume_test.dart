@Tags(['slicedata'])
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_audio_out/mcsm_audio_out.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

final slice = convertedSlice('adv_forestTreehouse', season: 's1');

/// The root mean square of [b]'s frames from [from] on.
double rms(Float32List b, int from) {
  var s = 0.0;
  for (var i = from * 2; i < b.length; i++) {
    s += b[i] * b[i];
  }
  return math.sqrt(s / (b.length - from * 2));
}

void main() {
  final skip = Directory(slice).existsSync() ? false : 'no slice';

  /// The first looping event that feeds the bus [prefix].
  String loopOn(SliceAudio a, String prefix) => a.events.entries
      .where(
        (e) =>
            !e.value.isMixState &&
            !e.value.oneShot &&
            (e.value.inputBus?.outputPath ?? '').startsWith(prefix),
      )
      .first
      .key;

  /// Renders a music loop and an ambience loop for 3 s, the volumes set to
  /// [master], [music] and [ambient] from the start, through the Dart engine
  /// and the native one. Returns the levels of the last 2 s of each.
  (double, double) level(
    SliceAudio a,
    double master,
    double music, [
    double ambient = 1,
  ]) {
    final commands = <(int, AudioCommand)>[
      (0, StartEvent(1, loopOn(a, 'bus:/Music'))),
      (0, StartEvent(2, loopOn(a, 'bus:/Ambience'))),
    ];
    final sink = _Collect();
    PlayerVolumes(100)
      ..set(sink, PlayerVolume.master, master)
      ..set(sink, PlayerVolume.music, music)
      ..set(sink, PlayerVolume.ambient, ambient);
    commands.addAll([for (final c in sink.commands) (0, c)]);
    const total = 3 * 48000;
    final samples = SliceSamples(slice);
    final dart = fmodEngine(a.banks, a.mixer(), samples.waveform);
    final native = sliceNativeEngine(a, slice: slice);
    double run(AudioRenderer e) {
      for (final (at, c) in commands) {
        e.schedule(c, at: at);
      }
      final out = Float32List(total * 2);
      while (e.position < total) {
        final p = e.position;
        final n = math.min(1024, total - p);
        out.setRange(p * 2, (p + n) * 2, e.render(n));
      }
      return rms(out, 48000);
    }

    final r = (run(dart), run(native));
    native.dispose();
    return r;
  }

  test('Volume Master scales the whole mix and Volume Music the music bus', () {
    final a = SliceAudio.load(slice);
    final (full, fullNative) = level(a, 1, 1);
    final (half, halfNative) = level(a, 0.5, 1);
    final (none, noneNative) = level(a, 0, 1);
    final (noMusic, noMusicNative) = level(a, 1, 0);
    // ignore: avoid_print
    print(
      'levels, Dart and native: 100 % $full $fullNative, master 50 % '
      '$half $halfNative, master 0 % $none $noneNative, music 0 % '
      '$noMusic $noMusicNative',
    );
    expect(full, greaterThan(0.001));
    expect(fullNative, full);
    expect(halfNative, half);
    expect(noneNative, none);
    expect(noMusicNative, noMusic);
    expect(half / full, closeTo(0.5, 0.02));
    expect(none, 0);
    expect(noMusic, lessThan(full * 0.95));
    expect(noMusic, greaterThan(0));
    final (quiet, quietNative) = level(a, 1, 0, 0.5);
    expect(quietNative, quiet);
    expect(quiet / noMusic, closeTo(0.5, 0.02));
    expect(level(a, 1, 0, 0), (0.0, 0.0));
  }, skip: skip);

  for (final name in ['ep101_male', 'ep201_male']) {
    final slice = convertedSlice(
      name,
      season: name.startsWith('ep1') ? 's1' : 's2',
    );
    test('$name has a bus for every volume', () {
      final states = SliceAudio.load(slice).snapshots;
      for (final v in PlayerVolume.values) {
        expect(states, contains(v.mixState));
      }
    }, skip: SliceOverlays.playable(slice) ? false : 'no slice');
  }
}

class _Collect implements AudioSink {
  final commands = <AudioCommand>[];

  @override
  void command(AudioCommand c, {double? at}) => commands.add(c);
}
