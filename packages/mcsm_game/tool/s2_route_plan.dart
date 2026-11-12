/// Replays a recorded route headless (as route_lua does) and at each given
/// game time builds S2's frame plan as the player builds it, then prints
/// its passes, each with its draws' labels (`--draws=<substring>` keeps
/// the labels holding it; `--passes=<substring>` the passes), and the
/// frame's warnings. The plan is built every frame from a second before
/// each time on, so it carries the last frame's view as in play.
/// `--out=<dir>` writes the last time's plan there (`plan.json`, `blob/`),
/// for s2_plan_check's diff or the player's `--s2-replay`.
/// `--build-from=<t>` builds every frame from t on and prints the builds'
/// CPU time a frame (`--codec`: with the plan codec's encode and decode),
/// after `--warm=<s>` seconds of frames built untimed (default 10).
/// `--census=<file>` (with `--build-from`) writes every shader the built
/// frames draw or dispatch, a line each: how many frames, then its id;
/// `--clock=<file>` each frame's game time, which profile.dart windows by;
/// `--window=<w>x<h>` sizes the frame for that window as the player does.
/// ```
/// dart run tool/s2_route_plan.dart <route.jsonl> --slice=<dir>
///     --at=<t>[,<t>...] [--draws=<text>] [--passes=<text>] [--lua=<chunk>]
///     [--out=<dir>] [--window=<w>x<h>] [--rows] [--render-pref=<key>=<value> …]
///     [--build-from=<t> [--codec] …]
/// ```
library;

import 'dart:collection';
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

