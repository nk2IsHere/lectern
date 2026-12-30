@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_space/mcsm_space.dart';
import 'package:test/test.dart';

/// A place of a fight. [walk] gives walk boxes other than those of the scene.
/// [reached] is the least area that a walker reaches from Jesse, or from the
/// walk boxes.
typedef _Place = ({
  String slice,
  String script,
  String? command,
  double at,
  String? walk,
  double reached,
});

const _act3 = 'LogicSet( kAct, 3 );';
const _places = <_Place>[
  (
    slice: 'ep101_male',
    script: 'Wilderness',
    command: 'LogicSet( "1 - Told Reuben to Run", true );',
    at: 8,
    walk: null,
    reached: 1000,
  ),
  (
    slice: 'ep103_male',
    script: 'SorenGrinder',
    command: null,
    at: 10,
    walk: null,
    reached: 300,
  ),
  (
    slice: 'ep103_male',
    script: 'SorenPortalRoom',
    command: _act3,
    at: 20,
    walk: 'adv_sorenPortalRoom_combat',
    reached: 700,
  ),
  (
    slice: 'ep105_male',
    script: 'JungleFortressNight',
    command: 'LogicSet( "1 - Jungle Temple Choice", 1 );',
    at: 15,
    walk: 'adv_jungleFortressNightMobs',
    reached: 7000,
  ),
  (
    slice: 'ep107_male',
    script: 'BadlandsOutskirts',
    command: 'LogicSet("1 - Debug Mob Encounter", true );',
    at: 10,
    walk: null,
    reached: 3000,
  ),
  (
    slice: 'ep202_male',
    script: 'BeaconTownRebuilt',
    command: 'LogicSet( "Debug ID", 1 );',
    at: 15,
    walk: null,
    reached: 2500,
  ),
  (
    slice: 'ep203_male',
    script: 'PrisonZombieMine.lua',
    command: 'LogicSet( "Debug ID", 1 );',
    at: 10,
    walk: null,
    reached: 2000,
  ),
  (
    slice: 'ep203_male',
    script: 'PrisonMaze.lua',
    command:
        "LogicSet('bEnteredPrisonMaze', true); LogicSet( \"Debug ID\", 3 );",
    at: 8,
    walk: 'adv_prisonMaze_combat1',
    reached: 1200,
  ),
  (
    slice: 'ep204_male',
    script: 'UnderneathXaraTown',
    command: 'LogicSet( kAct, 3 ); LogicSet( "Debug ID", 1 );',
    at: 10,
    walk: 'adv_underneathXaraTown_return',
    reached: 2500,
  ),
];

/// The share of the places on the walk boxes that things may take. Each
/// triangle has as many places as the others, thus the narrow ones beside a
/// wall count more than their area. The boxes of the horde go through trees and
/// ruins.
const _taken = 0.08, _takenByTrees = 0.2;

