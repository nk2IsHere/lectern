/// Replays a recorded route headless (as route_lua does) and at each given
/// game time builds S2's frame plan as the player builds it, then prints its
/// passes with their draws' labels (`--draws=<text>`, `--passes=<text>`
/// filter) and the frame's warnings, building every frame from a second before
/// each time on. `--out=<dir>` writes the last time's plan (`plan.json`,
/// `blob/`) for plan_check or `--plan-replay` and `--digests` prints a hash of
/// that for each time (a `digest` line), `--part-digests` one for each part
/// of it (`part` lines, [planPartDigests]). `--build-from=<t>` builds every frame
/// from t on and prints the builds' CPU time a frame (`--codec`: with the plan
/// codec's encode and decode), after `--warm=<s>` seconds of frames built
/// untimed (default 10); `--census=<file>` writes every shader they draw or
/// dispatch, `--refusals=<file>` the draws that no effect draws, in the frames
/// and in each scene's listing as it opens; `--clock=<file>` each frame's time;
/// `--window=<w>x<h>` sizes the frame; `--forget` lets closed scenes go;
/// `--replica` builds over a replica of the session, as the player does.
/// ```
/// dart run tool/route_plan.dart <route.jsonl> --slice=<dir>
///     --at=<t>[,<t>...] [--draws=<text>] [--passes=<text>] [--lua=<chunk>]
///     [--out=<dir>] [--window=<w>x<h>] [--rows] [--render-pref=<k>=<v> …]
///     [--build-from=<t> [--codec] …] [--forget] [--digests] [--replica]
/// ```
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
import 'schedule_check.dart';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