void main(List<String> args) {
  final pos = args.where((a) => !a.startsWith('--')).toList();
  final slice = _opt(args, 'slice');
  final atOpt = _opt(args, 'at');
  if (pos.isEmpty || slice == null || atOpt == null) {
    stdout.writeln(
      'usage: s2_route_plan.dart <route.jsonl> --slice=<dir> --at=<t>,… '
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
  late final GameSession g;
  g = GameSession(
    slice,
    time: () => replay.seed + g.clock.floor(),
    dt: 1 / 60,
    log: (_) {},
  );
  replay.bootWindow(g);
  // The route's start as the player boots it (its drive and idle pins).
  bootStart(g, replay.start!);
  // --rows: the G-buffer's opaque batches as kept rows (the player's form
  // with MCSM_S2_PULLED; the own-renderer design, R0c).
  // --render-pref=<key>=<value> (repeatable): a "Render - …" setting as
  // the game's prefs would give it (S2RenderPrefs.fromPrefs).
  final renderPrefs = <String, Object?>{
    for (final a in args)
      if (a.startsWith('--render-pref='))
        a.substring(14, a.indexOf('=', 14)): a.substring(
          a.indexOf('=', 14) + 1,
        ),
  };
  final builder = S2FrameBuilder(
    S2ShaderIndex.load(slice)!,
    prefs: S2RenderPrefs.fromPrefs(renderPrefs),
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
  final source = S2RuntimeFrameSource(
    g.runtime,
    // The shown scene's camera, as the player's draw answers give it.
    cameraView: () => switch (shownName()) {
      final n? => view(n),
      null => null,
    },
    uiScenes: () => s2UiSceneViews(g.runtime.slice, active(), view),
    textOf: (name) => switch (g.scenes.findAgent(name)) {
      final a? => g.textOf(a),
      null => null,
    },
    texturesOf: (name) => switch (g.scenes.findAgent(name)) {
      final a? => g.textureOverridesOf(a),
      null => null,
    },
    screenQuadsOf: () => g.screenOverlays.quads,
  );
  // --build-from=<t>: plans built from t on instead of a second before
  // each time, and their CPU time printed (with --codec, sent through the
  // plan codec as the player's build isolate does): the player's frames
  // over a stretch of the route, headless.
  final from = double.tryParse(_opt(args, 'build-from') ?? '');
  final codec = args.contains('--codec');
  final censusFile = _opt(args, 'census');
  final census = censusFile == null ? null : <String, int>{};
  final clockFile = _opt(args, 'clock');
  final clock = clockFile == null
      ? null
      : File(clockFile).openSync(mode: FileMode.append);
  // --warm=<s>: frames built untimed before --build-from (default 10 s).
  final warm = double.tryParse(_opt(args, 'warm') ?? '') ?? 10;
  // --slow=<ms>: each built frame that took longer, with its game time (a
  // first-use read that holds the build).
  final slowMs = double.tryParse(_opt(args, 'slow') ?? '');
  final writer = S2PlanWriter(), reader = S2PlanReader();
  final buildSw = Stopwatch(), encodeSw = Stopwatch(), decodeSw = Stopwatch();
  var builds = 0, draws = 0, kept = 0;
  var lastDraws = HashSet<S2DrawPlan>.identity();
  for (final at in ats) {
    S2FramePlan? plan;
    while (g.clock < at) {
      final dt = replay.beforeTick(g);
      if (dt == null) g.controls.focused = true;
      g.tick(dt ?? 1 / 30);
      source.step = dt ?? 1 / 30;
      clock
        ?..writeStringSync('{"t":${g.clock}}\n')
        ..flushSync();
      if (from != null && g.clock < from && g.clock >= from - warm) {
        // Untimed: the builder (and a JIT) warmed up on the frames before.
        plan = builder.build(source..scene = shownName());
        if (codec) {
          plan = reader.read(writer.write(plan, builder.potentialDraws)).$1;
        }
      } else if (g.clock >= (from ?? at - 1)) {
        final at = buildSw.elapsedMicroseconds;
        buildSw.start();
        plan = builder.build(source..scene = shownName());
        buildSw.stop();
        final ms = (buildSw.elapsedMicroseconds - at) / 1000;
        if (slowMs != null && ms > slowMs) {
          stdout.writeln(
            'slow t=${g.clock.toStringAsFixed(4)} build '
            '${ms.toStringAsFixed(1)} ms',
          );
        }
        builds++;
        // Draws the builder kept from its last frame (the same objects).
        final now = HashSet<S2DrawPlan>.identity();
        if (census != null) {
          final used = <String>{
            for (final p in plan?.passes ?? const <S2PassPlan>[])
              ...switch (p) {
                S2RenderPassPlan(:final draws) => [
                  for (final d in draws) ...[d.vertex, ?d.pixel],
                ],
                S2DispatchPlan(:final shader) => [shader],
              },
          };
          for (final s in used) {
            census[s] = (census[s] ?? 0) + 1;
          }
        }
        for (final p in plan?.passes ?? const <S2PassPlan>[]) {
          if (p is! S2RenderPassPlan) continue;
          for (final d in p.draws) {
            draws++;
            if (lastDraws.contains(d)) kept++;
            now.add(d);
          }
        }
        lastDraws = now;
        if (codec) {
          encodeSw.start();
          final m = writer.write(plan, builder.potentialDraws);
          encodeSw.stop();
          decodeSw.start();
          plan = reader.read(m).$1;
          decodeSw.stop();
        }
      } else {
        // The particles run every frame, drawn or not.
        builder.advanceParticles(source..scene = shownName());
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
    }
    if (lua != null) {
      for (final x in g.lua.sm.doString(lua)) {
        stdout.writeln(x);
      }
    }
    if (plan == null) continue;
    if (out != null && at == ats.last) _write(plan, out);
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
      if (p is S2RenderPassPlan) {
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
  if (censusFile != null) {
    File(censusFile).writeAsStringSync(
      (census!.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
          .map((e) => '${e.value}\t${e.key}\n')
          .join(),
    );
  }
}

/// A texture reference in a line: its file stem or kind.
String _texture(S2TextureRef t) => switch (t) {
  S2FileTexture(:final stem) => stem,
  _ => '${t.runtimeType}',
};

/// [plan] as s2_plan_check's `--out` writes it.
void _write(S2FramePlan plan, String out) {
  Directory('$out/blob').createSync(recursive: true);
  var n = 0;
  String put(Uint8List b) {
    final name = 'b${n++}';
    File('$out/blob/$name').writeAsBytesSync(b);
    return name;
  }

  File('$out/plan.json').writeAsStringSync(jsonEncode(planToJson(plan, put)));
}
