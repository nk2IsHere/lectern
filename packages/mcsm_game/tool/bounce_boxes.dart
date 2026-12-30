/// Measures the part of each scene that the bounce light of the look "vibrant"
/// cuts into cells. It opens the scenes of the debug menu of each overlay,
/// follows the game's camera and sends rays through its view. The box of a
/// scene holds the surfaces that the camera saw. A scene has half-unit cells
/// only where a box of them loses at most a twentieth of these surfaces, or a
/// hundredth when the part around its agents is too large for them already.
/// ```
/// dart run tool/bounce_boxes.dart <overlay>... [--seconds=60] [--only=<regex>]
///     [--records=<dir>] [--cells=<most>] [--check]
/// ```
/// `--records=<dir>` keeps what the cameras saw, and a run without an overlay
/// makes the boxes from it again. `--cells` tries another limit of the cells,
/// which is that of the option's medium by default. `--check` prints the boxes
/// and writes nothing. The other scenes of the table stay as they are.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lectern_mod/look.dart' show ScenePlace;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';

const _out =
    '../../mods/vibrant/packages/mcsm_vibrant_mod/lib/src/bounce_boxes.g.dart';

/// The widest cells of a scene that keeps small ones although its cameras see
/// farther, and the smallest ones of scenes that would lose a part of the view
/// with others.
const _mostCell = {'adv_beaconTown': 0.5};
const _leastCell = {
  'adv_magnusCourtyard': 1.0,
  'adv_seaTempleOcean': 2.0,
  'adv_wonderland': 2.0,
};

/// The share of the seen surfaces that a box of half-unit cells may lose, and
/// that of a scene whose played part is too large for them.
const _loses = 0.05, _losesWide = 0.01;

/// The rays of a view, the game's frames between two views and the cells of the
/// whole scene that the rays go through.
const _across = 48, _down = 27, _every = 45, _wholeCells = 24000000;

/// What stands far out of the play in a scene file, the sky, the painted
/// backgrounds and the light rigs, which the game moves to its characters.
final _farOut = RegExp(
  '^(lightrig|(char|cam)LightComposer|module)_|sky|cloud|_cld_|matte',
  caseSensitive: false,
);

void main(List<String> args) {
  String? opt(String name) => [
    for (final a in args)
      if (a.startsWith('--$name=')) a.substring(name.length + 3),
  ].firstOrNull;
  final overlays = args.where((a) => !a.startsWith('-')).toList();
  final folder =
      opt('records') ??
      Directory.systemTemp.createTempSync('bounce_boxes').path;
  if (overlays.isEmpty && opt('records') == null) {
    stdout.writeln('usage: bounce_boxes.dart <overlay>... [--records=<dir>]');
    exit(2);
  }
  final only = RegExp(opt('only') ?? '');
  final seconds = double.parse(opt('seconds') ?? '60');
  for (final o in overlays) {
    _record(resolveSlice(o), seconds, only, folder);
  }
  final cells = int.parse(opt('cells') ?? '${VibrantBounce.medium.cells}');
  final boxes = {...bounceBoxes, ..._boxesOf(folder, cells)};
  if (!args.contains('--check')) File(_out).writeAsStringSync(_textOf(boxes));
  exit(0);
}

String _textOf(Map<String, List<int>> boxes) {
  final names = boxes.keys.toList()..sort();
  return '''
// Written by packages/mcsm_game/tool/bounce_boxes.dart, not by hand.

/// The part of each scene that is cut into cells, its lowest corner and its
/// highest one in units. It holds what the cameras of the scene see.
const bounceBoxes = <String, List<int>>{
${[for (final n in names) "  '$n': [${boxes[n]!.join(', ')}],\n"].join()}};
''';
}

/// The scene, the places that its file gives its agents and the cameras.
final class _Scene {
  _Scene(this.set);
  final BounceSet set;
  final cameras = <CameraState>[];
}

