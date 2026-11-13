import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';

import '../cook/cook_programs.dart';
import '../cook/cook_scene.dart';
import '../cook/s1_programs.dart';
import '../slice/shader_bundle.dart';

/// `mcsm cook <slice> [--scene=<name>] [--out=<dir>] [--force]`: derives
/// the renderer's cooked cache from an editable slice (the own-renderer
/// design in docs/superpowers/specs, "Data"). The slice itself is
/// only read.
class CookCommand extends Command<int> {
  CookCommand(this.out) {
    argParser
      ..addOption('scene', help: 'Cook only this scene (file stem).')
      ..addOption(
        'out',
        help: 'Where the cache goes (default: <slice>/cooked).',
      )
      ..addFlag('force', help: 'Cook even when the cache is fresh.')
      ..addFlag(
        'programs',
        help: "Also generate and compile the slice's programs in pulled form.",
      )
      ..addOption(
        's1-emitted',
        help:
            "An S1 slice's programs: the GLSL flutter_scene's build emits "
            "from S1's .fmat materials (default: mcsm_look_scene's build).",
      );
  }
  final StringSink out;
  @override
  final name = 'cook';
  @override
  final description =
      "Cook a slice for the renderer: an S2 slice's geometry pools and "
      "texture arrays, and with --programs the slice's programs.";

  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    if (rest.isEmpty) throw UsageException('missing <slice>', usage);
    final slice = rest.first;
    final dest = (argResults!['out'] as String?) ?? '$slice/cooked';
    final only = argResults!['scene'] as String?;
    final scenes = [
      for (final f in Directory('$slice/scenes').listSync())
        if (f.path.endsWith('.fscene')) f.uri.pathSegments.last,
    ]..sort();
    final s1 = _season(slice) == 's1';
    if (argResults!['programs'] == true && s1) {
      final t = Stopwatch()..start();
      final impellerc = findS2Impellerc();
      final repo = _repo();
      final emitted =
          (argResults!['s1-emitted'] as String?) ??
          '$repo/packages/mcsm_look_scene/build/fmat/materials';
      // S1's own shaders (the look's post, shadows and instancing), by
      // their bundles' manifests, and flutter_scene's full-screen stage
      // its post passes draw with.
      final look = '$repo/packages/mcsm_look_scene';
      final sources = <String, String>{
        'FullscreenVertex':
            '$repo/third_party/flutter_scene/shaders/flutter_scene_fullscreen.vert',
      };
      // and flutter_scene's resolve, whose display mode writes S1's
      // display-space scene colour to the back buffer (tone_mapping.dart).
      sources['FlutterSceneResolve'] =
          '$repo/third_party/flutter_scene/shaders/flutter_scene_resolve.frag';
      // and its flat mask, which the glow mask draws its sets without a glow
      // or an emissive term with (glow_mask.dart).
      sources['MaskFragment'] =
          '$repo/third_party/flutter_scene/shaders/flutter_scene_mask.frag';
      // and its plain unskinned stage, which the particles' quads draw with
      // (their materials have no vertex stage of their own).
      sources['UnskinnedVertex'] =
          '$repo/third_party/flutter_scene/shaders/flutter_scene_unskinned.vert';
      // and its FXAA, which stands in for S1's level-1 final pass.
      sources['FxaaFragment'] =
          '$repo/third_party/flutter_scene/shaders/flutter_scene_fxaa.frag';
      final stages = <String, String>{
        'FullscreenVertex': 'vert',
        'FlutterSceneResolve': 'frag',
        'MaskFragment': 'frag',
        'UnskinnedVertex': 'vert',
        'FxaaFragment': 'frag',
      };
      for (final f in Directory(look).listSync().whereType<File>()) {
        if (!f.path.endsWith('.shaderbundle.json')) continue;
        final m = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
        for (final MapEntry(:key, :value) in m.entries) {
          final e = value! as Map<String, Object?>;
          sources[key] = '$look/${e['file']}';
          stages[key] = e['type'] == 'vertex' ? 'vert' : 'frag';
        }
      }
      final (n, r) = await cookS1Programs(
        emitted,
        dest,
        includeDirs: [
          '$look/shaders',
          look,
          '$repo/third_party/flutter_scene/shaders',
          if (impellerc != null) '${File(impellerc).parent.path}/shader_lib',
        ],
        sources: sources,
        stages: stages,
        impellerc: impellerc,
      );
      out.writeln(
        'S1 programs: $n'
        '${r == null ? ' (no impellerc: not compiled)' : ', ${r.bundled} bundled, ${r.failed.length} failed'}'
        ', ${t.elapsedMilliseconds} ms',
      );
      for (final f in r?.failed.keys.take(5) ?? const <String>[]) {
        out.writeln('  failed: $f: ${r!.failed[f]}');
      }
    } else if (argResults!['programs'] == true) {
      final t = Stopwatch()..start();
      final impellerc = findS2Impellerc();
      final p = await cookPrograms(slice, dest, impellerc: impellerc);
      final r = p.report;
      out.writeln(
        'programs: ${p.written} pulled, ${p.refused.length} refused'
        '${r == null ? ' (no impellerc: not compiled)' : ', ${r.bundled} bundled, ${r.failed.length} failed'}'
        ', ${t.elapsedMilliseconds} ms',
      );
      for (final f in r?.failed.keys.take(5) ?? const <String>[]) {
        out.writeln('  failed: $f: ${r!.failed[f]}');
      }
    }
    // S1's renderer draws the slice's glTF meshes and PNG textures as they
    // are; only S2's pulled renderer reads geometry pools and texture arrays.
    if (s1) return 0;
    for (final s in scenes) {
      final stem = s.substring(0, s.length - '.fscene'.length);
      if (only != null && stem != only) continue;
      final dir = '$dest/$stem';
      if (argResults!['force'] != true && cookFresh(slice, dir)) {
        out.writeln('$stem: fresh');
        continue;
      }
      final t = Stopwatch()..start();
      final r = cookScene(slice, s, dir);
      final c = r.scene;
      out.writeln(
        '$stem: ${c.meshes.length} meshes in ${c.pools.length} pools, '
        '${c.arrays.fold(0, (n, a) => n + a.layers.length)} textures in '
        '${c.arrays.length} arrays, ${r.skipped.length} meshes left '
        '(no editable form), ${t.elapsedMilliseconds} ms',
      );
    }
    return 0;
  }
}

/// The slice's season (`s1`, `s2`) from its manifest.
String? _season(String slice) {
  final m = RegExp(
    r'"season"\s*:\s*"(\w+)"',
  ).firstMatch(File('$slice/manifest.json').readAsStringSync());
  return m?[1];
}

/// The repository this tool runs from: the nearest directory up from here
/// holding `third_party/flutter_scene`.
String _repo() {
  var d = Directory.current.absolute;
  while (!Directory('${d.path}/third_party/flutter_scene').existsSync()) {
    if (d.parent.path == d.path) {
      throw StateError('not inside the mcsm repository');
    }
    d = d.parent;
  }
  return d.path;
}