Future<void> frameRoutePlan(List<String> args) async {
  final pos = args.where((a) => !a.startsWith('--')).toList();
  final slice = switch (_opt(args, 'slice')) {
    final String p => resolveSlice(p),
    null => null,
  };
  final atOpt = _opt(args, 'at');
  if (pos.isEmpty || slice == null || atOpt == null) {
    stdout.writeln(
      'usage: route_plan.dart <route.jsonl> --slice=<dir> --at=<t>,… '
      '[--draws=<text>] [--passes=<text>] [--lua=<chunk>]',
    );
    return;
  }
  final replay = InputReplay.file(pos.first);
  final ats = [for (final t in atOpt.split(',')) double.parse(t)]..sort();
  final drawsLike = _opt(args, 'draws');
  final passesLike = _opt(args, 'passes');
  final lua = _opt(args, 'lua');
  final out = _opt(args, 'out');
  final digests = args.contains('--digests');
  late final GameSession g;
  g = GameSession(
    slice,
    time: () => replay.seed + g.clock.floor(),
    // A route that booted on the owner's store (a Continue) reopens its
    // snapshot, as the player's replay does.
    store: replay.start!['store'] is String
        ? UserStore(replay.start!['store']! as String, writable: false)
        : null,
    dt: 1 / 60,
    log: (_) {},
    // --preload: the session preloads as the player's does, which also
    // gives the scheduler the player's predictions.
    preload: args.contains('--preload'),
  );
  // --schedule[=<file>]: the episode's preload schedule (default: its
  // cooked/schedule.json) followed over the replay, its coverage of each
  // switch's and cut's first plan printed (ScheduleCheck).
  final check = ScheduleCheck.fromArgs(args, slice);
  g.scheduler = check?.scheduler;
  // --snapshot=<file>: the replay starts from that snapshot of the route,
  // as route_bench's does (no boot).
  final snap = switch (_opt(args, 'snapshot')) {
    final String p =>
      GameSnapshot.open(p) ?? (throw ArgumentError('$p: not a snapshot')),
    _ => null,
  };
  if (snap != null) {
    if (replay.hashAt(snap.frames) != snap.routeHash) {
      throw ArgumentError('${snap.path} is not a snapshot of this route');
    }
    g.readSnapshot(gameSnapRegistry(), snap.body());
    replay.skipTo(snap.frames);
  } else {
    replay.bootWindow(g);
    // The route's start as the player boots it (its drive and idle pins).
    bootStart(g, replay.start!);
  }
  // --rows: the G-buffer's opaque batches as kept rows (the player's form
  // over a cooked slice; the own-renderer design, R0c).
  // --render-pref=<key>=<value> (repeatable): a "Render - …" setting as
  // the game's prefs would give it (RenderPrefs.fromPrefs).
  final renderPrefs = <String, Object?>{
    for (final a in args)
      if (a.startsWith('--render-pref='))
        a.substring(14, a.indexOf('=', 14)): a.substring(
          a.indexOf('=', 14) + 1,
        ),
  };
  final builder = EffectPasses(
    ShaderIndex.load(slice)!,
    prefs: RenderPrefs.fromPrefs(renderPrefs),
  )..rows = args.contains('--rows');
  if (RegExp(r'^(\d+)x(\d+)$').firstMatch(_opt(args, 'window') ?? '')
      case final m?) {
    builder.fitWindow(int.parse(m[1]!), int.parse(m[2]!));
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
  String? shownName() => firstDrawn3dScene(g.runtime.slice, active());
  // --replica: the plans built over a replica of the session fed each
  // frame's snapshot and draw answer, as the player's build isolate builds
  // them over its packed poses.
  final replica = args.contains('--replica') ? LookReplica(g) : null;
  String? sceneOf() => replica == null ? shownName() : replica.view.bottomScene;
  final source =
      replica?.frameSource() ??
      RuntimeFrameSource(
        g.runtime,
        // The shown scene's camera, as the player's draw answers give it.
        cameraView: () => switch (shownName()) {
          final n? => view(n),
          null => null,
        },
        uiScenes: () => uiSceneViews(g.runtime.slice, active(), view),
        textOf: (name) => switch (g.scenes.findAgent(name)) {
          final a? => g.textOf(a),
          null => null,
        },
        texturesOf: (name) => switch (g.scenes.findAgent(name)) {
          final a? => g.textureOverridesOf(a),
          null => null,
        },
        screenQuadsOf: () => g.screenOverlays.quads,
        // The shown scene's Enlighten maps, probe SH and duster passes.
        enlightenOf: () => switch (g.scenes.scene(shownName() ?? '')) {
          final sc? => enlightenOf(g).maps(sc),
          null => const [],
        },
        probeShOf: (name) => switch (g.scenes.scene(shownName() ?? '')) {
          final sc? => enlightenOf(g).probeSH(sc, name),
          null => null,
        },
        dustersOf: () => switch (g.scenes.scene(shownName() ?? '')) {
          final sc? => enlightenOf(g).dusterRequests(sc),
          null => const [],
        },
      );
  // --build-from=<t>: plans built from t on instead of a second before
  // each time, and their CPU time printed (with --codec, sent through the
  // plan codec as the player's build isolate does): the player's frames
  // over a stretch of the route, headless.
  final from = double.tryParse(_opt(args, 'build-from') ?? '');
  final codec = args.contains('--codec');
  // What the messages carried: ints, doubles, byte blocks and their bytes.
  final sent = [0, 0, 0, 0];
  final censusFile = _opt(args, 'census');
  final census = censusFile == null ? null : <String, int>{};
  // --refusals=<file>: every draw made anew that no effect draws, by pass
  // type, reason and CRC, with a label of each (sliceProgramCensus).
  final refusalsFile = _opt(args, 'refusals');
  final refusals = <String, (int, String)>{};
  if (refusalsFile != null) {
    sliceProgramCensus = (passType, label, key, reason) {
      final k = '$passType\t${key.crc}\t$reason';
      final (n, first) = refusals[k] ?? (0, label);
      refusals[k] = (n + 1, first);
    };
  }
  // With --refusals each scene, the UI scenes too, is listed whole when it
  // first becomes active, as the player's warm-up lists a scene's every
  // agent, hidden ones and those its Lua made (EffectPasses.warmScene), by
  // a builder of its own that leaves the drawn frames alone.
  final warmed = <String>{};
  final warmBuilder = refusalsFile == null
      ? null
      : EffectPasses(
          ShaderIndex.load(slice)!,
          prefs: RenderPrefs.fromPrefs(renderPrefs),
        );
  void warmActive() {
    for (final s in g.scenes.active) {
      if (!warmed.add(s.name)) continue;
      final w = warmBuilder!.warmScene(
        RuntimeFrameSource(
          g.runtime,
          cameraView: () => view(s.name) ?? source.cameraView(),
          scene: s.name,
          step: 0,
          textOf: source.textOf,
          texturesOf: source.texturesOf,
        ),
        own: true,
        post: true,
      );
      if (w == null) {
        stdout.writeln('refusals: ${s.name} not listed, no camera');
        continue;
      }
      while (!w.done) {
        w.next();
      }
    }
  }

  // With --programs=<file> the programs that the draws take in the player's
  // runner with the cooked forms of the pulled passes among them. It also
  // counts the draws that read the lightmap or Enlighten coordinates
  // (ProgramTally). The app's records come from the checkout's built player.
  final programsFile = _opt(args, 'programs');
  final programs = programsFile == null ? null : ProgramTally();
  final choice = programs == null
      ? null
      : CookedChoice.forSlice(
          slice,
          own: appProgramRecords('${mcsmRoot()}/apps/mcsm_player'),
        );
  final clockFile = _opt(args, 'clock');
  final clock = clockFile == null
      ? null
      : File(clockFile).openSync(mode: FileMode.append);
  // --warm=<s>: frames built untimed before --build-from (default 10 s).
  final warm = double.tryParse(_opt(args, 'warm') ?? '') ?? 10;
  // --slow=<ms>: each built frame that took longer, with its game time (a
  // first-use read that holds the build) and its draws made anew per pass.
  final slowMs = double.tryParse(_opt(args, 'slow') ?? '');
  // --native: role bytes through native blocks, as the player's build
  // isolate sends them (released once the next message is read).
  final native = args.contains('--native') ? NativePlanBlocks() : null;
  vertexBlocks = native;
  final writer = PlanWriter(sentThroughPort: native != null, store: native),
      reader = PlanReader();
  final buildSw = Stopwatch(), encodeSw = Stopwatch(), decodeSw = Stopwatch();
  var builds = 0, draws = 0, kept = 0;
  // --kept-by-pass: per pass (digits dropped from its name), draws a frame
  // and how many were the last frame's objects (what the builder makes anew).
  final byPass = args.contains('--kept-by-pass') ? <String, List<int>>{} : null;
  var lastDraws = HashSet<Object>.identity();
  final forget = args.contains('--forget') ? _Forget(g, builder, source) : null;
  // --switch-warm: at each frame another scene shows, the scene is listed
  // whole first, as the player's switch hold lists an opened scene
  // (FramePlanMaker.warmNext) before its first plan; its time printed.
  final switchWarm = args.any((a) => a.startsWith('--switch-warm'));
  // --switch-warm=shared: the listing in the frames' own memos.
  final warmShared = args.contains('--switch-warm=shared');
  // --read-hidden: with --switch-warm, the scene's hidden agents'
  // skinned vertices read after its listing (FramePlanMaker.readHidden).
  final readHidden = args.contains('--read-hidden');
  String? lastShown;
  // --list-ahead=<scene>: before the first frame, <scene> listed as a
  // prediction lists it (FramePlanMaker.warmNext ahead of its open, the
  // slice's agents) in steps of --list-budget ms (default 2), the rigs'
  // material props read first as the player has them: each step over
  // twice its budget printed, with the agent it ended on.
  if (_opt(args, 'list-ahead') case final ahead?) {
    final budget = double.tryParse(_opt(args, 'list-budget') ?? '') ?? 2;
    // The player reads the rigs' material props on an isolate at its start
    // (SliceAssets.warmRigs), long before it lists a scene ahead.
    builder.assets.readRigs();
    final w = builder.warmScene(
      SliceFrameSource(g.runtime.slice, ahead, prefs: () => source.prefs),
      own: true,
      post: true,
    )!;
    final all = Stopwatch()..start();
    var steps = 0, over = 0, draws = 0;
    var worst = 0.0;
    while (!w.done) {
      final sw = Stopwatch()..start();
      final n = w.next(budgetMs: budget).length;
      final ms = sw.elapsedMicroseconds / 1000;
      steps++;
      draws += n;
      if (ms > worst) worst = ms;
      if (ms > 2 * budget) {
        over++;
        stdout.writeln(
          'step ${ms.toStringAsFixed(1)} ms, $n draws, to agent '
          '${w.listed.lastOrNull}',
        );
      }
    }
    stdout.writeln(
      'listed $ahead: $draws draws in $steps steps, '
      '${all.elapsedMilliseconds} ms, $over over ${2 * budget} ms, '
      'worst ${worst.toStringAsFixed(1)} ms',
    );
  }
  for (final at in ats) {
    FramePlan? plan;
    while (g.clock < at) {
      // Worker pools start in the event loop.
      if (ParticleWorkers.workers > 0) {
        await Future<void>.delayed(Duration.zero);
      }
      final dt = replay.beforeTick(g);
      if (dt == null) g.controls.focused = true;
      g.tick(dt ?? 1 / 30);
      replica?.mirror();
      source.step = dt ?? 1 / 30;
      if (warmBuilder != null) warmActive();
      if (check != null) {
        final shown = shownName();
        check.frame(
          g.clock,
          shown,
          g.scenes.scene(shown ?? '')?.camera?.name,
          () => builder.build(source..scene = shown),
        );
      }
      clock
        ?..writeStringSync('{"t":${g.clock}}\n')
        ..flushSync();
      if (from != null && g.clock < from && g.clock >= from - warm) {
        // Untimed: the builder (and a JIT) warmed up on the frames before.
        forget?.check();
        plan = builder.build(source..scene = sceneOf());
        if (codec) {
          plan = reader.read(writer.write(plan, builder.potentialDraws)).$1;
        }
      } else if (g.clock >= (from ?? at - 1)) {
        final shown = shownName();
        if (switchWarm && shown != null && shown != lastShown) {
          final sw = Stopwatch()..start();
          final w = builder.warmScene(
            RuntimeFrameSource(
              g.runtime,
              cameraView: source.cameraView,
              scene: shown,
              step: 0,
            ),
            own: true,
            memos: warmShared,
          );
          var n = 0;
          while (w != null && !w.done) {
            n += w.next().length;
          }
          stdout.writeln(
            'switch-warm t=${g.clock.toStringAsFixed(4)} $shown: $n draws '
            'listed in ${sw.elapsedMilliseconds} ms',
          );
          if (readHidden) {
            sw.reset();
            final (meshes, bytes) = builder.readHidden(
              RuntimeFrameSource(
                g.runtime,
                cameraView: () => null,
                scene: shown,
              ),
            );
            stdout.writeln(
              'read-hidden t=${g.clock.toStringAsFixed(4)} $shown: $meshes '
              'skinned meshes, ${bytes >> 10} KB in ${sw.elapsedMilliseconds} ms',
            );
          }
        }
        if (shown != lastShown) {
          stdout.writeln('shown t=${g.clock.toStringAsFixed(4)} $shown');
        }
        lastShown = shown;
        final at = buildSw.elapsedMicroseconds;
        forget?.check();
        buildSw.start();
        plan = builder.build(source..scene = sceneOf());
        buildSw.stop();
        final ms = (buildSw.elapsedMicroseconds - at) / 1000;
        if (slowMs != null && ms > slowMs) {
          stdout.writeln(
            'slow t=${g.clock.toStringAsFixed(4)} build '
            '${ms.toStringAsFixed(1)} ms '
            '${[for (final MapEntry(:key, :value) in builder.timings.entries)
              if (value >= 1) '$key=${value.toStringAsFixed(1)}'].join(' ')}',
          );
        }
        builds++;
        // Draws the builder kept from its last frame (the same objects).
        final now = HashSet<Object>.identity();
        if (census != null) {
          final used = <String>{
            for (final p in plan?.passes ?? const <PassPlan>[])
              ...switch (p) {
                RenderPassPlan(:final draws) => [
                  for (final d in draws) ...[d.vertex, ?d.pixel],
                ],
                DispatchPlan(:final shader) => [shader],
              },
          };
          for (final s in used) {
            census[s] = (census[s] ?? 0) + 1;
          }
        }
        if (plan != null) programs?.plan(plan, choice);
        for (final p in plan?.passes ?? const <PassPlan>[]) {
          if (p is DispatchPlan) {
            final counts =
                byPass?['dispatch ${p.name.replaceAll(RegExp(r'\d+'), '#')}'] ??=
                    [0, 0, 0];
            counts?[2]++;
            counts?[0]++;
            if (lastDraws.contains(p)) counts?[1]++;
            now.add(p);
            continue;
          }
          if (p is! RenderPassPlan) continue;
          final counts = byPass?[p.name.replaceAll(RegExp(r'\d+'), '#')] ??= [
            0,
            0,
            0,
          ];
          counts?[2]++;
          for (final d in p.draws) {
            draws++;
            final again = lastDraws.contains(d);
            if (again) kept++;
            counts?[0]++;
            if (again) counts?[1]++;
            now.add(d);
          }
        }
        if (slowMs != null && ms > slowMs) {
          final anew = <String, int>{};
          for (final p in plan?.passes ?? const <PassPlan>[]) {
            if (p is! RenderPassPlan) continue;
            for (final d in p.draws) {
              if (lastDraws.contains(d)) continue;
              final k = p.name.replaceAll(RegExp(r'\d+'), '#');
              anew[k] = (anew[k] ?? 0) + 1;
            }
          }
          stdout.writeln('anew t=${g.clock.toStringAsFixed(4)} $anew');
        }
        lastDraws = now;
        if (codec) {
          encodeSw.start();
          final m = writer.write(plan, builder.potentialDraws);
          encodeSw.stop();
          sent[0] += m.intCount;
          sent[1] += m.doubles.length;
          sent[2] += m.bytes.length;
          for (final b in m.bytes) {
            sent[3] += b.length;
          }
          decodeSw.start();
          plan = reader.read(m).$1;
          decodeSw.stop();
          if (native != null) writer.release(m.index - 1);
        }
      } else {
        // The particles run every frame, drawn or not.
        builder.advanceParticles(source..scene = sceneOf());
      }
    }
    stdout.writeln(
      '> t=${g.clock.toStringAsFixed(4)} frame=${g.frame} '
      'cursor ${g.controls.cursorHidden ? 'hidden' : 'shown'}',
    );
    for (final q in g.screenOverlays.quads) {
      stdout.writeln('  overlay $q');
    }
    if (from != null && builds > 0) {
      String ms(Stopwatch w) =>
          (w.elapsedMicroseconds / 1000 / builds).toStringAsFixed(2);
      stdout.writeln(
        'built $builds frames: ${ms(buildSw)} ms a frame'
        '${codec ? ', encode ${ms(encodeSw)}, decode ${ms(decodeSw)}' : ''}'
        ', ${draws ~/ builds} draws a frame, ${kept ~/ builds} kept',
      );
      if (replica != null) {
        stdout.writeln(
          'source: ${source.changeCounts}; gathers of changed agents '
          '${changeCounts[0]}, of every agent ${changeCounts[1]}; rows of '
          'changed runs ${changeCounts[2]}, of every run ${changeCounts[3]}; '
          'agents visited ${changeCounts[4]}, changed ${changeCounts[5]}; '
          'change checks $changeChecks, $changeMisses differ',
        );
      }
      if (codec) {
        stdout.writeln(
          'messages a frame: ${sent[0] ~/ builds} ints, '
          '${sent[1] ~/ builds} doubles, ${sent[2] / builds} byte blocks of '
          '${sent[3] ~/ builds} bytes',
        );
      }
      final rows = [...?byPass?.entries]
        ..sort((a, b) => (b.value[0] - b.value[1]) - (a.value[0] - a.value[1]));
      for (final MapEntry(:key, :value) in rows) {
        stdout.writeln(
          '  pass $key: ${(value[2] / builds).toStringAsFixed(1)} a frame, '
          '${(value[0] / builds).toStringAsFixed(1)} draws, '
          '${((value[0] - value[1]) / builds).toStringAsFixed(1)} made anew',
        );
      }
    }
    if (lua != null) {
      for (final x in g.lua.sm.doString(lua)) {
        stdout.writeln(x);
      }
    }
    if (plan == null) continue;
    if (out != null && at == ats.last) _write(plan, out);
    if (digests) stdout.writeln('digest t=$at ${planDigest(plan)}');
    if (args.contains('--part-digests')) {
      planPartDigests(plan).forEach((k, v) => stdout.writeln('part t=$at $k $v'));
    }
    if (args.contains('--draw-census')) stdout.writeln(drawCensus(plan));
    // The shown camera and what decides its depth of field.
    if (source.camera case final c?) {
      final k = c.keys, sk = source.sceneKeys;
      stdout.writeln(
        'camera ${c.agent} fov ${c.fovDegrees} dof ${k('Depth Of Field Enabled')} '
        'near ${k('07a3cf79cb7694b3')} far ${k('6f816a37d1b2736e')} '
        'nearMax ${k('f13008a477ae9814')} farMax ${k('e80f2151b587e5a1')} '
        'scene dof ${sk('FX DOF Enabled')} near ${sk('FX DOF Near')} '
        'far ${sk('FX DOF Far')}',
      );
    }
    for (final p in plan.passes) {
      if (passesLike != null && !p.name.contains(passesLike)) continue;
      if (p is RenderPassPlan) {
        if (drawsLike != null &&
            !p.draws.any((d) => d.label.contains(drawsLike))) {
          continue;
        }
        stdout.writeln('pass ${p.name}: ${p.draws.length} draws');
        for (final d in p.draws) {
          if (drawsLike != null && !d.label.contains(drawsLike)) continue;
          stdout.writeln('  ${d.label}');
          // With a draw filter: the draw's programs, state and textures.
          if (drawsLike == null) continue;
          final st = d.state;
          stdout.writeln(
            '    ${d.vertex} | ${d.pixel} depth ${st.depthTest} '
            '${st.depthFunc} write ${st.depthWrite} cull ${st.cull} '
            'blend ${st.blends.isEmpty ? '-' : '${st.blends.first.enabled} '
                      '${st.blends.first.color}'}',
          );
          for (final MapEntry(:key, :value)
              in d.pixelResources.textures.entries) {
            stdout.writeln('    $key: ${_texture(value)}');
          }
        }
      } else {
        stdout.writeln('pass ${p.name}');
      }
    }
    for (final w in builder.warnings) {
      stdout.writeln('warning: $w');
    }
  }
  check?.summary();
  if (ParticleWorkers.workers > 0) {
    stdout.writeln('particle stages on the workers: ${ParticleWorkers.stages}');
  }
  if (programsFile != null) {
    File(programsFile).writeAsStringSync(jsonEncode(programs!.toJson()));
  }
  if (refusalsFile != null) {
    File(refusalsFile).writeAsStringSync(
      [
        for (final MapEntry(:key, :value) in refusals.entries)
          '${value.$1}\t$key\t${value.$2}\n',
      ].join(),
    );
  }
  if (censusFile != null) {
    File(censusFile).writeAsStringSync(
      (census!.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
          .map((e) => '${e.value}\t${e.key}\n')
          .join(),
    );
  }
}

