/// Builds S2's frame plan from a headless session at a chore time (the
/// frame builder over the runtime frame source, as the player builds it)
/// and compares it with a replay plan made from an oracle capture of the
/// same frame, pass by pass, draw by draw and member by member
/// (plan_diff.dart). Writes ours as a plan too, for the player's
/// --plan-replay.
///
/// ```
/// dart run tool/plan_check.dart <slice> <replay dir, or - for ours only>
///     [--script=OrderHallTreasureRoom201] [--command=<button Lua>]
///     [--chore=cs_Enter_1] [--time=3.5333] [--steps=<n>] [--out=<dir>]
///     [--prefs=<prefs.json>] [--timings] [--bench=<n>] [--bench-ticks] [-v]
///     [--hide-missing] [--summary] [--every=<lua>] [--dt=0.0333333] [--codec]
///     [--max-time=<s>]
/// ```
/// `--codec`: every plan goes through a plan writer and reader kept across
/// frames, as the player's build isolate sends it, and is used as read.
/// `--hide-missing` leaves out passes only one plan has (pass groups not
/// built yet); `--summary` prints one line per aligned pass; `--every` is
/// the Lua the capture's harness ran each frame (default: frame.sh's).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:prismarine_frame/prismarine_frame.dart';

import 'plan_diff.dart';

const _captureEvery =
    'if AgentExists("obj_bannersEllie201") and not '
    'AgentIsHidden("obj_bannersEllie201") then '
    'AgentHide("obj_bannersEllie201", true) '
    'AgentSetWorldPos("obj_bannersEllie201", Vector(0, -1000, 0)) end';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

