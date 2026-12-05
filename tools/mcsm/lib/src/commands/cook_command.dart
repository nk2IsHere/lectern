import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_frame/prismarine_frame.dart' show CookedScene;

import '../cook/cook_agents.dart';
import '../cook/cook_branches.dart';
import '../cook/cook_into.dart';
import '../cook/cook_programs.dart';
import '../cook/cook_scene.dart';
import '../cook/cook_schedule.dart';
import '../cook/cook_symbols.dart';
import '../cook/look_programs.dart';
import '../cook/pulled_tt_program.dart';
import 'impellerc.dart';

/// `mcsm cook <slice>`: derives the renderer's cooked cache from an
/// editable slice (the own-renderer design in docs/superpowers/specs,
/// "Data"). A packed slice gets its cooked files in its cooked archive,
/// written again once at the end in the order of first need (the overlay
/// archives design).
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
      ..addFlag(
        'progress',
        help:
            'Print a progress line before each scene, '
            '"progress: cook <slice> graphics <done>/<all>".',
      )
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
        'schedule',
        help:
            "Only cook the episode's preload schedule from the game's preload "
            'packages into <out>/schedule.json.',
      )
      ..addFlag(
        'programs',
        help: "Also generate and compile the slice's programs in pulled form.",
      )
      ..addOption(
        'into',
        allowed: ['archive', 'folder'],
        help:
            "The slice's form after the cook: archive puts the cooked files "
            'into its archives, folder unpacks a packed slice first. The '
            'default keeps its form. Leave it out with --out.',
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
    final slice = rest.first.endsWith('/')
        ? rest.first.substring(0, rest.first.length - 1)
        : rest.first;
    SliceOverlays.forget(slice);
    final into = argResults!['into'] as String?;
    if (into != null && argResults!['out'] != null) {
      throw UsageException(
        '--into writes the slice itself: leave out --out',
        usage,
      );
    }
    if (into == 'folder' && PackedLayer.packedAt(slice)) {
      out.writeln('unpacked: ${unpackOverlay(slice)} files');
    }
    // The cooked files go loose into the slice, then into its archives.
    final fold =
        argResults!['out'] == null &&
        (into == 'archive' || (into == null && PackedLayer.packedAt(slice)));
    // S1's programs are translated with impellerc's own includes.
    if (argResults!['programs'] == true &&
        sliceSeasonName(slice) == 's1' &&
        mcsmImpellerc() == null) {
      out.writeln(
        'cook: impellerc not found; set PRISMARINE_IMPELLERC or run '
        'prismarine build once',
      );
      return 1;
    }
    final replaced = <String>{};
    await _cook(slice, replaced);
    if (fold) out.writeln('archives: ${foldCook(slice, replaced)} entries');
    if (_failures > 0) {
      out.writeln(
        'cook: $_failures programs did not compile, which the player cannot '
        'draw; fix them and cook again',
      );
      return 1;
    }
    return 0;
  }

  var _failures = 0;

  /// Prints each program of [failed] with its compiler's message.
  void _failed(Map<String, String>? failed) {
    for (final MapEntry(:key, :value) in failed?.entries ?? const []) {
      out.writeln('  failed: $key: $value');
      _failures++;
    }
  }

  /// Cooks [slice]. Adds to [replaced] the paths of its archives that a step
  /// writes anew.
  Future<void> _cook(String slice, Set<String> replaced) async {
    final dest = (argResults!['out'] as String?) ?? '$slice/cooked';
    // The episode's tables: derived from its own files, cooked alone.
    final tables =
        argResults!['branches'] == true ||
        argResults!['symbols'] == true ||
        argResults!['agents'] == true ||
        argResults!['schedule'] == true;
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
    if (argResults!['schedule'] == true) {
      final schedule = cookSchedule(slice);
      File('$dest/schedule.json')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(jsonEncode(schedule));
      out.writeln(
        'schedule: ${(schedule['files'] as List).length} files, '
        '${(schedule['scenes'] as Map).length} scenes, '
        '${(schedule['dialogs'] as Map).length} dialogs -> '
        '$dest/schedule.json',
      );
    }
    if (tables) return;
    final only = argResults!['scene'] as String?;
    final scenes = [
      for (final e in overlayEntries(slice, 'scenes'))
        if (e.file != null && e.rel.endsWith('.fscene'))
          e.rel.substring(e.rel.lastIndexOf('/') + 1),
    ]..sort();
    final s1 = sliceSeasonName(slice) == 's1';
    // Both seasons' layout: the plain programs in the episode's `shaders/`,
    // the pulled programs in `<dest>/shaders` and each scene's pools and
    // arrays in `<dest>/<scene>`.
    final pulledRoot = dest;
    if (argResults!['programs'] == true && s1) {
      final t = Stopwatch()..start();
      final impellerc = mcsmImpellerc();
      final repo = _sourceRoot();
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
      replaced
        ..addAll(packedUnder(slice, 'shaders/programs/S1'))
        ..addAll(packedUnder(slice, 'shaders/bundle'))
        ..addAll(packedUnder(slice, 'cooked/shaders/programs'))
        ..addAll(packedUnder(slice, 'cooked/shaders/bundle'));
      final (n, r, mesh) = await cookTtPrograms(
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
        'S1 programs: $n, ${mesh.length} mesh stages in pulled form only'
        '${r == null ? ' (no impellerc: not compiled)' : ', ${r.bundled} bundled, ${r.failed.length} failed'}'
        ', ${t.elapsedMilliseconds} ms',
      );
      _failed(r?.failed);
      // The mesh stages' pulled forms, beside the pulled scenes.
      final p = await cookTtPulled(mesh, pulledRoot, impellerc: impellerc);
      final pr = p.report;
      out.writeln(
        'S1 pulled programs: ${p.written}, ${p.refused.length} refused'
        '${pr == null ? '' : ', ${pr.bundled} bundled, ${pr.failed.length} failed'}',
      );
      _failed(pr?.failed);
    } else if (argResults!['programs'] == true) {
      final t = Stopwatch()..start();
      final impellerc = mcsmImpellerc();
      replaced
        ..addAll(packedUnder(slice, 'cooked/shaders/programs'))
        ..addAll(packedUnder(slice, 'cooked/shaders/bundle'))
        ..addAll(
          packedUnder(
            slice,
            'cooked/shaders',
            name: (n) => n == 'merged.json' || n == 'library.json',
          ),
        );
      final p = await cookPrograms(slice, dest, impellerc: impellerc);
      final r = p.report;
      out.writeln(
        'programs: ${p.written} pulled, ${p.refused.length} refused'
        '${r == null ? ' (no impellerc: not compiled)' : ', ${r.bundled} bundled, ${r.failed.length} failed'}'
        ', ${t.elapsedMilliseconds} ms',
      );
      for (final f in p.refused) {
        out.writeln('  refused: $f');
      }
      _failed(r?.failed);
    }
    final progress = argResults!['progress'] == true;
    final name = slice.substring(slice.lastIndexOf('/') + 1);
    for (final (i, s) in scenes.indexed) {
      final stem = s.substring(0, s.length - '.fscene'.length);
      if (only != null && stem != only) continue;
      if (progress) {
        out.writeln('progress: cook $name graphics $i/${scenes.length}');
      }
      final dir = '$pulledRoot/$stem';
      if (argResults!['force'] != true && cookFresh(slice, dir)) {
        out.writeln('$stem: fresh');
        continue;
      }
      replaced.addAll(_pools(slice, stem));
      final t = Stopwatch()..start();
      final r = cookScene(
        slice,
        s,
        dir,
        fsceneFrame: s1,
        storedTexels: argResults!['array-texels'] == 'stored',
      );
      _report(stem, r, t);
    }
    // The meshes of the agents that Lua makes at run time, which no scene
    // lists, in a set of their own.
    if (only == null || only == runtimeSet) {
      final dir = '$pulledRoot/$runtimeSet';
      if (argResults!['force'] != true && cookFresh(slice, dir)) {
        out.writeln('$runtimeSet: fresh');
      } else {
        replaced.addAll(_pools(slice, runtimeSet));
        final t = Stopwatch()..start();
        final r = cookRuntimeMeshes(
          slice,
          scenes,
          dir,
          fsceneFrame: s1,
          storedTexels: argResults!['array-texels'] == 'stored',
        );
        _report(runtimeSet, r, t);
      }
    }
  }

  /// The pools of the cooked set [set] in [slice]'s archive, which its cook
  /// writes anew.
  static List<String> _pools(String slice, String set) =>
      packedUnder(slice, 'cooked/$set', name: (n) => n.startsWith('pool_'));

  void _report(
    String stem,
    ({CookedScene scene, List<String> skipped}) r,
    Stopwatch t,
  ) {
    final c = r.scene;
    out.writeln(
      '$stem: ${c.meshes.length} meshes in ${c.pools.length} pools, '
      '${c.arrays.fold(0, (n, a) => n + a.layers.length)} textures in '
      '${c.arrays.length} arrays, ${r.skipped.length} meshes left '
      '(no editable form), ${t.elapsedMilliseconds} ms',
    );
  }
}

/// The folder with `packages/mcsm_look_scene`'s shader sources: the release
/// that holds this tool or the repository of the working directory.
String _sourceRoot() {
  final root = mcsmRoot();
  if (root == null ||
      !Directory('$root/packages/mcsm_look_scene').existsSync()) {
    throw StateError(
      'no shader sources of mcsm_look_scene: run inside the mcsm repository '
      'or from a release',
    );
  }
  return root;
}

void _writeJson(String path, Object? v) => File(path)
  ..parent.createSync(recursive: true)
  ..writeAsStringSync(const JsonEncoder.withIndent(' ').convert(v));
