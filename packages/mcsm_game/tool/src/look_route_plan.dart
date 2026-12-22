/// `route_plan.dart --slice=DIR --at=T --out=DIR [--window=WxH]
/// [--input=SCRIPT] [--scene=SET:SCRIPT [--command=LUA]] [--route=RECORDING]
/// [--lua=<t>:<code> …] [--aa=off|smaa|fxaa] [--render-pref=<k>=<v> …]
/// [--cursor] [--schedule[=FILE]]` (ScheduleCheck.fromArgs): S1's frame plan (LookPasses) off a headless session of
/// [slice]'s seed scene (as the D1 capture boots it, with its input script
/// when given: D1's `d1_pick.json`), of a scene entered as the debug menu
/// enters it (`--scene=Minecraft101:ForestStage`, with its button's
/// `--command`: `LogicSet( kAct, 2 );`), or along a recorded route, at time
/// t, written as the S2 builder's `--out` writes its plans for the player's
/// `--plan-replay`. `--lua=<t>:<code>` (repeatable) runs code on the main
/// state before the first tick at or past game time t. `--cursor` draws the
/// game's cursor at cursor 0, which `--lua` moves with `CursorSetPos`.
/// `--build-from=<f>` builds every frame from f to t as the player's build
/// isolate does (`--codec`: through the plan codec, digests of read-back plans), after
/// `--warm=<s>` seconds built untimed (default 10), and prints their CPU
/// time a frame and its spread (`dart --verbose_gc` logs the builder's
/// collections); `--out` writes the last plan. `--at=<t>,…` with `--digests`
/// prints each time's digest, `--draw-census` its draws per pass by kind.
/// `--replica` builds over a replica as the player's build isolate does.
/// `--snapshot=<file>` starts a `--route` from that snapshot of it.
library;

import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_particles/minecraft2.dart'
    show ParticleWorkers, vertexBlocks;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:prismarine_frame/prismarine_frame.dart';