/// A texture reference in a line: its file stem or kind.
String _texture(TextureRef t) => switch (t) {
  FileTexture(:final stem) => stem,
  _ => '${t.runtimeType}',
};

/// [plan] as plan_check's `--out` writes it.
void _write(FramePlan plan, String out) {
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
}

/// `--forget`: what the builder and the frame source keep for the agents a
/// scene's close takes out of the game let go before the next build, as
/// the player's plan maker does (FramePlanMaker._agentsChanged). With
/// `--build-from=0` the builder's state is then the player's from a route's
/// start (kept draws, the batched skinning's places), which a replay from a
/// snapshot does not build.
final class _Forget {
  _Forget(this.g, this.builder, this.source);
  final GameSession g;
  final EffectPasses builder;
  final RuntimeFrameSource source;
  int _epoch = -1;
  Set<String> _scenes = {}, _live = {};

  void check() {
    final slice = g.runtime.slice;
    if (slice.agentEpoch == _epoch) return;
    _epoch = slice.agentEpoch;
    final scenes = {for (final s in g.scenes.active) s.name.toLowerCase()};
    final closed = _scenes.any((s) => !scenes.contains(s));
    _scenes = scenes;
    final now = {for (final a in g.scenes.liveAgents) a.name.toLowerCase()};
    if (!closed) {
      _live.addAll(now);
      return;
    }
    final left = _live.difference(now);
    _live = now;
    if (left.isEmpty || !GameSession.free) return;
    builder.forgetAgents(left);
    source.forgetAgents(left);
  }
}
