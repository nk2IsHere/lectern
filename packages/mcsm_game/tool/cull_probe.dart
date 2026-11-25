/// Replays a recorded route headless (as route_plan does) and at each
/// given game time checks the shown camera's view test for every skinned
/// mesh against its posed vertices: per mesh, whether the view test
/// (meshDrawInCameraView's agent box and batch spheres) keeps it, whether any
/// skinned vertex lands inside the frustum, and the vertices' screen box.
/// A mesh the test drops while a vertex is on screen pops at the frame's
/// edge (`--rigid`: rigid meshes too). `--agents=<text>` keeps the agents whose name holds it; `--all`
/// prints every mesh, not only those the two answers disagree on.
///
/// ```
/// dart run tool/cull_probe.dart <route.jsonl> --slice=<dir>
///     --at=<t>[,<t>...] [--agents=<text>] [--all] [--rigid]
/// ```
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

void main(List<String> args) {
  final pos = args.where((a) => !a.startsWith('--')).toList();
  final slice = _opt(args, 'slice');
  final atOpt = _opt(args, 'at');
  if (pos.isEmpty || slice == null || atOpt == null) {
    stdout.writeln(
      'usage: cull_probe.dart <route.jsonl> --slice=<dir> --at=<t>,… '
      '[--agents=<text>] [--all]',
    );
    return;
  }
  final replay = InputReplay.file(pos.first);
  final ats = [for (final t in atOpt.split(',')) double.parse(t)]..sort();
  final like = _opt(args, 'agents');
  final all = args.contains('--all');
  final rigid = args.contains('--rigid');
  late final GameSession g;
  g = GameSession(
    slice,
    time: () => replay.seed + g.clock.floor(),
    dt: 1 / 60,
    log: (_) {},
  );
  replay.bootWindow(g);
  bootStart(g, replay.start!);
  CameraView? view(String name) {
    final cam = g.scenes.scene(name)?.camera;
    if (cam == null) return null;
    final clip = cameraClipPlanes(g, cam);
    return CameraView(
      cam.name,
      cameraFov(g, cam),
      near: clip.near,
      far: clip.far,
    );
  }

  List<({String name, bool hidden, int renderPriority})> active() => [
    for (final s in g.scenes.active)
      (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
  ];
  String? shownName() => firstDrawn3dScene(g.runtime.slice, active());
  final source = RuntimeFrameSource(
    g.runtime,
    cameraView: () => switch (shownName()) {
      final n? => view(n),
      null => null,
    },
  );
  final meshes = <String, MeshStreams?>{};
  MeshStreams? mesh(String stem) => meshes.putIfAbsent(stem, () {
    final f = File(sliceFile(slice, 'meshes/$stem.glb'));
    return f.existsSync() ? MeshStreams.parse(f.readAsBytesSync()) : null;
  });
  for (final at in ats) {
    while (g.clock < at) {
      final dt = replay.beforeTick(g);
      if (dt == null) g.controls.focused = true;
      g.tick(dt ?? 1 / 30);
      source.step = dt ?? 1 / 30;
    }
    source.scene = shownName();
    final cam = source.camera;
    stdout.writeln(
      '> t=${g.clock.toStringAsFixed(4)} frame=${g.frame} '
      'camera ${cam?.agent}',
    );
    if (cam == null) continue;
    final vp = matrixMultiply(
      viewMatrix(cam.rotation, cam.position),
      projectionMatrix(
        CameraBufferView(
          rotation: cam.rotation,
          position: cam.position,
          fovY: cam.fovDegrees * math.pi / 240,
          near: cam.near,
          far: cam.far,
          aspect: 16 / 9,
          width: 1280,
          height: 720,
        ),
      ),
    );
    final planes = frustumPlanes(vp);
    for (final a in source.agents) {
      if (!a.visible || a.meshes.isEmpty) continue;
      if (a.bones == null && !rigid) continue;
      if (like != null && !a.name.contains(like)) continue;
      final vw = viewWorldOf(a);
      for (final stem in a.meshes) {
        if (a.keys('Mesh $stem - Visible') == false) continue;
        final m = mesh(stem);
        final box = m?.boundingBox;
        if (m == null || box == null) continue;
        if (m.skinned != (a.bones != null)) continue;
        final palette = m.skinned ? a.bones!(m.bones) : _identity;
        if (palette == null) continue;
        final boxIn = boxInView(_union(a.meshes, mesh) ?? box, vw, planes);
        final spheres = [
          for (final b in m.batches.where((b) => !b.shadow))
            [for (final x in b.json['sphere'] as List) (x as num).toDouble()],
        ];
        final sphereIn = spheres.any((q) {
          final s = worldSphere((x: q[0], y: q[1], z: q[2], r: q[3]), vw);
          return sphereInFrustum(planes, [s.x, s.y, s.z], s.r);
        });
        final kept =
            a.keys('Render Cull') == false ||
            boxIn && (m.flags & 1 != 0 || sphereIn);
        final posed = _posed(m, palette, a.world, vp);
        final onScreen = posed.inside > 0;
        if (!all && kept == onScreen) continue;
        stdout.writeln(
          '  ${a.name}/$stem kept=$kept (box $boxIn sphere $sphereIn) '
          'onScreen=$onScreen '
          '(${posed.inside}/${posed.count}) ndc x ${_f(posed.x0)}..${_f(posed.x1)} '
          'y ${_f(posed.y0)}..${_f(posed.y1)}\n'
          '    box via view world ${_boxNdc(box, vw, vp)}, via world '
          '${_boxNdc(box, a.world, vp)}; root rows '
          '${a.bones?.call(const ['632fd7a5765ba466'])?.map(_f).join(' ')}',
        );
      }
    }
  }
}

/// The box around every mesh of [stems] (the agent's render object's).
List<double>? _union(List<String> stems, MeshStreams? Function(String) mesh) {
  final u = [
    double.infinity,
    double.infinity,
    double.infinity,
    -double.infinity,
    -double.infinity,
    -double.infinity,
  ];
  for (final stem in stems) {
    final b = mesh(stem)?.boundingBox;
    if (b == null) return null;
    for (var c = 0; c < 3; c++) {
      u[c] = math.min(u[c], b[c]);
      u[3 + c] = math.max(u[3 + c], b[3 + c]);
    }
  }
  return u;
}

/// One bone's identity rows: a rigid mesh's vertices as stored.
final _identity = Float32List.fromList([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0]);

String _f(double v) => v.toStringAsFixed(2);

/// [box]'s corners through [w] and [vp]: their NDC x and y ranges.
String _boxNdc(List<double> box, Float32List w, List<double> vp) {
  var x0 = double.infinity, x1 = -double.infinity;
  var y0 = double.infinity, y1 = -double.infinity;
  for (var k = 0; k < 8; k++) {
    final x = box[k & 1 != 0 ? 3 : 0];
    final y = box[k & 2 != 0 ? 4 : 1];
    final z = box[k & 4 != 0 ? 5 : 2];
    final wx = x * w[0] + y * w[4] + z * w[8] + w[12];
    final wy = x * w[1] + y * w[5] + z * w[9] + w[13];
    final wz = x * w[2] + y * w[6] + z * w[10] + w[14];
    final cx = wx * vp[0] + wy * vp[4] + wz * vp[8] + vp[12];
    final cy = wx * vp[1] + wy * vp[5] + wz * vp[9] + vp[13];
    final cw = wx * vp[3] + wy * vp[7] + wz * vp[11] + vp[15];
    if (cw <= 0) continue;
    x0 = math.min(x0, cx / cw);
    x1 = math.max(x1, cx / cw);
    y0 = math.min(y0, cy / cw);
    y1 = math.max(y1, cy / cw);
  }
  return 'x ${_f(x0)}..${_f(x1)} y ${_f(y0)}..${_f(y1)}';
}

/// [m]'s vertices skinned by [palette] (3 × 4 rows a bone), through the
/// agent's [world] and the camera's [vp] (row vectors, column-major
/// storage): how many land inside the clip volume and their NDC box.
({int inside, int count, double x0, double x1, double y0, double y1}) _posed(
  MeshStreams m,
  Float32List palette,
  Float32List world,
  List<double> vp,
) {
  final p = m.attribute('POSITION', 0)!;
  final bi = m.attribute('BLENDINDEX', 0);
  final bw = m.attribute('BLENDWEIGHT', 0);
  final (stride, bytes) = m.vertexBuffer(p.buffer);
  final bd = ByteData.sublistView(bytes);
  var inside = 0;
  var x0 = double.infinity, x1 = -double.infinity;
  var y0 = double.infinity, y1 = -double.infinity;
  for (var v = 0; v < m.vertexCount; v++) {
    final o = v * stride + p.offset;
    final x = bd.getFloat32(o, Endian.little);
    final y = bd.getFloat32(o + 4, Endian.little);
    final z = bd.getFloat32(o + 8, Endian.little);
    var sx = 0.0, sy = 0.0, sz = 0.0;
    for (var k = 0; k < 4; k++) {
      final bone = bi == null ? 0 : bd.getUint8(v * stride + bi.offset + k);
      final w = bw == null
          ? (k == 0 ? 1.0 : 0.0)
          : bd.getUint16(v * stride + bw.offset + 2 * k, Endian.little) / 65535;
      if (w == 0) continue;
      final r = bone * 12;
      sx +=
          w *
          (palette[r] * x +
              palette[r + 1] * y +
              palette[r + 2] * z +
              palette[r + 3]);
      sy +=
          w *
          (palette[r + 4] * x +
              palette[r + 5] * y +
              palette[r + 6] * z +
              palette[r + 7]);
      sz +=
          w *
          (palette[r + 8] * x +
              palette[r + 9] * y +
              palette[r + 10] * z +
              palette[r + 11]);
    }
    final wx = sx * world[0] + sy * world[4] + sz * world[8] + world[12];
    final wy = sx * world[1] + sy * world[5] + sz * world[9] + world[13];
    final wz = sx * world[2] + sy * world[6] + sz * world[10] + world[14];
    // Row vector times vp (column-major storage).
    final cx = wx * vp[0] + wy * vp[4] + wz * vp[8] + vp[12];
    final cy = wx * vp[1] + wy * vp[5] + wz * vp[9] + vp[13];
    final cz = wx * vp[2] + wy * vp[6] + wz * vp[10] + vp[14];
    final cw = wx * vp[3] + wy * vp[7] + wz * vp[11] + vp[15];
    if (cw <= 0) continue;
    final nx = cx / cw, ny = cy / cw, nz = cz / cw;
    if (nx.abs() <= 1 && ny.abs() <= 1 && nz >= 0 && nz <= 1) inside++;
    x0 = math.min(x0, nx);
    x1 = math.max(x1, nx);
    y0 = math.min(y0, ny);
    y1 = math.max(y1, ny);
  }
  return (inside: inside, count: m.vertexCount, x0: x0, x1: x1, y0: y0, y1: y1);
}
