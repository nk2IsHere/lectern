// The player's per-frame profiler (docs/superpowers/specs/2026-10-13-
// performance-design.md R2): `--profile=<dir>` writes frames.jsonl (one
// object per frame: t, dt, rss every 30 frames, each timed section in ms),
// timings.jsonl (Flutter FrameTiming), and, on close,
// summary.txt (p50/p95/max per section over the acceptance stretches).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show FrameTiming;

// ignore: implementation_imports
import 'package:flutter_scene/src/render/pipeline_stalls.dart';

/// The acceptance stretches (spec "Budgets").
const profileWindows = [
  ('D1 0-60', 0.0, 60.0),
  ('free walk 170-260', 170.0, 260.0),
  ('montage 380-430', 380.0, 430.0),
  ('all', 0.0, 1e9),
];

class FrameProfiler {
  FrameProfiler(this.dir)
    : _frames = File('${_made(dir)}/frames.jsonl').openWrite(),
      _timings = File('$dir/timings.jsonl').openWrite(),
      _stalls = File('$dir/stalls.jsonl').openWrite() {
    // First-use pipeline compiles (flutter_scene P5): `load.pipe.build`
    // (shaders registered) and `load.pipe.draw` (a first draw with a new
    // pass state), each also logged with where the pipeline was built.
    PipelineStalls.track = true;
    PipelineStalls.onStall = (what, us, origin) {
      add('load.pipe.$what', us / 1000);
      if (_closed) return;
      _stalls.writeln(
        jsonEncode({
          't': _cur?['t'],
          'what': what,
          'ms': us / 1000,
          'origin': origin,
        }),
      );
    };
    // The event loop's lag: a 5 ms timer's lateness, the worst per frame. A
    // long frame gap with lag means the isolate was busy (CPU, GC); without
    // lag, frames weren't scheduled (vsync, the engine).
    _lagClock.start();
    _lagTimer = Timer.periodic(const Duration(milliseconds: 5), (_) {
      final now = _lagClock.elapsedMicroseconds;
      final late = (now - _lagLast - 5000) / 1000;
      _lagLast = now;
      if (late > _lagMax) _lagMax = late;
    });
  }

  final _lagClock = Stopwatch();
  int _lagLast = 0;
  double _lagMax = 0;
  Timer? _lagTimer;

  static String _made(String dir) {
    Directory(dir).createSync(recursive: true);
    return dir;
  }

  final String dir;
  final IOSink _frames, _timings, _stalls;

  /// The render isolate's audio trace (blocks, loads; output.dart).
  String get audioTrace => '$dir/audio.jsonl';
  final _all = <Map<String, Object?>>[];
  Map<String, Object?>? _cur;
  int _n = 0;
  bool _closed = false;

  /// Starts a frame (the previous one is written).
  void beginFrame({required double t, required double dt}) {
    _flush();
    _cur = {
      't': t,
      'dt': dt,
      'loop.lag': _lagMax,
      'wall': DateTime.now().microsecondsSinceEpoch,
    };
    _lagMax = 0;
    if (_n++ % 30 == 0) _cur!['rss'] = ProcessInfo.currentRss;
  }

  /// Adds [ms] to this frame's [section] (sections repeat within a frame).
  void add(String section, double ms) {
    final c = _cur;
    if (c == null) return;
    c[section] = ((c[section] as num?) ?? 0) + ms;
  }

  void set(String key, Object? value) => _cur?[key] = value;

  void timings(List<FrameTiming> ts) {
    if (_closed) return;
    for (final t in ts) {
      _timings.writeln(
        jsonEncode({
          'n': t.frameNumber,
          'build': t.buildDuration.inMicroseconds / 1000,
          'raster': t.rasterDuration.inMicroseconds / 1000,
          'total': t.totalSpan.inMicroseconds / 1000,
        }),
      );
    }
  }

  void _flush() {
    final c = _cur;
    if (c == null || _closed) return;
    _frames.writeln(jsonEncode(c));
    _all.add(c);
    _cur = null;
  }

  Future<void> close() async {
    if (_closed) return;
    _flush();
    _closed = true;
    _lagTimer?.cancel();
    PipelineStalls.onStall = null;
    await Future.wait([_frames.close(), _timings.close(), _stalls.close()]);
    File('$dir/summary.txt').writeAsStringSync(summarize(_all, profileWindows));
  }
}

double _pct(List<double> v, double p) =>
    v.isEmpty ? 0 : v[((v.length - 1) * p).round().clamp(0, v.length - 1)];

/// Per window: the frame count, then each numeric section's p50/p95/max.
String summarize(
  List<Map<String, Object?>> frames,
  List<(String, double, double)> windows,
) {
  final out = StringBuffer();
  for (final (name, a, b) in windows) {
    final sel = [
      for (final f in frames)
        if ((f['t'] as num) >= a && (f['t'] as num) < b) f,
    ];
    if (sel.isEmpty) continue;
    out.writeln('== $name: ${sel.length} frames');
    final gaps = [
      for (final f in sel)
        if (f['gap'] case final num g) g.toDouble(),
    ];
    if (gaps.isNotEmpty) {
      out.writeln(
        'gaps > 20 ms: ${gaps.where((g) => g > 20).length}, '
        '> 33 ms: ${gaps.where((g) => g > 33).length}, '
        '> 50 ms: ${gaps.where((g) => g > 50).length}, '
        '> 100 ms: ${gaps.where((g) => g > 100).length}',
      );
    }
    final keys = {
      for (final f in sel)
        for (final MapEntry(:key, :value) in f.entries)
          if (value is num && key != 't' && key != 'rss' && key != 'wall') key,
    }.toList()..sort();
    for (final k in keys) {
      final v = [for (final f in sel) ((f[k] as num?) ?? 0).toDouble()]..sort();
      out.writeln(
        '${k.padRight(24)} p50 ${_pct(v, .5).toStringAsFixed(2).padLeft(7)}'
        '  p95 ${_pct(v, .95).toStringAsFixed(2).padLeft(7)}'
        '  max ${v.last.toStringAsFixed(2).padLeft(8)}',
      );
    }
  }
  return out.toString();
}
