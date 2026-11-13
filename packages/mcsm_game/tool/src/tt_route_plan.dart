/// `route_plan.dart --slice=DIR --at=T --out=DIR [--window=WxH]
/// [--input=SCRIPT] [--scene=SET:SCRIPT] [--route=RECORDING]
/// [--aa=off|smaa|fxaa]`:
/// S1's frame plan (TtFrameBuilder, the renderer merge's M2) off a headless
/// session of [slice]'s seed scene (as the D1 capture boots it, with its
/// input script when given: D1's `d1_pick.json`), or of a scene entered as
/// the debug menu enters it (`--scene=Minecraft101:ForestStage`), or along a
/// recorded route (its seed, window and start, as the route tools play
/// it), at time t,
/// written as the S2 builder's `--out` writes its plans, for the player's
/// `--plan-replay` with S1's cooked programs.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

Future<void> ttRoutePlan(List<String> args) async {
  final slice = _opt(args, 'slice');
  final at = double.tryParse(_opt(args, 'at') ?? '');
  final out = _opt(args, 'out');
  if (slice == null || at == null || out == null) {
    stdout.writeln(
      'usage: route_plan.dart --slice=<dir> --at=<t> --out=<dir> '
      '[--window=WxH]',
    );
    return;
  }
  final replay = switch (_opt(args, 'route')) {
    final String p => InputReplay.file(p),
    null => null,
  };
  late final GameSession g;
  g = replay == null
      ? (GameSession(slice, timeSeed: fixedTimeSeed, dt: 1 / 60, log: (_) {})
          ..controls.focused = true)
      : GameSession(
          slice,
          time: () => replay.seed + g.clock.floor(),
          dt: 1 / 60,
          log: (_) {},
        );
  if (replay != null) {
    replay.bootWindow(g);
    bootStart(g, replay.start!);
  } else {
    switch (_opt(args, 'scene')?.split(':')) {
      case [final set, final script]:
        g.bootDebugScene(set, script);
      default:
        g.boot();
    }
  }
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
  String? shown() => firstDrawn3dScene(g.runtime.slice, active());
  final source = RuntimeFrameSource(
    g.runtime,
    cameraView: () => switch (shown()) {
      final n? => view(n),
      null => null,
    },
    scene: shown(),
    // The texts as the game resolves them.
    textOf: (name) => switch (g.scenes.findAgent(name)) {
      final a? => g.textOf(a),
      null => null,
    },
    texturesOf: (name) => switch (g.scenes.findAgent(name)) {
      final a? => g.textureOverridesOf(a),
      null => null,
    },
  );
  final builder = TtFrameBuilder(slice)
    ..antiAliasing = switch (_opt(args, 'aa')) {
      'off' => FinalAntiAliasing.none,
      'smaa' => FinalAntiAliasing.smaa,
      'fxaa' => FinalAntiAliasing.fxaa,
      _ => null,
    };
  if (RegExp(r'^(\d+)x(\d+)$').firstMatch(_opt(args, 'window') ?? '')
      case final m?) {
    builder
      ..width = int.parse(m[1]!)
      ..height = int.parse(m[2]!);
  }
  final script = switch (_opt(args, 'input')) {
    final String p => InputScriptRunner(
      g,
      InputScript.parse(File(p).readAsStringSync()),
    ),
    _ => null,
  };
  // S1's particle emitters, stepped on the session's frames as the player's
  // binding steps them.
  final particles = await RuntimeParticles.create(
    g.runtime,
    (agent, entry) => entry.scene == null
        ? g.scenes.findAgent(agent)?.alive ?? false
        : g.scenes.agentOf(entry)?.alive ?? false,
    slice: slice,
    // Every scene's entries (an episode's share names); the live ones draw.
    agents: g.runtime.slice.allAgents,
  );
  source.particleEmitters = particles;
  while (g.runtime.time < at) {
    script?.beforeTick();
    final dt = replay?.beforeTick(g) ?? 1 / 60;
    g.tick(dt);
    particles.step(dt);
  }
  source.scene = shown();
  // S1's look keys in a scene: the agent's properties, then its static
  // values, through its entry there where the slice tags them (the
  // player's look reads them so).
  final sliceIndex = g.runtime.slice;
  ValueOf valuesIn(String? scene) => (agent, key) {
    final e = scene == null ? null : sliceIndex.agent(agent, scene: scene);
    return g.runtime.properties(agent, entry: e)[key] ??
        (e == null
            ? sliceIndex.agentValue(agent, key)
            : sliceIndex.agentValueOf(e, key));
  };

  // A scene's look: its lights, keys and probes.
  LookFrame frameOf(String? scene) {
    final valueOf = valuesIn(scene);
    final peek = SceneLook.read(sliceIndex, valueOf, scene: scene);
    return LookFrame(
      sliceIndex,
      valueOf,
      sceneName: scene,
      probes: peek.probeFile == null
          ? null
          : ProbeSet.load(slice, peek.probeFile!),
    );
  }

  // The UI scenes and other 3D scenes drawn over the shown one.
  final over = layerSceneViews(sliceIndex, active(), source.scene, view);
  source.uiScenes = () => [for (final (n, c, _) in over) (n, c)];
  final plan = builder.build(
    source,
    frameOf(source.scene),
    views: [
      for (final (i, v) in source.uiViews.indexed)
        TtView(over[i].$1, v, frameOf(over[i].$1), ui: over[i].$3),
    ],
  );
  if (plan == null) {
    stdout.writeln('no camera at ${g.runtime.time}');
    exitCode = 1;
    return;
  }
  Directory('$out/blob').createSync(recursive: true);
  var n = 0;
  String put(Uint8List b) {
    final name = 'b${n++}';
    File('$out/blob/$name').writeAsBytesSync(b);
    return name;
  }

  File('$out/plan.json').writeAsStringSync(jsonEncode(planToJson(plan, put)));
  final draws = plan.passes
      .whereType<RenderPassPlan>()
      .firstWhere((p) => p.name == 'main')
      .draws
      .length;
  stdout.writeln(
    't ${g.runtime.time.toStringAsFixed(3)}: ${source.camera?.agent}, '
    '$draws main draws, ${builder.width}x${builder.height} → $out',
  );
}
