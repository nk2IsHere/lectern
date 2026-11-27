/// How much of a scene's warm-up its listing ahead of the open covers: the
/// draws a scene's agents make as the slice gives them (SliceFrameSource,
/// what the player lists before the game opens the scene) against the
/// draws its agents make once the game opened and set it up (the warm-up
/// at its switch, over the runtime), at a route's time when the scene is
/// open. Prints, for each, the shaders, meshes, textures and whole draws
/// (shaders, mesh, textures, state) the open's listing has that the
/// listing ahead lacks.
/// ```
/// dart run tool/warm_check.dart <route.jsonl> --slice=<dir> --at=<t>
///     [--scene=<file>] [-v]
/// ```
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:prismarine_frame/prismarine_frame.dart';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

void main(List<String> args) {
  final pos = args.where((a) => !a.startsWith('-')).toList();
  final slice = _opt(args, 'slice');
  final at = double.tryParse(_opt(args, 'at') ?? '');
  if (pos.isEmpty || slice == null || at == null) {
    stdout.writeln('usage: warm_check.dart <route> --slice=<dir> --at=<t>');
    exit(2);
  }
  final replay = InputReplay.file(pos.first);
  late final GameSession g;
  g = GameSession(
    slice,
    time: () => replay.seed + g.clock.floor(),
    store: replay.start!['store'] is String
        ? UserStore(replay.start!['store']! as String, writable: false)
        : null,
    dt: 1 / 60,
    log: (_) {},
  );
  replay.bootWindow(g);
  bootStart(g, replay.start!);
  while (g.clock < at) {
    final dt = replay.beforeTick(g);
    if (dt == null) g.controls.focused = true;
    g.tick(dt ?? 1 / 30);
  }
  final active = [
    for (final s in g.scenes.active)
      (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
  ];
  final scene =
      _opt(args, 'scene') ?? firstDrawn3dScene(g.runtime.slice, active);
  if (scene == null) {
    stdout.writeln('no 3D scene shown at $at');
    exit(1);
  }
  final index = ShaderIndex.load(slice)!;
  final sw = Stopwatch()..start();
  final ahead = EffectPasses(
    index,
  ).warmScene(SliceFrameSource(g.runtime.slice, scene), own: true)!.next();
  final aheadMs = sw.elapsedMilliseconds;
  sw.reset();
  final open = EffectPasses(index)
      .warmScene(
        RuntimeFrameSource(
          g.runtime,
          cameraView: () => switch (g.scenes.scene(scene)?.camera) {
            final cam? => CameraView(
              cam.name,
              cameraFov(g, cam),
              near: cameraClipPlanes(g, cam).near,
              far: cameraClipPlanes(g, cam).far,
            ),
            null => null,
          },
          scene: scene,
        ),
        own: true,
      )
      ?.next();
  if (open == null) {
    stdout.writeln('$scene: no listing over the runtime');
    exit(1);
  }
  final openMs = sw.elapsedMilliseconds;
  stdout.writeln(
    '$scene at $at: ahead ${ahead.length} draws ($aheadMs ms), open '
    '${open.length} draws ($openMs ms)',
  );
  final verbose = args.contains('-v');
  for (final (what, key) in <(String, Iterable<String> Function(DrawPlan))>[
    ('shaders', (d) => ['${d.vertex} ${d.pixel}']),
    ('meshes', (d) => [?_mesh(d)]),
    ('textures', _textures),
    ('draws', (d) => [_draw(d)]),
  ]) {
    final have = {for (final d in ahead) ...key(d)};
    final want = {for (final d in open) ...key(d)};
    final missing = want.difference(have);
    stdout.writeln(
      '  $what: ${want.length - missing.length} of ${want.length} listed '
      'ahead (${missing.length} not)',
    );
    if (verbose) {
      for (final m in missing.take(20)) {
        stdout.writeln('    $m');
      }
    }
  }
}

String? _mesh(DrawPlan d) => switch (d.geometry) {
  DrawMeshGeometry(:final mesh) => mesh,
  _ => null,
};

Iterable<String> _textures(DrawPlan d) => [
  for (final r in [d.vertexResources, d.pixelResources])
    for (final t in r.textures.values)
      if (t case FileTexture(:final stem, :final srgb)) '$stem $srgb',
];

String _draw(DrawPlan d) {
  final s = d.state;
  final t = _textures(d).toList()..sort();
  return '${d.vertex} ${d.pixel} ${_mesh(d)} $t ${s.cull} ${s.depthTest} '
      '${s.depthWrite} ${s.depthFunc} ${s.blends.length} ${s.topology}';
}
