@Tags(['slicedata'])
library;

import 'dart:math' as math;

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';

import 'scene_run.dart';

/// Falling Blocks of Story Mode Extras at each of its hits.
void main() {
  // The extension runs the Lua of the player's mods.
  registerUiMod();
  tearDown(() => PlayerMods.root = null);

  Object skip(String slice) =>
      SliceOverlays.playable(slice) ? false : 'no slice';

  final ride = convertedSlice('ep202_male', season: 's2');
  test('Falling Blocks break loose, bounce and rest on the ground', () {
    // The lowest corner of each block that shows, how many corners are at that
    // height and where the block is, by the time.
    const corners = '''
      local all = {}
      for index = 1, 60 do
        local name = "obj_extraFalling_" .. index
        if AgentExists(name) and not AgentIsHidden(name) then
          local size = AgentGetProperty(name, "Render Global Scale")
          local tall = size * AgentGetProperty(name, "Render Axis Scale").y
          local low, count, wide = 1000, 0, size / 2
          for _, x in ipairs{ -wide, wide } do for _, z in ipairs{ -wide, wide } do
            for _, y in ipairs{ 0, tall } do
              local height = AgentLocalToWorld(name, Vector(x, y, z)).y
              if height < low - 0.005 then low, count = height, 1
              elseif height < low + 0.005 then count = count + 1 end
            end
          end end
          local at = AgentLocalToWorld(name, Vector(0, tall / 2, 0))
          all[#all + 1] = string.format("%.3f %d %.3f %.3f %.3f", low, count, at.x, at.y, at.z)
        end
      end
      return table.concat(all, "|")
    ''';
    (SceneRun, List<(double, List<List<double>>)>) smash(
      String? option,
      double until,
    ) {
      final seen = <(double, List<List<double>>)>[];
      final run = playScene(
        ride,
        'BeaconTownDamaged',
        dialog: 'env_beaconTownDamaged_fight.dlog',
        node: 'amb_roofSmash',
        option: option,
        until: until,
        pilot: true,
        fps: 60,
        each: (g) {
          final all = g.lua.sm.doString(corners).first;
          if (all.isEmpty) return;
          seen.add((
            g.clock,
            [
              for (final block in all.split('|'))
                [for (final v in block.split(' ')) double.parse(v)],
            ],
          ));
        },
      );
      return (run, seen);
    }

    final (without, none) = smash(null, 12);
    final (run, seen) = smash('falling_blocks', 12);
    expect(none, isEmpty);
    expect(run.chores, without.chores);
    expect([...run.errors, ...without.errors], isEmpty);

    // They stand in the house as the hit takes its pieces away. In the seconds
    // after it each one flies, meets the ground twice and rests.
    final (hit, first) = seen.first;
    expect(first.length, 47);
    final starts = <double>[], rests = <double>[];
    for (var block = 0; block < first.length; block++) {
      final way = [for (final (time, all) in seen) (time - hit, all[block])];
      final ground = way.last.$2[0].roundToDouble();
      expect(ground, anyOf(0, 1));
      expect(way.first.$2[0], greaterThan(ground));
      bool moved((double, List<double>) a, (double, List<double>) b) =>
          [2, 3, 4].any((v) => (a.$2[v] - b.$2[v]).abs() > 0.002);
      starts.add(way.firstWhere((w) => moved(w, way.first)).$1);
      rests.add(way.lastWhere((w) => moved(w, way.last)).$1);
      var bounces = 0;
      for (var i = 1; i < way.length; i++) {
        expect(way[i].$2[0], greaterThan(ground - 0.02), reason: '$block');
        final down = i > 1 && way[i - 1].$2[3] < way[i - 2].$2[3];
        if (down && way[i].$2[3] > way[i - 1].$2[3]) bounces++;
      }
      expect(bounces, 2, reason: '$block');
      // It lies on a face, whose four corners are on the ground.
      expect(way.last.$2[0], closeTo(ground, 0.005));
      expect(way.last.$2[1], 4);
    }
    starts.sort();
    expect(starts.last - starts.first, inInclusiveRange(0.3, 0.6));
    expect(starts.toSet().length, greaterThan(20));
    // All rest before the scene cuts, 3.6 seconds after the hit.
    expect(rests.reduce(math.max), lessThan(3.4));
    final last = seen.last.$2;
    for (final (i, a) in last.indexed) {
      for (final b in last.skip(i + 1)) {
        final apart = math.sqrt(
          math.pow(a[2] - b[2], 2) + math.pow(a[4] - b[4], 2),
        );
        expect(apart, greaterThan(1));
      }
    }
  }, skip: skip(ride));
}
