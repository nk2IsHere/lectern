// The player's per-frame profiler (docs/superpowers/specs/2026-10-13-
// performance-design.md R2): `--profile=<dir>` writes frames.jsonl (one
// object per frame: t, dt, rss every 30 frames, each timed section in ms),
// timings.jsonl (Flutter FrameTiming), and, on close,
// summary.txt (p50/p95/max per section over the acceptance stretches).
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:ui' show FrameTiming;

import 'package:flutter_gpu/gpu.dart' show GpuMemory;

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
  }

  /// `loop.lag` (the longest the event loop was held, our sections
  /// included) and `loop.untimed` (held outside them) per frame.
  final _loop = LoopMonitor();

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
    final (lag, untimed) = _loop.take();
    _cur = {
      't': t,
      'dt': dt,
      'loop.lag': lag,
      'loop.untimed': untimed,
      'wall': DateTime.now().microsecondsSinceEpoch,
    };
    if (_n++ % 30 == 0) {
      final c = _cur!;
      c['rss'] = ProcessInfo.currentRss;
      // What Activity Monitor shows (compressed and swapped pages and the
      // GPU's allocations included), and the GPU memory made through
      // Flutter GPU by kind (MB).
      if (physFootprint() case final f?) c['mem.footprint'] = f / 1048576;
      for (final MapEntry(:key, :value) in GpuMemory.bytes.entries) {
        c['mem.gpu.$key'] = value / 1048576;
      }
    }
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
    _loop.cancel();
    PipelineStalls.onStall = null;
    await Future.wait([_frames.close(), _timings.close(), _stalls.close()]);
    File('$dir/summary.txt').writeAsStringSync(summarize(_all, profileWindows));
  }
}

/// The UI isolate's own timed work (µs so far): the tick less its waits for
/// the sim, the paint's sections and the panel's graph. [LoopMonitor] takes
/// it out of the event loop's lateness.
abstract final class UiWork {
  static int micros = 0;

  /// Of [micros], the paint's and the graph's: they can run while the tick
  /// awaits the sim (a Flutter frame between the request and the reply).
  static int paintMicros = 0;

  static void add(double ms, {bool paint = false}) {
    final us = (ms * 1000).round();
    micros += us;
    if (paint) paintMicros += us;
  }
}

/// The event loop's lateness, measured by a 1 ms timer: [take] gives, since
/// the last take, the longest the loop was held (`loop.lag`: our own
/// sections included, so it is about the longest synchronous section) and
/// the time it was held outside our timed UI work ([UiWork]): a GC pause of
/// the isolate group (the sim's allocation stops this isolate too), Flutter's
/// own build, layout and compositing (the panel's rebuilds), timers and port
/// messages, or the thread not scheduled by the OS while work was due.
/// Lateness under 0.5 ms a tick is timer jitter, not counted.
class LoopMonitor {
  LoopMonitor() {
    _clock.start();
    _own = UiWork.micros;
    _timer = Timer.periodic(const Duration(milliseconds: 1), (_) {
      final now = _clock.elapsedMicroseconds;
      final late = now - _last - 1000;
      _last = now;
      final own = UiWork.micros - _own;
      _own = UiWork.micros;
      if (late > _lagMax) _lagMax = late;
      final untimed = late - own;
      if (untimed > 500) _untimed += untimed;
    });
  }

  final _clock = Stopwatch();
  int _last = 0, _own = 0, _lagMax = 0, _untimed = 0;
  Timer? _timer;

  /// (lag, untimed) in ms since the last take.
  (double, double) take() {
    final r = (_lagMax / 1000, _untimed / 1000);
    _lagMax = 0;
    _untimed = 0;
    return r;
  }

  void cancel() => _timer?.cancel();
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

/// The process's physical footprint in bytes (`ri_phys_footprint` of
/// `proc_pid_rusage`, what Activity Monitor's Memory column shows), or null
/// off macOS.
int? physFootprint() {
  final f = _rusage;
  if (f == null) return null;
  final buf = _rusageBuf ??= _malloc(512);
  if (f(_getpid!(), 2, buf) != 0) return null;
  // rusage_info_v2: uuid[16], then u64 user_time, system_time,
  // pkg_idle_wkups, interrupt_wkups, pageins, wired_size, resident_size,
  // phys_footprint.
  return Pointer<Uint64>.fromAddress(buf.address + 16 + 7 * 8).value;
}

Pointer<Void>? _rusageBuf;
final _libc = Platform.isMacOS ? DynamicLibrary.process() : null;
final int Function(int, int, Pointer<Void>)? _rusage = _libc
    ?.lookupFunction<
      Int32 Function(Int32, Int32, Pointer<Void>),
      int Function(int, int, Pointer<Void>)
    >('proc_pid_rusage');
final int Function()? _getpid = _libc
    ?.lookupFunction<Int32 Function(), int Function()>('getpid');
final Pointer<Void> Function(int) _malloc = _libc!
    .lookupFunction<
      Pointer<Void> Function(IntPtr),
      Pointer<Void> Function(int)
    >('malloc');