import 'draw_census.dart';
import 'look_replica.dart';
import 'plan_digest.dart';
import 'schedule_check.dart';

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
  LookPasses.wholePlans = out != null;
  final from = double.tryParse(_opt(args, 'build-from') ?? '');
  final census = args.contains('--draw-census');
  final digests = args.contains('--digests') || census;
  final check = slice == null ? null : ScheduleCheck.fromArgs(args, slice);
  if (slice == null ||
      at == null ||
      (out == null && from == null && !digests && check == null)) {
    stdout.writeln(
      'usage: route_plan.dart --slice=<dir> --at=<t>[,<t>…] --out=<dir> '
      '[--window=WxH] [--build-from=<t> [--codec] [--warm=<s>]] [--digests] '
      '[--schedule[=<file>] [--verbose]]',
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
          // A route that booted on the owner's store (a Continue) reopens
          // its snapshot, as the player's replay does.
          store: replay.start!['store'] is String
              ? UserStore(replay.start!['store']! as String, writable: false)
              : null,
          dt: 1 / 60,
          log: (_) {},
        );
  g.scheduler = check?.scheduler;
  // --snapshot=<file>: the replay starts from that snapshot of the route,
  // as route_bench's does (no boot).
  final snap = switch (_opt(args, 'snapshot')) {
    final String p when replay != null =>
      GameSnapshot.open(p) ?? (throw ArgumentError('$p: not a snapshot')),
    _ => null,
  };
  if (snap != null) {
    if (replay!.hashAt(snap.frames) != snap.routeHash) {
      throw ArgumentError('${snap.path} is not a snapshot of this route');
    }
    g.readSnapshot(gameSnapRegistry(), snap.body());
    replay.skipTo(snap.frames);
  } else if (replay != null) {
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
  // --replica: the plans built over a replica of the session, as the
  // player's build isolate builds them with an isolate sim.
  final replica = args.contains('--replica') ? LookReplica(g) : null;
  CameraView? view(String name) {
    if (replica != null) return replica.cameraOf(name);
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

  List<({String name, bool hidden, int renderPriority})> active() =>
      replica?.active() ??
      [
        for (final s in g.scenes.active)
          (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
      ];
  String? shown() => firstDrawn3dScene(g.runtime.slice, active());
  final source =
      replica?.source() ??
      RuntimeFrameSource(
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
        // --cursor: the game's cursor at cursor 0, as the player draws it.
        cursorOf: args.contains('--cursor') ? () => _cursorOf(g) : null,
      );
  final look = LookPasses(slice)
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
  final rv = replica?.view;
  final particles = await RuntimeParticles.create(
    rv?.runtime ?? g.runtime,
    (agent, entry) => rv != null
        ? (entry.scene == null ? rv.findAgent(agent) != null : rv.isLive(entry))
        : entry.scene == null
        ? g.scenes.findAgent(agent)?.alive ?? false
        : g.scenes.agentOf(entry)?.alive ?? false,
    slice: slice,
    sim: rv?.store,
    // Every scene's entries (an episode's share names); the live ones draw.
    agents: g.runtime.slice.allAgents,
  );
  source.particleEmitters = particles;
  final sliceIndex = rv?.slice ?? g.runtime.slice;

  // The shown scene, then the UI scenes and other 3D scenes drawn over it.
  FramePlan? build(double step) {
    particles.beginBuild();
    source
      ..scene = shown()
      ..step = step;
    final over = layerSceneViews(sliceIndex, active(), source.scene, view);
    source.uiScenes = () => [for (final (n, c, _) in over) (n, c)];
    look
      ..shown = source.scene
      ..views = [
        for (final (i, v) in source.uiViews.indexed)
          LookView(over[i].$1, v, ui: over[i].$3),
      ];
    return builder.build(source);
  }

  final codec = args.contains('--codec');
  final warm = double.tryParse(_opt(args, 'warm') ?? '') ?? 10;
  // --native: role bytes through native blocks, as the player's build
  // isolate sends them (released once the next message is read).
  final native = args.contains('--native') ? NativePlanBlocks() : null;
  vertexBlocks = native;
  final writer = PlanWriter(sentThroughPort: native != null, store: native),
      reader = PlanReader();
  final buildSw = Stopwatch(), encodeSw = Stopwatch(), decodeSw = Stopwatch();
  var builds = 0, draws = 0, kept = 0;
  // Each timed frame's build and encode, in µs, for their spread.
  final buildTimes = <int>[], encodes = <int>[];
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
  // --clock=<file>: each frame's game time, for the profiler's windows.
  final clock = switch (_opt(args, 'clock')) {
    final String p => File(p).openSync(mode: FileMode.append),
    null => null,
  };
  // --read-hidden: the rigs of each scene that shows read ahead at its
  // switch, as the player's hold reads them (LookPlanMaker.readHidden).
  final readHidden = args.contains('--read-hidden');
  String? rigsOf;
  while (g.runtime.time < at) {
    // Worker pools start in the event loop.
    if (ParticleWorkers.workers > 0) {
      await Future<void>.delayed(Duration.zero);
    }
    final s = readHidden ? shown() : null;
    if (s != null && s != rigsOf) {
      rigsOf = s;
      final (rigs, bytes) = look.readRigs(g.runtime.slice, s);
      stdout.writeln(
        'read-hidden t=${g.runtime.time.toStringAsFixed(4)} $s: $rigs rigs, '
        '${bytes >> 10} KB',
      );
    }
    while (luaAt.isNotEmpty && g.runtime.time >= luaAt.first.$1) {
      g.runMain(luaAt.removeAt(0).$2);
    }
    script?.beforeTick();
    final dt = replay?.beforeTick(g) ?? 1 / 60;
    g.tick(dt);
    replica?.mirror();
    particles
      ..frameApplied()
      ..step(dt);
    final t = g.runtime.time;
    clock
      ?..writeStringSync('{"t":$t}\n')
      ..flushSync();
    if (check != null) {
      final scene = shown();
      check.frame(
        t,
        scene,
        g.scenes.scene(scene ?? '')?.camera?.name,
        () => build(dt),
      );
    }
    // In a --codec stretch: the digest of the plan read back, as the
    // player's runner gets it.
    double? due;
    if (digests && nextAt < ats.length && t >= ats[nextAt]) {
      if (codec && from != null && t >= from - warm) {
        due = ats[nextAt];
      } else {
        final p = build(dt);
        if (p != null) {
          stdout.writeln('digest t=${ats[nextAt]} ${planDigest(p)}');
          if (census) stdout.writeln(drawCensus(p));
        }
      }
      nextAt++;
    }
    void digestOf(FramePlan? p) {
      if (due != null && p != null) {
        stdout.writeln('digest t=$due ${planDigest(p)}');
      }
    }

    if (from == null || t < from - warm) continue;
    if (t < from) {
      // Untimed: the builder (and a JIT) warmed up on the frames before.
      final p = build(dt);
      if (codec) {
        final m = writer.write(p, const []);
        digestOf(reader.read(m).$1);
        if (native != null) writer.release(m.index - 1);
      }
      continue;
    }
    // The timed stretch's start, for a --verbose_gc log's window.
    if (builds == 0) stdout.writeln('build-from: t=${t.toStringAsFixed(3)}');
    final b0 = buildSw.elapsedMicroseconds;
    buildSw.start();
    var p = last = build(dt);
    buildSw.stop();
    buildTimes.add(buildSw.elapsedMicroseconds - b0);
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
      final e0 = encodeSw.elapsedMicroseconds;
      encodeSw.start();
      final m = writer.write(p, const []);
      encodeSw.stop();
      encodes.add(encodeSw.elapsedMicroseconds - e0);
      decodeSw.start();
      p = reader.read(m).$1;
      decodeSw.stop();
      if (native != null) writer.release(m.index - 1);
      // The plan as the player's runner gets it.
      last = p;
      digestOf(p);
    }
  }
  check?.summary();
  if (ParticleWorkers.workers > 0) {
    stdout.writeln('particle stages on the workers: ${ParticleWorkers.stages}');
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
    void spread(String what, List<int> us) {
      if (us.isEmpty) return;
      us.sort();
      String at(double q) =>
          (us[((us.length - 1) * q).round()] / 1000).toStringAsFixed(2);
      stdout.writeln(
        '$what ms: p50 ${at(0.5)}, p90 ${at(0.9)}, p95 ${at(0.95)}, '
        'p99 ${at(0.99)}, max ${at(1)}',
      );
    }

    spread('build', buildTimes);
    spread('encode', encodes);
    if (replica != null) stdout.writeln('source: ${source.changeCounts}');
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
  // A hidden shown scene (the pause menu) leaves no main pass.
  final mainDraws =
      plan.passes
          .whereType<RenderPassPlan>()
          .where((p) => p.name == 'main')
          .firstOrNull
          ?.allDraws
          .length ??
      0;
  stdout.writeln(
    't ${g.runtime.time.toStringAsFixed(3)}: ${source.camera?.agent}, '
    '$mainDraws main draws, ${builder.width}x${builder.height} → $out',
  );
  builder.warnings.forEach(stdout.writeln);
}

/// The game's cursor of [g] as the player's `gameCursorOf` gives it; null
/// while the game hides it or has no look.
GameCursor? _cursorOf(GameSession g) => switch (g.controls.cursorLook) {
  final look? when !g.controls.cursorHidden => GameCursor(
    x: g.controls.cursor.x,
    y: g.controls.cursor.y,
    texture: look.texture,
    size: look.size,
    offsetX: look.offsetX,
    offsetY: look.offsetY,
    color: look.color,
  ),
  _ => null,
};
