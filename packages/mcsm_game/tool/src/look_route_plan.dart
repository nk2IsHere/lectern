/// `route_plan.dart --slice=DIR --at=T --out=DIR [--window=WxH]
/// [--input=SCRIPT] [--scene=SET:SCRIPT [--command=LUA]] [--route=RECORDING]
/// [--lua=<t>:<code> …] [--aa=off|smaa|fxaa] [--render-pref=<k>=<v> …]`:
/// S1's frame plan (LookPasses, the renderer merge's M2) off a headless
/// session of [slice]'s seed scene (as the D1 capture boots it, with its
/// input script when given: D1's `d1_pick.json`), or of a scene entered as
/// the debug menu enters it (`--scene=Minecraft101:ForestStage`, with its
/// button's `--command` when given: `LogicSet( kAct, 2 );`), or along a
/// recorded route (its seed, window and start, as the route tools play
/// it), at time t,
/// written as the S2 builder's `--out` writes its plans, for the player's
/// `--plan-replay` with S1's cooked programs.
/// `--lua=<t>:<code>` (repeatable) runs code on the main state before the
/// first tick at or past game time t (a chore started where no route leads).
/// `--build-from=<f>` builds every frame from f to t as the player's build
/// isolate does (`--codec`: with the plan codec's encode and decode), after
/// `--warm=<s>` seconds built untimed (default 10), and prints their CPU
/// time a frame (`dart --verbose_gc`: its collections are the builder's
/// allocation); `--out` writes the last plan. `--at=<t>,…` with `--digests`
/// prints each time's digest, `--draw-census` its draws per pass by kind.
library;

import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:prismarine_frame/prismarine_frame.dart';

import 'draw_census.dart';
import 'plan_digest.dart';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