/// Writes what the cameras of the debug scenes of [slice] see to [folder], a
/// file with the places of the hits for each scene and one with its limits.
void _record(String slice, double seconds, RegExp only, String folder) {
  final scenes = <String, _Scene>{};
  final materials = File(
    '${vibrantFolder()}/look/materials.yml',
  ).readAsStringSync();
  final menu = GameSession(slice, log: (_) {}, timeSeed: fixedTimeSeed);
  for (final e in menu.debugMenuEntries()) {
    final script = e.script;
    if (script == null || !only.hasMatch(script)) continue;
    try {
      _follow(slice, script, e.command, seconds, materials, scenes);
    } on Object catch (x) {
      stderr.writeln('$script: $x'.split('\n').first);
    }
  }
  for (final MapEntry(key: name, value: s) in scenes.entries) {
    final grid = wholeGridOf(
      s.set,
      readSceneGeometry(slice, name, stillMeshes(s.set.meshes)),
    );
    if (grid == null) continue;
    final hits = _hitsOf(grid, s.cameras);
    final low = grid.origin.storage;
    final size = [grid.nx, grid.ny, grid.nz];
    final base = '$folder/${slice.split('/').last}-$name';
    File('$base.cam').writeAsBytesSync(Uint8List.sublistView(hits));
    File('$base.json').writeAsStringSync(
      jsonEncode({
        'scene': name,
        'whole': [
          ...low,
          for (var a = 0; a < 3; a++) low[a] + size[a] * grid.cell,
        ],
        'places': [
          for (final p in scenePlaces(slice, name)) [p.name, ...p.at],
        ],
      }),
    );
    stdout.writeln(
      '$name: ${s.cameras.length} views, ${hits.length ~/ 4} hits',
    );
  }
}

