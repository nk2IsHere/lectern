import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import '../cook/cook_agents.dart';
import '../cook/cook_branches.dart';
import '../cook/cook_into.dart';
import '../cook/cook_programs.dart';
import '../cook/cook_scene.dart';
import '../cook/cook_schedule.dart';
import '../cook/cook_symbols.dart';
import '../work_pool.dart';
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
        help:
            "Also write and compile the episode's library forms (S2) or remove "
            'the programs of earlier cooks (S1).',
      )
      ..addOption(
        'into',
        allowed: ['archive', 'folder'],
        help:
            "The slice's form after the cook: archive puts the cooked files "
            'into its archives, folder unpacks a packed slice first. The '
            'default keeps its form. Leave it out with --out.',
      );
  }
  final StringSink out;
  @override
  final name = 'cook';
  @override
  final description =
      "Cook a slice for the renderer: each scene's geometry pools and "
      "texture arrays, and with --programs the episode's library forms.";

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
    final replaced = <String>{};
    await _cook(slice, replaced);
    if (fold) out.writeln('archives: ${foldCook(slice, replaced)} entries');
    if (_failures > 0) {
      out.writeln(
        'cook: $_failures programs did not compile, which the player cannot '
        'draw; fix them and cook again',
      );
    }
    if (_refused > 0) {
      out.writeln(
        'cook: $_refused library entries refused, whose materials the player '
        'cannot draw; fix their files and cook again',
      );
    }
    return _failures > 0 || _refused > 0 || _noImpellerc ? 1 : 0;
  }

  var _failures = 0, _refused = 0;
  var _noImpellerc = false;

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
    // The tables are made side by side on isolates of their own.
    final branches = argResults!['branches'] == true
        ? _apart(branchTable, slice)
        : null;
    final symbols = argResults!['symbols'] == true
        ? _apart(cookSymbols, slice)
        : null;
    final agentsMade = argResults!['agents'] == true
        ? _apart(cookAgents, slice)
        : null;
    if (branches != null) {
      final table = await branches;
      _writeJson('$dest/branches.json', table);
      out.writeln(
        'branches: ${(table['choices'] as List).length} choices, '
        '${(table['conditionals'] as List).length} conditionals on '
        '${(table['keys'] as Map).length} keys -> $dest/branches.json',
      );
    }
    if (symbols != null) {
      final names = await symbols;
      _writeJson('$dest/symbols.json', names);
      out.writeln('symbols: ${names.length} named -> $dest/symbols.json');
    }
    if (agentsMade != null) {
      final agents = await agentsMade;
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
    // Both seasons' layout: the episode's library forms in
    // `<dest>/shaders` and each scene's pools and arrays in
    // `<dest>/<scene>`.
    final pulledRoot = dest;
    if (argResults!['programs'] == true && s1) {
      // S1's programs are the app's. The cook removes those that earlier
      // cooks wrote into the slice.
      replaced
        ..addAll(packedUnder(slice, 'shaders'))
        ..addAll(packedUnder(slice, 'cooked/shaders'));
      var removed = replaced.length;
      for (final dir in ['$slice/shaders', '$pulledRoot/shaders']) {
        final d = Directory(dir);
        if (!d.existsSync()) continue;
        removed += d.listSync(recursive: true).whereType<File>().length;
        d.deleteSync(recursive: true);
      }
      out.writeln(
        'S1 programs: none to cook, $removed files of earlier cooks removed',
      );
    } else if (argResults!['programs'] == true) {
      final t = Stopwatch()..start();
      final impellerc = mcsmImpellerc();
      // Without the bundles the cooked cache is not whole (pulledDir) and
      // the player draws no library form, so the cook keeps the old forms.
      if (impellerc == null) {
        out.writeln(
          'programs: no impellerc to compile the library forms with, the '
          'old ones kept: set PRISMARINE_IMPELLERC or build the player once',
        );
        _noImpellerc = true;
        return;
      }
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
        'programs: ${p.written} written, ${p.refused.length} refused, '
        '${r!.bundled} bundled, ${r.failed.length} failed, '
        '${t.elapsedMilliseconds} ms',
      );
      for (final f in p.refused) {
        out.writeln('  refused: $f');
      }
      _refused += p.refused.length;
      _failed(r.failed);
    }
    final progress = argResults!['progress'] == true;
    final name = slice.substring(slice.lastIndexOf('/') + 1);
    final todo = [
      for (final (i, s) in scenes.indexed)
        if (only == null || s.substring(0, s.length - 7) == only) (i, s),
    ];
    // The scenes cook side by side on workers. Their lines come in the order
    // of the scenes.
    final threads = min(defaultThreads(), todo.length);
    final pool = await WorkPool.start(
      null,
      cookWork,
      workers: threads < 2 ? 0 : threads,
    );
    final reads = CookReads();
    if (todo.isNotEmpty) pool.share(#cook, reads.share(slice));
    try {
      await pool.run(
        todo.length,
        (k) {
          final (_, s) = todo[k];
          final stem = s.substring(0, s.length - '.fscene'.length);
          return PoolJob('scene', const [], (
            slice: slice,
            scene: s,
            out: '$pulledRoot/$stem',
            force: argResults!['force'] == true,
            fsceneFrame: s1,
            storedTexels: argResults!['array-texels'] == 'stored',
          ));
        },
        (k, out, error, stack) {
          if (error != null) Error.throwWithStackTrace(error, stack!);
          final (i, s) = todo[k];
          final stem = s.substring(0, s.length - '.fscene'.length);
          if (progress) {
            this.out.writeln(
              'progress: cook $name graphics $i/${scenes.length}',
            );
          }
          final (fresh, line) = out!.value! as (bool, String);
          if (!fresh) replaced.addAll(_pools(slice, stem));
          this.out.writeln(line);
        },
      );
    } finally {
      await pool.close();
    }
    // The meshes of the agents that Lua makes at run time, which no scene
    // lists, in a set of their own.
    if (only == null || only == runtimeSet) {
      final dir = '$pulledRoot/$runtimeSet';
      if (argResults!['force'] != true && cookFresh(slice, dir, reads)) {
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
          reads: reads,
        );
        out.writeln(cookReport(runtimeSet, r, t.elapsedMilliseconds));
      }
    }
  }

  /// The pools of the cooked set [set] in [slice]'s archive, which its cook
  /// writes anew.
  static List<String> _pools(String slice, String set) =>
      packedUnder(slice, 'cooked/$set', name: (n) => n.startsWith('pool_'));
}

void _writeJson(String path, Object? v) => File(path)
  ..parent.createSync(recursive: true)
  ..writeAsStringSync(const JsonEncoder.withIndent(' ').convert(v));

/// Runs [cook] of [slice] on an isolate of its own.
Future<T> _apart<T>(T Function(String slice) cook, String slice) =>
    Isolate.run(() => cook(slice));
