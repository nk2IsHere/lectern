/// Prints a number for the frames of every scene with a look, without a GPU.
/// It starts the entries of the debug menu of each overlay one after the other
/// and builds the frames from the first one that shows a 3D scene. A line has
/// the overlay, the entry, the frame, the scene, the count of the passes and
/// the digest of the whole plan: every pass with its programs, targets,
/// bindings and bytes. Two runs with equal lines give the GPU equal work.
/// ```
/// dart run tool/look_plans.dart <overlay>... [--look=<id>] [--only=<regex>]
///     [--every] [--program=<library>] [--frames=120] [--option=<key>=<value>]... [--write=<dir>]
/// ```
/// It takes the first entry of each script, and with `--every` all of them.
/// `--program` takes the look from the compiled program of the mod. `--only`
/// takes the entries whose text it matches. `--write` also writes each
/// listed plan as JSON with a digest in the place of its bytes, for `diff`.
library;

import 'dart:io';
import 'dart:isolate';

import 'package:lectern_mod/host.dart' show modApi;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart' hide Program;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:prismarine_programs/host.dart' show Program, ProgramHandle;

import 'src/build_mods.dart';
import 'src/plan_digest.dart';

/// The frames after the first one of a scene that get a line. The light of a
/// scene settles in the first ones.
const _listed = {0, 1, 2, 5, 10, 20, 40, 80, 119, 200, 400, 800};

/// The frames of the game without a 3D scene after which an entry is left.
const _mostEmpty = 900;

const _step = 1 / 60;

Future<void> main(List<String> args) async {
  final overlays = args.where((a) => !a.startsWith('-')).toList();
  if (overlays.isEmpty) {
    stdout.writeln('usage: look_plans.dart <overlay>... [--only=<regex>]');
    exit(2);
  }
  final only = RegExp(_opt(args, 'only') ?? '');
  final program = switch (_opt(args, 'program')) {
    final path? => (await Program.start(
      File(path),
      api: modApi,
      onLog: stderr.writeln,
    )).handle,
    null => null,
  };
  for (final o in overlays) {
    final entries = await Isolate.run(
      () => GameSession(
        resolveSlice(o),
        log: (_) {},
        timeSeed: fixedTimeSeed,
      ).debugMenuEntries(),
    );
    final every = args.contains('--every'), scripts = <String>{};
    for (final e in entries) {
      if (e.script == null || !only.hasMatch(e.text)) continue;
      if (!scripts.add(e.script!.replaceAll('.lua', '')) && !every) continue;
      try {
        // The meshes and textures of an entry go with its isolate.
        (await Isolate.run(
          () => _framesOf(o, e, args, program),
        )).forEach(stdout.writeln);
      } on Object catch (x) {
        stdout.writeln('$o\t${e.text}\t${'$x'.split('\n').first}');
      }
    }
  }
  exit(0);
}

String? _opt(List<String> args, String name) => [
  for (final a in args)
    if (a.startsWith('--$name=')) a.substring(name.length + 3),
].firstOrNull;

List<String> _framesOf(
  String overlay,
  DebugMenuEntry e,
  List<String> args,
  ProgramHandle? program,
) {
  registerBuildMods();
  final waits = !args.contains('--option=$vibrantWaitKey=0');
  if (program != null) {
    FrameLooks.register(
      ProgramLook(
        vibrantId,
        // The cells of a scene take longer than a call of the game may.
        join: programLook(program, limit: waits ? 0 : 250),
        folders: vibrantLook(vibrantFolder()!).folders,
        log: stderr.writeln,
      ),
    );
  }
  final slice = resolveSlice(overlay);
  final g = GameSession(slice, timeSeed: fixedTimeSeed, log: (_) {})
    ..setDevice(1920, 1080)
    ..controls.focused = true;
  g.bootDebugEntry(g.bootEpisodeSet, e.script!, e.command);
  String? shown() => firstDrawn3dScene(g.runtime.slice, [
    for (final s in g.scenes.active)
      (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
  ]);
  final source = RuntimeFrameSource(
    g.runtime,
    cameraView: () {
      final cam = g.scenes.scene(shown() ?? '')?.camera;
      if (cam == null) return null;
      final clip = cameraClipPlanes(g, cam);
      return CameraView(
        cam.name,
        cameraFov(g, cam),
        near: clip.near,
        far: clip.far,
      );
    },
    texturesOf: (n) => switch (g.scenes.findAgent(n)) {
      final a? => g.textureOverridesOf(a),
      null => null,
    },
  );
  final passes = switch (ShaderIndex.load(slice)) {
    final index? when sliceEngine(slice) == TracedExe.minecraft2 =>
      EffectPasses(index)..rows = true,
    _ => LookPasses(slice),
  };
  passes
    ..width = 1920
    ..height = 1080
    ..prefs = RenderPrefs.fromPrefs({
      FrameLooks.key: _opt(args, 'look') ?? vibrantId,
      vibrantWaitKey: '1',
      for (final a in args)
        if (a.startsWith('--option='))
          a.split('=')[1]: a.split('=').skip(2).join('='),
    });
  if (passes.look == null) throw StateError('No look of this name.');
  final builder = FrameBuilder(passes), out = <String>[];
  final frames = int.parse(_opt(args, 'frames') ?? '120');
  final write = _opt(args, 'write');
  for (var n = 0, empty = 0; n < frames && empty < _mostEmpty;) {
    g.tick(_step);
    source.scene = shown();
    if (passes case final LookPasses l) l.shown = source.scene;
    final plan = source.scene == null ? null : builder.build(source);
    if (plan == null) {
      empty++;
      continue;
    }
    if (_listed.contains(n)) {
      final name = LookInputs.nameOf(source.scene);
      out.add(
        '$overlay\t${e.text}\t$n\t$name\t${plan.passes.length}\t'
        '${planDigest(plan)}',
      );
      if (write != null) {
        final file = '${e.text}-$n'.replaceAll(RegExp('[^A-Za-z0-9]+'), '-');
        File('$write/$overlay/$file.json')
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(planText(plan));
      }
    }
    n++;
  }
  passes.look!.passes.close();
  return out;
}
