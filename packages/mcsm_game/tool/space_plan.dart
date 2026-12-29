/// Draws a plan of the space of a scene from above, as the game shows it at a
/// time: the floor that a walker reaches from a start, the walls, the drops,
/// liquids, the game's walk boxes and the characters.
/// ```
/// dart run tool/space_plan.dart <slice> --entry=<n> --out=<file.png>
///     [--at=<seconds>] [--start=x,y,z|<character>] [--box=x,y,z,x,y,z]
///     [--round=<units>] [--cell=0.25] [--up=1] [--down=3] [--scale=16]
///     [--walk=<name>] [--show=<agent>,…] [--hide=<agent>,…] [--people]
///     [--json]
/// dart run tool/space_plan.dart <slice> --list
/// ```
/// `--entry` is the number of a debug start in `--list`. The start is the
/// place in the walk boxes that reaches the most of them by default, or the
/// first shown character without them. `--walk` takes other walk boxes than
/// those that the scene has then, such as the ones of a fight. `--round` gives
/// the reach of the plan around the start. `--show` and `--hide` take agents
/// that the story shows or takes away at another time. `--people` lists the
/// characters with their places. A plan shows the game's own places, thus its
/// image stays on this computer.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_space/mcsm_space.dart';
import 'package:prismarine_assets/prismarine_assets.dart' show encodePng;

import 'src/build_mods.dart';
import 'src/space_plan.dart';

void main(List<String> args) {
  String? opt(String name) => [
    for (final a in args)
      if (a.startsWith('--$name=')) a.substring(name.length + 3),
  ].firstOrNull;
  List<double>? numbers(String name) {
    final v = opt(name)?.split(',').map(double.tryParse).toList();
    return v == null || v.contains(null) ? null : v.cast<double>();
  }

  final slice = args.where((a) => !a.startsWith('-')).firstOrNull;
  if (slice == null || (opt('entry') == null && !args.contains('--list'))) {
    stderr.writeln('usage: space_plan.dart <slice> --entry=<n> --out=<png>');
    exit(2);
  }
  registerBuildMods();
  const step = 1 / 30;
  final folder = resolveSlice(slice);
  final g = GameSession(folder, timeSeed: fixedTimeSeed, dt: step, log: (_) {})
    ..controls.focused = true;
  final menu = g.debugMenuEntries();
  if (args.contains('--list')) {
    for (final (i, e) in menu.indexed) {
      if (e.script != null) stdout.writeln('$i ${e.text}');
    }
    exit(0);
  }
  final entry = menu[int.parse(opt('entry')!)];
  g.bootDebugEntry(g.bootEpisodeSet, entry.script!, entry.command);
  final at = double.parse(opt('at') ?? '10');
  for (var i = 0; i < at / step; i++) {
    g.tick(step);
  }
  final scene = shownSceneOf(g);
  if (scene == null) {
    stderr.writeln('No scene is shown at $at s.');
    exit(1);
  }
  final boxes = switch (opt('walk')) {
    final name? => g.walkBoxesNamed('$name.wbox'),
    _ => g.sceneWalkBoxes(g.scenes.scene(scene)!),
  };
  final people = charactersOf(g, scene);
  if (args.contains('--people')) {
    for (final p in people) {
      stdout.writeln(
        '${p.name} ${[for (final v in p.at) v.toStringAsFixed(1)].join(', ')}',
      );
    }
  }
  var start =
      numbers('start') ??
      people.where((p) => p.name == opt('start')).firstOrNull?.at;
  final round = double.parse(opt('round') ?? '30');
  final box =
      numbers('box') ??
      (start == null && boxes != null
          ? walkBoxesBox(boxes, aside: math.min(round, 16))
          : null) ??
      [
        for (var i = 0; i < 6; i++)
          (start ?? people.first.at)[i % 3] +
              (i % 3 == 1 ? 16 : round) * (i < 3 ? -1 : 1),
      ];
  final clock = Stopwatch()..start();
  final shows = opt('show')?.split(','), hides = opt('hide')?.split(',');
  final set = spaceSetOf(
    g,
    box: box,
    counts: (agent) => shows != null && shows.contains(agent)
        ? true
        : hides != null && hides.contains(agent)
        ? false
        : null,
    cell: double.parse(opt('cell') ?? '$spaceCell'),
  )!;
  final asked = clock.elapsedMilliseconds;
  final grid = cutSpaceSet(set);
  if (grid == null) {
    stderr.writeln('The scene has no surface in ${box.join(', ')}.');
    exit(1);
  }
  final cut = clock.elapsedMilliseconds;
  final floors = SpaceFloors.of(grid);
  final found = clock.elapsedMilliseconds;
  final ways = SpaceWays(
    floors,
    SpaceWays.linksOf(floors, grid, (
      up: double.parse(opt('up') ?? '1'),
      down: double.parse(opt('down') ?? '3'),
    )),
  );
  final linked = clock.elapsedMilliseconds;
  if (boxes != null) markWalkBoxes(floors, boxes);
  start ??= _startOf(floors, ways, people);
  final from = floors.at(start[0], start[1], start[2], around: 4);
  final plan = SpacePlan(
    grid,
    floors,
    ways,
    from,
    scale: int.parse(opt('scale') ?? '16'),
  )..draw(boxes: boxes, people: people, start: start);
  final report = plan.report()
    ..addAll(boxes == null ? const {} : plan.compare(boxes))
    ..addAll({
      'scene': scene,
      'start': start,
      'meshes': set.meshes.length,
      'cells': '${grid.nx} x ${grid.ny} x ${grid.nz} of ${grid.cell}',
      'bytes': grid.bytes,
      'places': floors.count,
      'set, cut, floors, ways ms':
          '$asked, ${cut - asked}, ${found - cut}, ${linked - found}',
    });
  stdout.writeln(
    args.contains('--json')
        ? jsonEncode(report)
        : [for (final e in report.entries) '${e.key}: ${e.value}'].join('\n'),
  );
  if (opt('out') case final out?) {
    File(
      out,
    ).writeAsBytesSync(encodePng(plan.width, plan.height, plan.rgba, level: 6));
  }
  exit(0);
}

/// The place in the walk boxes from which most of them can be walked to, or the
/// place of the first character.
List<double> _startOf(SpaceFloors f, SpaceWays w, List<ScenePerson> people) {
  final seen = Uint8List(f.count);
  var best = -1, column = 0, most = 0;
  for (var c = 0; c < f.nx * f.nz; c++) {
    for (var p = f.first[c]; p < f.first[c + 1]; p++) {
      if (f.marks[p] & PlaceMark.boxes == 0 || seen[p] != 0) continue;
      final reached = w.reachedFrom(p);
      var n = 0;
      for (var q = 0; q < reached.length; q++) {
        if (reached[q] == 0 || f.marks[q] & PlaceMark.boxes == 0) continue;
        seen[q] = 1;
        n++;
      }
      if (n > most) {
        most = n;
        best = p;
        column = c;
      }
    }
  }
  if (best < 0) return people.first.at;
  return [f.xOf(column), f.heights[best], f.zOf(column)];
}