Future<void> lookRoutePlan(List<String> args) async {
  final slice = switch (_opt(args, 'slice')) {
    final String p => resolveSlice(p),
    null => null,
  };
  final ats = [
    for (final t in (_opt(args, 'at') ?? '').split(',')) ?double.tryParse(t),
  ]..sort();
  final at = ats.lastOrNull;
  final out = _opt(args, 'out');
  final from = double.tryParse(_opt(args, 'build-from') ?? '');
  final census = args.contains('--draw-census');
  final digests = args.contains('--digests') || census;
  if (slice == null ||
      at == null ||
      (out == null && from == null && !digests)) {
    stdout.writeln(
      'usage: route_plan.dart --slice=<dir> --at=<t>[,<t>…] --out=<dir> '
      '[--window=WxH] [--build-from=<t> [--codec] [--warm=<s>]] [--digests]',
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
        final command = _opt(args, 'command');
        if (command != null) {
          g.bootDebugEntry(set, script, command);
        } else {
          g.bootDebugScene(set, script);
        }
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
    // The save indicator and the other screen overlays.
    screenQuadsOf: () => g.screenOverlays.quads,
  );
  final look = LookPasses(slice)
    // As the player: skinned draws skinned once where the slice's cooked
    // programs take it (its plans replay with them).
    ..skinOnce = skinOnceCooked(slice)
    // --render-pref=<key>=<value> (repeatable): of the run's render
    // settings S1's frame takes "Render - Scale".
    ..prefs = RenderPrefs.fromPrefs({
      for (final a in args)
        if (a.startsWith('--render-pref=') && a.indexOf('=', 14) > 14)
          a.substring(14, a.indexOf('=', 14)): a.substring(
            a.indexOf('=', 14) + 1,
          ),
    })
    ..antiAliasing = switch (_opt(args, 'aa')) {
      'off' => FinalAntiAliasing.none,
      'smaa' => FinalAntiAliasing.smaa,
      'fxaa' => FinalAntiAliasing.fxaa,
      _ => null,
    };
  final builder = FrameBuilder(look);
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

  // A scene's look (its lights, keys and probes), made when first shown and
  // re-read per agent as its property sets move, as LookPlanMaker keeps it.
  final frames = <String?, LookFrame>{};
  LookFrame frameOf(String? scene) => frames.putIfAbsent(scene, () {
    final valueOf = valuesIn(scene);
    final peek = SceneLook.read(sliceIndex, valueOf, scene: scene);
    return LookFrame(
      sliceIndex,
      valueOf,
      versionOf: (agent) => g.runtime
          .agentSet(
            agent,
            entry: scene == null ? null : sliceIndex.agent(agent, scene: scene),
          )
          .deepVersion,
      sceneName: scene,
      probes: peek.probeFile == null
          ? null
          : ProbeSet.load(slice, peek.probeFile!),
    );
  });

  // The shown scene, then the UI scenes and other 3D scenes drawn over it.
  FramePlan? build(double step) {
    source
      ..scene = shown()
      ..step = step;
    final over = layerSceneViews(sliceIndex, active(), source.scene, view);
    source.uiScenes = () => [for (final (n, c, _) in over) (n, c)];
    look
      ..shown = frameOf(source.scene)
      ..views = [
        for (final (i, v) in source.uiViews.indexed)
          LookView(over[i].$1, v, frameOf(over[i].$1), ui: over[i].$3),
      ];
    return builder.build(source);
  }

  final codec = args.contains('--codec');
  final warm = double.tryParse(_opt(args, 'warm') ?? '') ?? 10;
  final writer = PlanWriter(), reader = PlanReader();
  final buildSw = Stopwatch(), encodeSw = Stopwatch(), decodeSw = Stopwatch();
  var builds = 0, draws = 0, kept = 0;
  var lastDraws = HashSet<DrawPlan>.identity();
  final luaAt = [
    for (final a in args)
      if (a.startsWith('--lua=') && a.indexOf(':') > 6)
        (
          double.parse(a.substring(6, a.indexOf(':'))),
          a.substring(a.indexOf(':') + 1),
        ),
  ];
  FramePlan? last;
  var nextAt = 0;
  while (g.runtime.time < at) {
    while (luaAt.isNotEmpty && g.runtime.time >= luaAt.first.$1) {
      g.runMain(luaAt.removeAt(0).$2);
    }
    script?.beforeTick();
    final dt = replay?.beforeTick(g) ?? 1 / 60;
    g.tick(dt);
    particles.step(dt);
    final t = g.runtime.time;
    if (digests && nextAt < ats.length && t >= ats[nextAt]) {
      final p = build(dt);
      if (p != null) {
        stdout.writeln('digest t=${ats[nextAt]} ${planDigest(p)}');
        if (census) stdout.writeln(drawCensus(p));
      }
      nextAt++;
    }
    if (from == null || t < from - warm) continue;
    if (t < from) {
      // Untimed: the builder (and a JIT) warmed up on the frames before.
      final p = build(dt);
      if (codec) reader.read(writer.write(p, const []));
      continue;
    }
    // The timed stretch's start, for a --verbose_gc log's window.
    if (builds == 0) stdout.writeln('build-from: t=${t.toStringAsFixed(3)}');
    buildSw.start();
    var p = last = build(dt);
    buildSw.stop();
    builds++;
    // Draws the builder kept from its last frame (the same objects).
    final now = HashSet<DrawPlan>.identity();
    for (final pass in p?.passes ?? const <PassPlan>[]) {
      if (pass is! RenderPassPlan) continue;
      for (final d in pass.draws) {
        draws++;
        if (lastDraws.contains(d)) kept++;
        now.add(d);
      }
    }
    lastDraws = now;
    if (codec) {
      encodeSw.start();
      final m = writer.write(p, const []);
      encodeSw.stop();
      decodeSw.start();
      p = reader.read(m).$1;
      decodeSw.stop();
    }
  }
  if (from != null) {
    String ms(Stopwatch w) =>
        (w.elapsedMicroseconds / 1000 / (builds == 0 ? 1 : builds))
            .toStringAsFixed(2);
    stdout.writeln(
      'built $builds frames: ${ms(buildSw)} ms a frame'
      '${codec ? ', encode ${ms(encodeSw)}, decode ${ms(decodeSw)}' : ''}'
      ', ${draws ~/ (builds == 0 ? 1 : builds)} draws a frame, '
      '${kept ~/ (builds == 0 ? 1 : builds)} kept',
    );
    if (out == null) return;
  }
  if (out == null) return;
  // The last frame built (a frame's plan can hang on the frames before it:
  // a render texture's kept picture), else one at the source's default
  // step.
  final plan = last ?? build(1 / 30);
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

  File(
    '$out/plan.json',
  ).writeAsStringSync(jsonEncode(planToJson(plan, put, format: planFormat)));
  final mainDraws = plan.passes
      .whereType<RenderPassPlan>()
      .firstWhere((p) => p.name == 'main')
      .draws
      .length;
  stdout.writeln(
    't ${g.runtime.time.toStringAsFixed(3)}: ${source.camera?.agent}, '
    '$mainDraws main draws, ${builder.width}x${builder.height} → $out',
  );
  builder.warnings.forEach(stdout.writeln);
}