/// Plays the scene of [script] and adds its cameras to [scenes].
void _follow(
  String slice,
  String script,
  String? command,
  double seconds,
  String materials,
  Map<String, _Scene> scenes,
) {
  const step = 1 / 30;
  final g = GameSession(slice, timeSeed: fixedTimeSeed, dt: step, log: (_) {})
    ..controls.focused = true;
  g.bootDebugEntry(g.bootEpisodeSet, script, command);
  for (var i = 0; i < seconds / step; i++) {
    g.tick(step);
    final scene = firstDrawn3dScene(g.runtime.slice, [
      for (final s in g.scenes.active)
        (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
    ]);
    final camera = scene == null ? null : g.scenes.scene(scene)?.camera;
    final name = LookInputs.nameOf(scene);
    if (camera == null || !name.startsWith('adv_')) continue;
    if (scenes.containsKey(name) && i % _every != 0) continue;
    final source = RuntimeFrameSource(
      g.runtime,
      cameraView: () => CameraView(camera.name, cameraFov(g, camera)),
      scene: scene,
    );
    final s = scenes[name] ??= _Scene((
      scene: name,
      materialsText: materials,
      box: null,
      cells: _wholeCells,
      probes: 64,
      meshes: (LookInputs()..source = source).meshes(),
      // They make the name of a kept file, which this tool has none of.
      fileSizes: const [],
    ));
    if (source.camera case final c?) s.cameras.add(c);
  }
}

/// The places that the rays of [cameras] hit in [g] with the number of the
/// camera, four floats a hit.
Float32List _hitsOf(BounceGrid g, List<CameraState> cameras) {
  final out = <double>[];
  for (final (k, c) in cameras.indexed) {
    final high = math.tan(c.fovDegrees * math.pi / 360), wide = high * 16 / 9;
    for (var i = 0; i < _across * _down; i++) {
      final x = ((i % _across + 0.5) / _across * 2 - 1) * wide;
      final y = (1 - (i ~/ _across + 0.5) / _down * 2) * high;
      final hit = _march(g, c.position, _turned(c.rotation, x, y));
      if (hit != null) out.addAll([...hit, k.toDouble()]);
    }
  }
  return Float32List.fromList(out);
}

/// The direction [x], [y], 1 of a camera with the rotation [q], one unit long.
List<double> _turned(List<double> q, double x, double y) {
  final [qx, qy, qz, w] = q;
  final tx = 2 * (qy - qz * y),
      ty = 2 * (qz * x - qx),
      tz = 2 * (qx * y - qy * x);
  final d = [
    x + w * tx + qy * tz - qz * ty,
    y + w * ty + qz * tx - qx * tz,
    1 + w * tz + qx * ty - qy * tx,
  ];
  final length = math.sqrt(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
  return [for (final v in d) v / length];
}

/// The place where a ray from [from] along [d] meets a block of [g], or null for
/// the sky. A ray that starts in a block leaves it first.
List<double>? _march(BounceGrid g, List<double> from, List<double> d) {
  final low = g.origin.storage, n = [g.nx, g.ny, g.nz];
  final o = [for (var a = 0; a < 3; a++) (from[a] - low[a]) / g.cell];
  var t = 0.0, end = double.infinity;
  for (var a = 0; a < 3; a++) {
    final v = d[a].abs() < 1e-9 ? 1e-9 : d[a];
    final x = -o[a] / v, y = (n[a] - o[a]) / v;
    t = math.max(t, math.min(x, y));
    end = math.min(end, math.max(x, y));
  }
  if (t >= end) return null;
  t += 1e-3;
  final reach = 1 / [for (final v in d) v.abs()].reduce(math.max);
  var free = false;
  for (var i = 0; i < 4000; i++) {
    final p = [for (var a = 0; a < 3; a++) o[a] + d[a] * t];
    final c = [for (final v in p) v.floor()];
    for (var a = 0; a < 3; a++) {
      if (c[a] < 0 || c[a] >= n[a]) return null;
    }
    final away = g.words[c[0] + n[0] * (c[1] + n[1] * c[2])] & 255;
    if (away > 0) {
      free = true;
    } else if (free) {
      return [for (var a = 0; a < 3; a++) from[a] + d[a] * t * g.cell];
    }
    if (away > 1) {
      t += (away - 1) * reach;
      continue;
    }
    var next = double.infinity;
    for (var a = 0; a < 3; a++) {
      if (d[a].abs() < 1e-9) continue;
      next = math.min(next, (c[a] + (d[a] > 0 ? 1 : 0) - p[a]) / d[a]);
    }
    t += math.max(next, 0) + 1e-3;
  }
  return null;
}

/// The boxes of the scenes in [folder]. The records of a scene in several
/// overlays make one box.
Map<String, List<int>> _boxesOf(String folder, int most) {
  final scenes = <String, List<Map<String, Object?>>>{};
  final hits = <String, List<Float32List>>{};
  final files = Directory(folder).listSync().whereType<File>().toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final f in files) {
    if (!f.path.endsWith('.json')) continue;
    final json = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
    final cam = File('${f.path.substring(0, f.path.length - 5)}.cam');
    final name = json['scene']! as String;
    final seen = Float32List.sublistView(cam.readAsBytesSync());
    if (seen.isEmpty) continue;
    (scenes[name] ??= []).add(json);
    (hits[name] ??= []).add(seen);
  }
  final out = <String, List<int>>{};
  for (final MapEntry(key: name, value: records) in scenes.entries) {
    final all = _Seen(records, hits[name]!);
    var cell = _leastCell[name] ?? 0.5;
    var (box, lost) = all.boxWith(cell, most);
    final loses = all.playedCell(most) > 0.5 ? _losesWide : _loses;
    if (lost > loses && cell < 1 && cell < (_mostCell[name] ?? 1)) {
      cell = 1;
      (box, lost) = all.boxWith(cell, most);
    }
    out[name] = [for (final v in box) v.round()];
    stdout.writeln(
      '$name: cells of $cell, ${(100 * lost).toStringAsFixed(1)} % of the '
      'view without them, ${out[name]}',
    );
  }
  return out;
}

/// The surfaces that the cameras of a scene saw.
final class _Seen {
  _Seen(List<Map<String, Object?>> records, List<Float32List> hits)
    : whole = [
        for (final v in records.first['whole']! as List) (v as num).toDouble(),
      ] {
    var all = 0;
    for (final h in hits) {
      all += h.length ~/ 4;
    }
    final skip = math.max(1, all ~/ 12000);
    var i = 0;
    for (final h in hits) {
      for (var at = 0; at < h.length; at += 4, i++) {
        if (i % skip == 0) places.add(Float32List.sublistView(h, at, at + 3));
      }
    }
    final agents = <ScenePlace>[
      for (final p in records.first['places']! as List)
        if (p case [final String name, final num x, final num y, final num z])
          (name: name, at: [x.toDouble(), y.toDouble(), z.toDouble()]),
    ];
    _around = playedBox(agents);
    final people = playedBox([
      for (final a in agents)
        if (!_farOut.hasMatch(a.name)) a,
    ]);
    played = people == null ? null : _inside(people);
  }

  /// The corners of the whole scene and those of its played part.
  final List<double> whole;
  late final List<double>? played, _around;
  final places = <Float32List>[];

  /// The cells that the part around all agents takes.
  double playedCell(int most) {
    final b = _around;
    return b == null
        ? 0.5
        : BounceGrid.cellOf(b[3] - b[0], b[4] - b[1], b[5] - b[2], most);
  }

  List<double> _inside(List<double> b) => [
    for (var i = 0; i < 6; i++)
      i < 3 ? math.max(b[i], whole[i]) : math.min(b[i], whole[i]),
  ];

  /// The largest box with cells of [cell] that keeps the most seen surfaces in at
  /// most [most] cells, and the share of the view that is without their light.
  (List<double>, double) boxWith(double cell, int most) {
    final b = [
      for (var i = 0; i < 6; i++)
        [
              for (final p in places) p[i % 3].toDouble(),
            ].reduce(i < 3 ? math.min : math.max) +
            (i < 3 ? -10 : 10),
    ];
    var keep = played;
    // Doors and lamps can stand outside of the meshes that a scene shows.
    if (keep != null && [0, 1, 2].any((a) => keep![a + 3] <= keep[a])) {
      keep = null;
    }
    for (var i = 0; i < 6 && keep != null; i++) {
      b[i] = i < 3 ? math.min(b[i], keep[i]) : math.max(b[i], keep[i]);
    }
    b.setAll(0, _inside(b));
    int count(int a) => ((b[a + 3] - b[a]) / cell).ceil() + 5;
    var left = places;
    while (count(0) * count(1) * count(2) > most) {
      // The face that loses the least of the view for the cells that go.
      var best = double.infinity, face = -1;
      for (var i = 0; i < 6; i++) {
        final a = i % 3, to = b[i] + (i < 3 ? _step : -_step);
        if (b[a + 3] - b[a] <= 20) continue;
        if (keep != null && (i < 3 ? to > keep[i] : to < keep[i])) continue;
        final loses = left.where((p) => _isPast(p, i, to)).length;
        final v = (loses + 0.2) * (b[a + 3] - b[a] + 4);
        if (v < best) (best, face) = (v, i);
      }
      if (face < 0) {
        if (keep == null) break;
        keep = null;
        continue;
      }
      b[face] += face < 3 ? _step : -_step;
      left = [
        for (final p in left)
          if (!_isPast(p, face, b[face])) p,
      ];
    }
    return (b, _lostBy(b));
  }

  static const _step = 4.0;

  /// Whether most of the light of the place [p] has ended before the face [i] of
  /// a box at [to].
  static bool _isPast(Float32List p, int i, double to) =>
      i < 3 ? p[i] < to + 6 : p[i % 3] > to - 6;

  double _lostBy(List<double> b) {
    var sum = 0.0;
    for (final p in places) {
      var past = 0.0;
      for (var i = 0; i < 6; i++) {
        final cuts = i < 3 ? b[i] > whole[i] : b[i] < whole[i];
        final into = cuts ? BounceGrid.ends : 0.0;
        final a = i % 3;
        past = math.max(past, i < 3 ? b[i] + into - p[a] : p[a] - b[i] + into);
      }
      final t = math.min(past / BounceGrid.ends, 1);
      sum += t * t * (3 - 2 * t);
    }
    return sum / places.length;
  }
}
