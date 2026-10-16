// mcsm P5: first-use pipeline compiles, measured (PATCHES.md).
import 'dart:collection';

import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;

/// The UI thread's waits on Metal compiling a pipeline the first time it is
/// used: `createRenderPipeline` registers (compiles) its two shaders
/// synchronously (`Shader::RegisterSync`), and the first draw with a new
/// pass state (blend, depth, cull, target formats) waits for the backend's
/// pipeline state (`PipelineLibrary::GetPipeline(...).Get()`).
///
/// Off by default; the player turns it on under `--profile`.
abstract final class PipelineStalls {
  /// Whether draws are timed (pipeline builds are always counted).
  static bool track = false;

  /// A draw slower than this counts as a first-use compile.
  static int slowDrawMicros = 1500;

  /// Process totals: pipeline builds and their time.
  static int builds = 0;
  static int buildMicros = 0;

  /// Process totals: draws slower than [slowDrawMicros] and their time.
  static int slowDraws = 0;
  static int slowDrawStallMicros = 0;

  /// Called for each build and slow draw while [track] is on: what
  /// (`build` or `draw`), its time and where the pipeline was built.
  static void Function(String what, int micros, String origin)? onStall;

  /// The pipeline the encoders resolved last (the one a draw most likely
  /// uses), and where each pipeline was built (while [track] is on).
  static gpu.RenderPipeline? lastResolved;
  static final Map<gpu.RenderPipeline, String> origins = HashMap.identity();

  static final Stopwatch _draw = Stopwatch();

  static void beginDraw() {
    _draw
      ..reset()
      ..start();
  }

  static void endDraw() {
    _draw.stop();
    final us = _draw.elapsedMicroseconds;
    if (us < slowDrawMicros) return;
    slowDraws++;
    slowDrawStallMicros += us;
    final p = lastResolved;
    onStall?.call('draw', us, p == null ? '?' : origins[p] ?? '?');
  }

  static void built(gpu.RenderPipeline p, int micros, [String? context]) {
    builds++;
    buildMicros += micros;
    lastResolved = p;
    if (!track) return;
    final origin = [?context, _origin(StackTrace.current)].join(' @ ');
    origins[p] = origin;
    onStall?.call('build', micros, origin);
  }

  /// The first few frames of [s] outside this file and the pipeline cache.
  static String _origin(StackTrace s) {
    final out = <String>[];
    for (final line in s.toString().split('\n')) {
      if (line.contains('pipeline_stalls.dart') ||
          line.contains('resolvePipeline') ||
          line.trim().isEmpty) {
        continue;
      }
      final m = RegExp(r'#\d+\s+(\S+)\s+\((.*?)\)').firstMatch(line);
      out.add(
        m == null ? line.trim() : '${m[1]} ${m[2]!.split('/').last}',
      );
      if (out.length == 4) break;
    }
    return out.join(' < ');
  }
}