Future<void> main(List<String> args) async {
  final pos = [
    for (final a in args)
      if (!a.startsWith('-') || a == '-') a,
  ];
  if (pos.length < 2) {
    stdout.writeln('usage: plan_check.dart <slice> <replay dir> [options]');
    return;
  }
  final slice = pos[0], replay = pos[1];
  final index = ShaderIndex.load(slice)!;
  final prefsFile = _opt(args, 'prefs');
  final prefs = prefsFile == null
      ? const RenderPrefs()
      : RenderPrefs.fromPrefs(
          (jsonDecode(File(prefsFile).readAsStringSync()) as Map).cast(),
        );
  final builder = FrameBuilder(index, prefs: prefs);
  late final GameSession g;
  g = GameSession(
    slice,
    log: (_) {},
    time: () => fixedTimeSeed + g.clock.floor(),
  );
  g.bootDebugEntry(
    g.bootEpisodeSet,
    _opt(args, 'script') ?? 'OrderHallTreasureRoom201',
    _opt(args, 'command'),
  );
  g.controls.focused = true;
  // The frame step the oracle's harness fixes (`dt 0.0333333`), which the
  // exe's motion blur intensity and scene clock read.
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

  // The shown 3D scene's camera, as the player's draw answers give it (an
  // episode's recap has no chore camera of the S1 kind).
  String? shownName() => firstDrawn3dScene(g.runtime.slice, [
    for (final s in g.scenes.active)
      (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
  ]);
  CameraView? shown() => switch (shownName()) {
    final n? => view(n),
    null => null,
  };

  final source = RuntimeFrameSource(
    g.runtime,
    cameraView: () => g.runtime.camera.current ?? shown(),
    step: double.parse(_opt(args, 'dt') ?? '0.0333333'),
    // The UI scenes with their cameras as the draw answers give them, and
    // their texts as the game resolved them this tick.
    uiScenes: () => uiSceneViews(g.runtime.slice, [
      for (final s in g.scenes.active)
        (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
    ], view),
    cursorOf: () => switch (g.controls.cursorLook) {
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
    },
    textOf: (name) => switch (g.scenes.findAgent(name)) {
      final a? => g.textOf(a),
      null => null,
    },
    texturesOf: (name) => switch (g.scenes.findAgent(name)) {
      final a? => g.textureOverridesOf(a),
      null => null,
    },
    dustersOf: () => switch (shownName()) {
      final n? => switch (g.scenes.scene(n)) {
        final sc? => enlightenOf(g).dusterRequests(sc),
        null => const [],
      },
      null => const [],
    },
    // The probe-lit agents' SH and the shown scene's Enlighten maps with
    // this frame's solve.
    probeShOf: (name) => switch (shownName()) {
      final n? => switch (g.scenes.scene(n)) {
        final sc? => enlightenOf(g).probeSH(sc, name),
        null => null,
      },
      null => null,
    },
    enlightenOf: () => switch (shownName()) {
      final n? => switch (g.scenes.scene(n)) {
        final sc? => enlightenOf(g).maps(sc),
        null => const [],
      },
      null => const [],
    },
  );
  final codec = args.contains('--codec');
  final writer = PlanWriter(), reader = PlanReader();
  final codecSw = Stopwatch();
  var codecInts = 0, codecBytes = 0;
  // The plan as the player's UI isolate gets it (with --codec).
  FramePlan? built() {
    final p = builder.build(source..scene = shownName());
    if (!codec) return p;
    codecSw.start();
    final m = writer.write(p, builder.potentialDraws);
    final (back, _) = reader.read(m);
    codecSw.stop();
    codecInts += m.intCount;
    for (final b in m.bytes) {
      codecBytes += b.length;
    }
    return back;
  }

  final chore = _opt(args, 'chore') ?? 'cs_Enter_1';
  final want = double.parse(_opt(args, 'time') ?? '3.5333');
  FramePlan? plan;
  final totals = <String, double>{};
  // The capture harness's per-frame Lua (the s2r research tools' frame.sh:
  // Ellie's banner hidden and moved away), run before each tick.
  final every = _opt(args, 'every') ?? _captureEvery;
  // --max-time: how far the session may run to the chore (default 300 s).
  final maxTime = double.parse(_opt(args, 'max-time') ?? '300');
  for (var i = 0; i < 200000 && g.runtime.time < maxTime; i++) {
    if (every.isNotEmpty) g.lua.sm.doString(every);
    g.tick();
    // Every frame, as the player builds it: the plan carries the last
    // frame's view and the scene clock.
    plan = built();
    _sum(totals, builder.timings);
    final at = [
      for (final c in g.runtime.engine.playing)
        if (c.data.name.contains(chore)) c.controller.time,
    ];
    if (at.isNotEmpty && at.first >= want - 1e-4) break;
  }
  // --steps: frames past the chore time, as frame.sh's FRAME_STEPS takes a
  // capture past the chore's end.
  for (var k = int.parse(_opt(args, 'steps') ?? '0'); k > 0; k--) {
    if (every.isNotEmpty) g.lua.sm.doString(every);
    g.tick();
    plan = built();
  }
  // --bench=<n>: the last frame built n more times on the same state, its
  // groups' CPU time averaged (the plan written is the one built before);
  // with --bench-ticks, the game ticks before each, as the player's frames
  // move it (the build's time only).
  if (int.tryParse(_opt(args, 'bench') ?? '') case final n? when n > 0) {
    totals.clear();
    final ticks = args.contains('--bench-ticks');
    final sw = Stopwatch();
    codecSw.reset();
    final decSw = Stopwatch();
    codecInts = codecBytes = 0;
    for (var k = 0; k < n; k++) {
      if (ticks) {
        if (every.isNotEmpty) g.lua.sm.doString(every);
        g.tick();
      }
      sw.start();
      final p = builder.build(source..scene = shownName());
      sw.stop();
      if (codec) {
        codecSw.start();
        final m = writer.write(p, builder.potentialDraws);
        codecSw.stop();
        decSw.start();
        reader.read(m);
        decSw.stop();
        codecInts += m.intCount;
        for (final b in m.bytes) {
          codecBytes += b.length;
        }
      }
      _sum(totals, builder.timings);
    }
    stdout.writeln(
      'bench: ${(sw.elapsedMicroseconds / 1000 / n).toStringAsFixed(2)} ms '
      'a frame over $n',
    );
    if (codec) {
      String ms(Stopwatch w) =>
          (w.elapsedMicroseconds / 1000 / n).toStringAsFixed(2);
      stdout.writeln(
        'codec: ${ms(codecSw)} ms encode, ${ms(decSw)} ms decode a frame, '
        '${codecInts ~/ n} ints and ${codecBytes ~/ n} new bytes a frame, '
        'table ${writer.tableSize}',
      );
    }
  }
  if (args.contains('--timings') || _opt(args, 'bench') != null) {
    // The builder's CPU time per pass group, averaged over the frames
    // built (headless, JIT: a guide to where the time goes, not a measure).
    final n = totals.remove('#') ?? 1;
    for (final MapEntry(:key, :value) in totals.entries) {
      stdout.writeln(
        '${key.padRight(16)} ${(value / n).toStringAsFixed(2)} ms',
      );
    }
  }
  if (plan == null) {
    stderr.writeln('no camera at the chore time');
    exitCode = 1;
    return;
  }
  for (final w in builder.warnings) {
    stdout.writeln('builder: $w');
  }
  // `-` for the replay dir: only our plan, for --plan-replay (a moment no
  // oracle capture has a replay plan of).
  PlanDiff? diff;
  if (replay != '-') {
    final exe = planFromJson(
      jsonDecode(File('$replay/plan.json').readAsStringSync())
          as Map<String, Object?>,
      (name) => File('$replay/blob/$name').readAsBytesSync(),
      format: planFormat,
    );
    diff = PlanDiff(
      index,
      verbose: args.contains('-v'),
      hideMissing: args.contains('--hide-missing'),
    )..compare(plan, exe);
    if (args.contains('--summary')) {
      for (final (name, same, differ) in diff.passes) {
        stdout.writeln('$name: $same same, $differ differ');
      }
    } else {
      diff.lines.forEach(stdout.writeln);
    }
    stdout.writeln('${diff.same} same, ${diff.differ} differ');
  }
  if (_opt(args, 'out') case final out?) {
    Directory(out).createSync(recursive: true);
    if (diff != null) {
      File('$out/targets.json').writeAsStringSync(jsonEncode(diff.targetPairs));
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
  }
}

void _sum(Map<String, double> totals, Map<String, double> t) {
  if (t.isEmpty) return;
  totals['#'] = (totals['#'] ?? 0) + 1;
  for (final MapEntry(:key, :value) in t.entries) {
    totals[key] = (totals[key] ?? 0) + value;
  }
}
