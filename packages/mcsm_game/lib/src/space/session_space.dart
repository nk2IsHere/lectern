// The space of a running session (mcsm_space): the set that it is cut from
// and the game's walk boxes over its floors.
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_space/mcsm_space.dart';
import 'package:prismarine_math/clamp.dart' show clampDouble;

import '../look/runtime_frame_source.dart';
import '../session/session.dart';
import '../sim/frame.dart' show firstDrawn3dScene;
import '../util/math3d.dart' show Vec;
import '../walk/walk_boxes.dart';

// alloc-cold: once per place that a mod sets up.
/// The shown 3D scene of [s], or null for none.
String? shownSceneOf(GameSession s) => firstDrawn3dScene(s.runtime.slice, [
  for (final a in s.scenes.active)
    (name: a.name, hidden: a.hidden, renderPriority: a.renderPriority),
]);

// alloc-cold: as above.
/// Returns what the space of the shown scene of [s] is cut from, as the scene
/// is in this tick, between the lowest and the highest corner in [box]. Hidden
/// agents, those with a skeleton and what these hold are not in it. [counts]
/// decides for an agent by its name, true for one that the story shows later or
/// for a thing with a skeleton that rests, such as a chest, and false for one
/// that the story takes away. Null leaves it to the rule. A skeleton counts as it
/// was built, not as it is posed. Returns null without a shown scene.
SpaceSet? spaceSetOf(
  GameSession s, {
  required List<double> box,
  double cell = spaceCell,
  List<SpaceWalker> walkers = const [spaceWalker],
  bool? Function(String agent)? counts,
}) {
  final scene = shownSceneOf(s);
  if (scene == null) return null;
  final agents = RuntimeFrameSource(
    s.runtime,
    cameraView: () => null,
    scene: scene,
  ).agents;
  final moving = {
    for (final a in agents)
      if (a.bones != null) a.name.toLowerCase(),
  };
  bool isHeld(String agent) {
    var at = s.runtime.world.parentOf(agent)?.agent ?? '';
    for (var i = 0; i < 16 && at.isNotEmpty; i++) {
      if (moving.contains(at.toLowerCase())) return true;
      at = s.runtime.world.parentOf(at)?.agent ?? '';
    }
    return false;
  }

  return (
    folder: s.runtime.slice.root,
    rules: declaredSpaceRules(gameDeclarations()),
    box: box,
    cell: cell,
    walkers: walkers,
    meshes: [
      for (final a in agents)
        if (a.meshes.isNotEmpty &&
            (counts?.call(a.name) ??
                (a.visible && a.bones == null && !isHeld(a.name))))
          for (final stem in a.meshes)
            (stem: stem, world: Float32List.fromList(a.world)),
    ],
  );
}

// alloc-cold: as above.
/// Sets [PlaceMark.boxes] on the places of [floors] that are on a triangle of
/// [boxes] that the game has not blocked, up to [apart] above or below it.
void markWalkBoxes(SpaceFloors floors, WalkBoxes boxes, {double apart = 0.75}) {
  floors.mark(PlaceMark.boxes, (_, _, _) => false);
  const reach = 0.05;
  for (var t = 0; t < boxes.triCount; t++) {
    if (boxes.triBlocked(t)) continue;
    final a = boxes.corner(t, 0), b = boxes.corner(t, 1);
    final c = boxes.corner(t, 2);
    final area = (b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x);
    if (area == 0) continue;
    int first(double v, double from) => ((v - from) / floors.spacing).floor();
    int within(int v, int most) => clampDouble(v + 0.0, 0, most - 1.0).toInt();
    final xs = [a.x, b.x, c.x]..sort(), zs = [a.z, b.z, c.z]..sort();
    final li = within(first(xs.first, floors.x0), floors.nx);
    final hi = within(first(xs.last, floors.x0) + 1, floors.nx);
    final lk = within(first(zs.first, floors.z0), floors.nz);
    final hk = within(first(zs.last, floors.z0) + 1, floors.nz);
    for (var k = lk; k <= hk; k++) {
      for (var i = li; i <= hi; i++) {
        final x = floors.x0 + i * floors.spacing;
        final z = floors.z0 + k * floors.spacing;
        // The weights of the corners. A place on an edge counts.
        final v = ((x - a.x) * (c.z - a.z) - (z - a.z) * (c.x - a.x)) / area;
        final w = ((b.x - a.x) * (z - a.z) - (b.z - a.z) * (x - a.x)) / area;
        if (v < -reach || w < -reach || v + w > 1 + reach) continue;
        final y = a.y + (b.y - a.y) * v + (c.y - a.y) * w;
        final column = i + floors.nx * k;
        for (var p = floors.first[column]; p < floors.first[column + 1]; p++) {
          if ((floors.heights[p] - y).abs() <= apart) {
            floors.marks[p] |= PlaceMark.boxes;
          }
        }
      }
    }
  }
}

// alloc-cold: as above.
/// Returns the lowest and the highest corner of the triangles of [boxes] that
/// the game has not blocked, wider by [aside] and higher by [above], or null
/// without one.
List<double>? walkBoxesBox(
  WalkBoxes boxes, {
  double aside = 16,
  double above = 16,
}) {
  final out = [
    for (var i = 0; i < 6; i++) i < 3 ? double.infinity : -double.infinity,
  ];
  void take(Vec v) {
    for (final (i, x) in [v.x, v.y, v.z].indexed) {
      if (x < out[i]) out[i] = x;
      if (x > out[i + 3]) out[i + 3] = x;
    }
  }

  for (var t = 0; t < boxes.triCount; t++) {
    if (boxes.triBlocked(t)) continue;
    for (var k = 0; k < 3; k++) {
      take(boxes.corner(t, k));
    }
  }
  if (out[0] > out[3]) return null;
  return [
    out[0] - aside,
    out[1] - above,
    out[2] - aside,
    out[3] + aside,
    out[4] + above,
    out[5] + aside,
  ];
}
