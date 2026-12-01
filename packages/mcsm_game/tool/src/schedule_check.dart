// The check of the preload schedule's coverage (route_plan --schedule): at
// each switch of the shown scene and each cut of its camera, the first plan's
// meshes and textures, and how many of them the schedule listed before it and
// how far ahead (the streaming spec in docs/superpowers/specs, "Steps" 1).
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

/// Follows a replay frame by frame and prints one line per switch and cut,
/// and a summary at the end.
class ScheduleCheck {
  ScheduleCheck(this.scheduler, {this.verbose = false}) {
    for (final (i, f) in scheduler.schedule.files.indexed) {
      _index[f.toLowerCase()] = i;
    }
  }

  final PreloadScheduler scheduler;

  /// Whether each line lists the files the schedule had not listed.
  final bool verbose;
  final _index = <String, int>{};
  String? _scene, _camera;
  final _rows = <_Row>[];

  /// The frame after a tick at game time [now] with [scene] shown through
  /// [camera]. [build] makes the frame's plan, asked only at a switch or a
  /// cut.
  void frame(
    double now,
    String? scene,
    String? camera,
    FramePlan? Function() build,
  ) {
    if (scene == null) return;
    final kind = scene != _scene
        ? 'switch'
        : camera != _camera
        ? 'cut'
        : null;
    if (kind == null) return;
    final plan = build();
    if (plan == null) return;
    final meshes = <String>{}, textures = <String>{};
    for (final p in plan.passes) {
      if (p is! RenderPassPlan) continue;
      for (final d in p.allDraws) {
        if (d.geometry case DrawMeshGeometry(:final mesh)) {
          meshes.add(mesh.toLowerCase());
        }
        for (final r in [d.vertexResources, d.pixelResources]) {
          for (final t in r.textures.values) {
            if (t is FileTexture) textures.add(t.stem.toLowerCase());
          }
        }
      }
    }
    // A scene that draws next to nothing (the sound scene under a menu,
    // a scene's frames before its first camera) is no switch. Its plans
    // are small, and each frame builds one until a real plan comes.
    if (meshes.length < 3) return;
    _scene = scene;
    _camera = camera;
    final m = _cover(now, [for (final s in meshes) 'meshes/$s.glb']);
    final t = _cover(now, [for (final s in textures) 'textures/$s.ktx2']);
    final row = _Row(kind, now, scene, camera, m, t);
    _rows.add(row);
    stdout.writeln(row);
    if (verbose) {
      for (final c in [m, t]) {
        if (c.missing.isNotEmpty) {
          stdout.writeln('  not listed: ${c.missing.take(12).join(' ')}');
        }
      }
    }
  }

  _Cover _cover(double now, List<String> paths) {
    final ahead = <double>[];
    final missing = <String>[];
    final bySource = List<int>.filled(NeedSource.values.length, 0);
    var files = 0;
    for (final p in paths) {
      final i = _index[p];
      // A file outside the schedule's files: the slice has it under no
      // package name (a target, a lookup, a font page) or not at all.
      if (i == null) {
        missing.add(p);
        continue;
      }
      files++;
      final at = scheduler.listedAt[i];
      if (at.isNaN || at > now) {
        missing.add(p);
        continue;
      }
      ahead.add(now - at);
      bySource[scheduler.sources[i]]++;
    }
    ahead.sort();
    return _Cover(paths.length, files, ahead, bySource, missing);
  }

  /// The summary over all switches and over all cuts.
  void summary() {
    for (final kind in const ['switch', 'cut']) {
      final rows = _rows.where((r) => r.kind == kind).toList();
      if (rows.isEmpty) continue;
      int sum(int Function(_Row r) f) => rows.fold(0, (a, r) => a + f(r));
      final m = sum((r) => r.meshes.total), ml = sum((r) => r.meshes.listed);
      final t = sum((r) => r.textures.total);
      final tl = sum((r) => r.textures.listed);
      final ahead = [
        for (final r in rows) ...r.meshes.ahead,
        for (final r in rows) ...r.textures.ahead,
      ]..sort();
      int lead(double s) => ahead.where((a) => a >= s).length;
      stdout.writeln(
        'schedule over ${rows.length} ${kind == 'cut' ? 'cuts' : 'switches'}: '
        'meshes $ml of $m listed (${_pct(ml, m)}), textures $tl of $t '
        '(${_pct(tl, t)}); of the files, ${_pct(lead(1), m + t)} listed 1 s '
        'or more ahead and ${_pct(lead(15), m + t)} 15 s or more; seconds '
        'ahead p10 ${_at(ahead, 0.1)} median ${_at(ahead, 0.5)}',
      );
    }
    stdout.writeln(
      'listed first by ${[for (final s in NeedSource.values) '${s.name} ${scheduler.listedBy[s.index]}'].join(', ')}',
    );
  }
}

String _pct(int a, int b) => b == 0 ? '-' : '${(100 * a / b).round()} %';

String _at(List<double> sorted, double q) => sorted.isEmpty
    ? '-'
    : sorted[(q * (sorted.length - 1)).round()].toStringAsFixed(1);

class _Cover {
  _Cover(this.total, this.files, this.ahead, this.bySource, this.missing);

  /// The plan's distinct files, those the schedule knows, and the seconds
  /// ahead of each listed one.
  final int total, files;
  final List<double> ahead;
  final List<int> bySource;
  final List<String> missing;
  int get listed => ahead.length;

  @override
  String toString() =>
      '$listed/$total listed (${_pct(listed, total)}; $files in the schedule), '
      'ahead median ${_at(ahead, 0.5)} s, '
      '${ahead.where((a) => a >= 1).length} 1 s or more, by '
      '${[for (final s in NeedSource.values)
        if (bySource[s.index] > 0) '${s.name} ${bySource[s.index]}'].join(' ')}';
}

class _Row {
  _Row(this.kind, this.at, this.scene, this.camera, this.meshes, this.textures);
  final String kind;
  final double at;
  final String scene;
  final String? camera;
  final _Cover meshes, textures;

  @override
  String toString() =>
      '$kind t=${at.toStringAsFixed(2)} $scene ${camera ?? '-'}: '
      'meshes $meshes; textures $textures';
}
