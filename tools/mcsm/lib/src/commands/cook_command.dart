import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';

import '../cook/cook_agents.dart';
import '../cook/cook_branches.dart';
import '../cook/cook_programs.dart';
import '../cook/cook_scene.dart';
import '../cook/cook_symbols.dart';
import '../cook/pulled_tt_program.dart';
import '../cook/tt_programs.dart';
import 'impellerc.dart';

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
        help:
            'Where the cache goes (default: <slice>/cooked; an S1 slice\'s '
            'pulled data in its pulled/).',
      )
      ..addFlag('force', help: 'Cook even when the cache is fresh.')
      ..addOption(
        'array-texels',
        allowed: ['rgba8', 'stored'],
        defaultsTo: 'stored',
        help:
            "An S1 slice's array texels: BC1 and BC3 as stored for the GPU "
            'to decode, as the plain path uploads them (the default), or '
            'every texture decoded to RGBA8 on the CPU.',
      )
      ..addFlag(
        'branches',
        help:
            "Only cook the episode's branch table into <out>/branches.json "
            '(docs/formats/port/branches.md).',
      )
      ..addFlag(
        'agents',
        help:
            "Only cook the episode's scene agents from its records into "
            '<out>/agents.json (after an edit of a prop or scene record).',
      )
      ..addFlag(
        'symbols',
        help:
            "Only cook the names of the episode's symbols into "
            '<out>/symbols.json.',
      )
      ..addFlag(
        'programs',
        help: "Also generate and compile the slice's programs in pulled form.",
      )
      ..addOption(
        'tt-emitted',
        help:
            "An S1 slice's mesh, outline, particle and text programs "
            "(default: mcsm_look_scene's shaders/tt_mesh).",
      );
  }
  final StringSink out;
  @override
  final name = 'cook';
  @override
  final description =
      "Cook a slice for the renderer: each scene's geometry pools and "
      "texture arrays, and with --programs the slice's programs.";

  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    if (rest.isEmpty) throw UsageException('missing <slice>', usage);
    final slice = rest.first;
    final dest = (argResults!['out'] as String?) ?? '$slice/cooked';
    // The episode's tables: derived from its own files, cooked alone.
    final tables =
        argResults!['branches'] == true ||
        argResults!['symbols'] == true ||
        argResults!['agents'] == true;
    if (argResults!['branches'] == true) {
      final table = branchTable(slice);
      _writeJson('$dest/branches.json', table);
      out.writeln(
        'branches: ${(table['choices'] as List).length} choices, '
        '${(table['conditionals'] as List).length} conditionals on '
        '${(table['keys'] as Map).length} keys -> $dest/branches.json',
      );
    }
    if (argResults!['symbols'] == true) {
      final names = cookSymbols(slice);
      _writeJson('$dest/symbols.json', names);
      out.writeln('symbols: ${names.length} named -> $dest/symbols.json');
    }
    if (argResults!['agents'] == true) {
      final agents = cookAgents(slice);
      _writeJson('$dest/agents.json', agents);
      out.writeln('agents: ${agents.length} -> $dest/agents.json');
    }
    if (tables) return 0;
    final only = argResults!['scene'] as String?;
    final scenes = [
      for (final f in Directory('$slice/scenes').listSync())
        if (f.path.endsWith('.fscene')) f.uri.pathSegments.last,
    ]..sort();
    final s1 = _season(slice) == 's1';
    // Both seasons' layout: the plain programs in the episode's `shaders/`,
    // the pulled programs in `<dest>/shaders` and each scene's pools and
    // arrays in `<dest>/<scene>`. S1's were cooked into `<dest>/pulled/`
    // before: those scenes move up as they are (fresh, not cooked again),
    // and the rest of that root goes.
    final pulledRoot = dest;
    if (s1 && argResults!['programs'] == true) _moveOldScenes(dest);
    if (argResults!['programs'] == true && s1) {
      final t = Stopwatch()..start();
      final impellerc = mcsmImpellerc();
      final repo = _repo();
      final emitted =
          (argResults!['tt-emitted'] as String?) ??
          '$repo/packages/mcsm_look_scene/shaders/tt_mesh';
      // S1's own shaders come from their bundles' manifests. The engine
      // stages come from shaders/scene. The full-screen stage is the one of
      // the post passes.
      final look = '$repo/packages/mcsm_look_scene';
      final base = '$look/shaders/scene';
      final sources = <String, String>{
        'FullscreenVertex': '$base/flutter_scene_fullscreen.vert',
      };
      // The resolve. Its display mode writes S1's display-space scene colour
      // to the back buffer.
      sources['FlutterSceneResolve'] = '$base/flutter_scene_resolve.frag';
      // The flat mask. The glow mask draws the sets without a glow or an
      // emissive term with it.
      sources['MaskFragment'] = '$base/flutter_scene_mask.frag';
      // The FXAA in place of S1's final pass of level 1.
      sources['FxaaFragment'] = '$base/flutter_scene_fxaa.frag';
      final stages = <String, String>{
        'FullscreenVertex': 'vert',
        'FlutterSceneResolve': 'frag',
        'MaskFragment': 'frag',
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
      final (n, r) = await cookTtPrograms(
        emitted,
        slice,
        includeDirs: [
          '$look/shaders',
          look,
          base,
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
      // Their pulled forms, beside the pulled scenes.
      final p = await cookTtPulled(
        '$slice/shaders',
        pulledRoot,
        impellerc: impellerc,
      );
      final pr = p.report;
      out.writeln(
        'S1 pulled programs: ${p.written}, ${p.refused.length} refused'
        '${pr == null ? '' : ', ${pr.bundled} bundled, ${pr.failed.length} failed'}',
      );
      for (final f in pr?.failed.keys.take(5) ?? const <String>[]) {
        out.writeln('  failed: $f: ${pr!.failed[f]}');
      }
    } else if (argResults!['programs'] == true) {
      final t = Stopwatch()..start();
      final impellerc = mcsmImpellerc();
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
    for (final s in scenes) {
      final stem = s.substring(0, s.length - '.fscene'.length);
      if (only != null && stem != only) continue;
      final dir = '$pulledRoot/$stem';
      if (argResults!['force'] != true && cookFresh(slice, dir)) {
        out.writeln('$stem: fresh');
        continue;
      }
      final t = Stopwatch()..start();
      final r = cookScene(
        slice,
        s,
        dir,
        fsceneFrame: s1,
        storedTexels: argResults!['array-texels'] == 'stored',
      );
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

/// S1's scenes cooked into `<dest>/pulled/<scene>` moved to `<dest>/<scene>`
/// (one not there yet), then the rest of `<dest>/pulled` (its programs, which
/// the cook writes again) removed.
void _moveOldScenes(String dest) {
  final old = Directory('$dest/pulled');
  if (!old.existsSync()) return;
  for (final d in old.listSync().whereType<Directory>()) {
    final name = d.uri.pathSegments.where((p) => p.isNotEmpty).last;
    if (!File('${d.path}/cooked.json').existsSync()) continue;
    if (Directory('$dest/$name').existsSync()) continue;
    d.renameSync('$dest/$name');
  }
  old.deleteSync(recursive: true);
}

/// The slice's season (`s1`, `s2`) from its manifest.
String? _season(String slice) {
  final m = RegExp(
    r'"season"\s*:\s*"(\w+)"',
  ).firstMatch(File('$slice/manifest.json').readAsStringSync());
  return m?[1];
}

/// The repository this tool runs from: the nearest directory up from here
/// holding `packages/mcsm_look_scene`.
String _repo() {
  var d = Directory.current.absolute;
  while (!Directory('${d.path}/packages/mcsm_look_scene').existsSync()) {
    if (d.parent.path == d.path) {
      throw StateError('not inside the mcsm repository');
    }
    d = d.parent;
  }
  return d.path;
}

void _writeJson(String path, Object? v) => File(path)
  ..parent.createSync(recursive: true)
  ..writeAsStringSync(const JsonEncoder.withIndent(' ').convert(v));