void main() {
  for (final p in _places) {
    final slice = convertedSlice(
      p.slice,
      season: p.slice.startsWith('ep1') ? 's1' : 's2',
    );
    test('${p.slice} ${p.script}: the walk boxes are on the floors', () {
      final g = GameSession(slice, timeSeed: fixedTimeSeed, log: (_) {})
        ..controls.focused = true;
      g.bootDebugEntry(g.bootEpisodeSet, p.script, p.command);
      while (g.clock < p.at) {
        g.tick();
      }
      final boxes = switch (p.walk) {
        final name? => g.walkBoxesNamed('$name.wbox'),
        _ => g.sceneWalkBoxes(g.scenes.scene(shownSceneOf(g)!)!),
      }!;
      final set = spaceSetOf(g, box: walkBoxesBox(boxes)!)!;
      final space = cutSceneSpace(set)!, ways = space.ways();
      final f = space.floors;
      markWalkBoxes(f, boxes);
      // The middle of each triangle and places on the way to its corners.
      var all = 0, taken = 0, from = -1;
      for (var t = 0; t < boxes.triCount; t++) {
        if (boxes.triBlocked(t)) continue;
        final corners = [for (var k = 0; k < 3; k++) boxes.corner(t, k)];
        final [a, b, c] = corners;
        final x = (a.x + b.x + c.x) / 3, y = (a.y + b.y + c.y) / 3;
        final z = (a.z + b.z + c.z) / 3;
        for (final to in corners) {
          for (final s in const [0.1, 0.3, 0.5, 0.7, 0.9]) {
            final px = x + (to.x - x) * s, pz = z + (to.z - z) * s;
            final py = y + (to.y - y) * s;
            all++;
            final ground = space.grid.groundAt(px, py + 0.6, pz, down: 1.4);
            if (ground.isInfinite) {
              taken++;
            } else if (from < 0) {
              from = f.at(px, py, pz);
            }
          }
        }
      }
      expect(all, greaterThan(20));
      expect(
        taken / all,
        lessThan(p.walk == _places[3].walk ? _takenByTrees : _taken),
      );
      final reached = ways.reachedFrom(from);
      final area = reached.fold(0, (sum, r) => sum + r) * f.spacing * f.spacing;
      expect(area, greaterThan(p.reached));
      // Jesse and what a hand holds are no part of the set.
      expect(set.meshes.any((m) => m.stem.startsWith('sk')), isFalse);
    }, skip: Directory(slice).existsSync() ? false : 'no slice at $slice');
  }

  final graveyard = convertedSlice('ep106_male', season: 's1');
  test('a fight without walk boxes has a floor around Jesse', () {
    final g = GameSession(graveyard, timeSeed: fixedTimeSeed, log: (_) {})
      ..controls.focused = true;
    g.bootDebugEntry(
      g.bootEpisodeSet,
      'CreepyMansionGraveyard',
      "LogicSet('Debug - Dialog', 'env_creepyMansionGraveyard.dlog')",
    );
    while (g.clock < 20) {
      g.tick();
    }
    final at = g.scenes.findAgent('Jesse')!.position;
    final set = spaceSetOf(
      g,
      box: [for (var i = 0; i < 6; i++) at[i % 3] + (i < 3 ? -24 : 24)],
    )!;
    final space = cutSceneSpace(set)!, f = space.floors;
    final from = f.at(at[0], at[1], at[2]);
    expect(f.heights[from], closeTo(at[1], 0.1));
    final n = space.ways().reachedFrom(from).fold(0, (sum, r) => sum + r);
    expect(n * f.spacing * f.spacing, greaterThan(1200));
    // A part that the story shows later is in the set on demand.
    final less = spaceSetOf(g, box: set.box, counts: (_) => false)!;
    expect(less.meshes, isEmpty);
  }, skip: Directory(graveyard).existsSync() ? false : 'no slice');

  final portals = convertedSlice('ep103_male', season: 's1');
  test('a chest is in a set on demand, as it was built', () {
    final g = GameSession(portals, timeSeed: fixedTimeSeed, log: (_) {})
      ..controls.focused = true;
    g.bootDebugEntry(g.bootEpisodeSet, 'SorenPortalRoom', null);
    while (g.clock < 8) {
      g.tick();
    }
    final [x, y, z] = g.scenes.findAgent('obj_chestA')!.position;
    double top(bool? Function(String agent)? counts) => cutSpaceSet(
      spaceSetOf(
        g,
        box: [x - 4, y - 4, z - 4, x + 4, y + 4, z + 4],
        counts: counts,
      )!,
    )!.groundAt(x, y + 1.5, z);
    expect(top(null), closeTo(y, 0.01));
    expect(
      top((agent) => agent == 'obj_chestA' ? true : null),
      closeTo(y + 0.875, 0.07),
    );
  }, skip: Directory(portals).existsSync() ? false : 'no slice');
}
