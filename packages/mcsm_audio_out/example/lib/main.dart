// SP3d P0 spike A: push float32 48 kHz stereo from Dart into a flutter_soloud
// buffer stream and measure startup latency, steady lead and underruns,
// with a 300 ms render stall injected at 30 s. Plays at volume 0 (silent).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_soloud/flutter_soloud.dart';

// ignore: avoid_print
void log(String m) => print('spike: $m');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const rate = 48000, block = 960; // 20 ms
  final so = SoLoud.instance;
  await so.init(sampleRate: rate, bufferSize: 1024, channels: Channels.stereo);
  var underruns = 0;
  final src = so.setBufferStream(
    maxBufferSizeDuration: const Duration(seconds: 10),
    bufferingType: BufferingType.released,
    bufferingTimeNeeds: 0.05,
    sampleRate: rate,
    channels: Channels.stereo,
    format: BufferType.f32le,
    onBuffering: (buffering, handle, time) {
      if (buffering) underruns++;
    },
  );
  var pushed = 0, phase = 0.0;
  Uint8List render() {
    final f = Float32List(block * 2);
    for (var i = 0; i < block; i++) {
      final s = math.sin(phase) * 0.1;
      phase += 2 * math.pi * 440 / rate;
      f[2 * i] = s;
      f[2 * i + 1] = s;
    }
    pushed += block;
    return f.buffer.asUint8List();
  }

  for (var i = 0; i < 5; i++) {
    so.addAudioDataStream(src, render());
  }
  final sw = Stopwatch()..start();
  final handle = so.play(src, volume: 0);
  int? firstConsumedMs;
  final leads = <double>[];
  var stalled = false;
  final done = Completer<void>();
  Timer.periodic(const Duration(milliseconds: 5), (t) {
    final consumed = so.getStreamTimeConsumed(src).inMicroseconds / 1e6;
    if (consumed > 0) firstConsumedMs ??= sw.elapsedMilliseconds;
    final ms = sw.elapsedMilliseconds;
    if (ms > 30000 && ms < 30300) {
      stalled = true;
      return; // the injected render stall
    }
    while (pushed / rate - consumed < 0.1) {
      so.addAudioDataStream(src, render());
    }
    leads.add(pushed / rate - consumed);
    if (ms > 60000) {
      t.cancel();
      done.complete();
    }
  });
  await done.future;
  leads.sort();
  final stats = {
    'startupMs': firstConsumedMs,
    'leadMedianMs': (leads[leads.length ~/ 2] * 1000).round(),
    'leadP01Ms': (leads[leads.length ~/ 100] * 1000).round(),
    'underruns': underruns,
    'stalled': stalled,
    'pushedSeconds': pushed / rate,
    'consumedSeconds': so.getStreamTimeConsumed(src).inMicroseconds / 1e6,
  };
  log(jsonEncode(stats));
  await so.stop(handle);
  so.deinit();
  exit(0);
}
