// The space of a running session (mcsm_space): the set that it is cut from
// and the game's walk boxes over its floors.
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_space/mcsm_space.dart';

import '../look/runtime_frame_source.dart';
import '../session/session.dart';
import '../sim/frame.dart' show firstDrawn3dScene;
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
/// [WalkTriangles.markOn] for the triangles of [boxes] that the game has not
/// blocked.
void markWalkBoxes(
  SpaceFloors floors,
  WalkBoxes boxes, {
  double apart = 0.75,
}) => boxes.triangles.markOn(floors, apart: apart);

// alloc-cold: as above.
/// [WalkTriangles.box] for the triangles of [boxes] that the game has not
/// blocked.
List<double>? walkBoxesBox(
  WalkBoxes boxes, {
  double aside = 16,
  double above = 16,
}) => boxes.triangles.box(aside: aside, above: above);
