@Tags(['slicedata'])
library;

import 'dart:math' as math;

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart' show Vector3;

import 'scene_run.dart';

/// Falling Blocks of Story Mode Extras at each of its hits.
void main() {
  // The extension runs the Lua of the player's mods.
  registerUiMod();
  tearDown(() => PlayerMods.root = null);

  Object skip(String slice) =>
      SliceOverlays.playable(slice) ? false : 'no slice';

  final town = convertedSlice('ep202_male', season: 's2');

  // The hits by the start of the dialog node, with the number of blocks and the
  // second at which the shot that shows the fall ends.
  const main = 'env_beaconTownDamaged.dlog';
  const fight = 'env_beaconTownDamaged_fight.dlog';
  for (final (name, dialog, node, count, cut) in [
    ('the gate', main, 'cs_gateCrasher', 31, 10.3),
    ("Stampy's house", fight, 'amb_roofSmash', 47, 8.6),
    ('the bridge', fight, 'amb_leapOffBridge', 30, 13.4),
    ('the mine', fight, 'cs_sneakPeekBegins', 30, 14.7),
    ('the memorial', fight, 'cs_memorialDestroyed', 23, 14.2),
  ]) {
    test('Falling Blocks: $name', () {
      final (:run, :blocks, :close) = _play(
        town,
        dialog,
        node,
        'falling_blocks',
        cut,
      );
      final without = _play(town, dialog, node, null, cut);
      expect(without.blocks, isEmpty);
      expect(run.chores, without.run.chores);
      expect([...run.errors, ...without.run.errors], isEmpty);
      expect(blocks.length, count);
      expect(close, isEmpty);

      final starts = <double>[];
      for (final MapEntry(key: block, value: way) in blocks.entries) {
        // It shows at its place in the piece, flies, meets the ground twice and
        // rests.
        final rest = way.last, done = !_moved(way[way.length - 2], rest);
        final ground = done ? rest.low.roundToDouble() : 0.0;
        expect(ground, anyOf(0, 1));
        starts.add(way.firstWhere((w) => _moved(w, way.first)).time);
        var bounces = 0;
        for (var i = 2; i < way.length; i++) {
          expect(way[i].low, greaterThan(ground - 0.02), reason: '$block');
          final down = way[i - 1].at.y < way[i - 2].at.y;
          if (down && way[i].at.y > way[i - 1].at.y) bounces++;
        }
        // The shot can end before the last ones rest.
        if (!done) continue;
        expect(bounces, 2, reason: '$block');
        // It lies on a face, whose four corners are on the ground.
        expect(rest.low, closeTo(ground, 0.005));
        expect(rest.corners, 4);
      }
      // They do not all break loose at once.
      starts.sort();
      expect(starts.last - starts.first, inInclusiveRange(0.3, 0.8));
      expect(starts.toSet().length, greaterThan(count ~/ 3));

      // No two meet once both are on their way. A block is as wide as `wide`.
      final frames = <double, List<_Block>>{};
      for (final way in blocks.values) {
        final start = way.firstWhere((w) => _moved(w, way.first)).time;
        for (final w in way) {
          if (w.time > start + 0.1) (frames[w.time] ??= []).add(w);
        }
      }
      for (final all in frames.values) {
        for (final (i, a) in all.indexed) {
          for (final b in all.skip(i + 1)) {
            final least = (a.wide + b.wide) / 2 * 0.9;
            expect(a.at.distanceTo(b.at), greaterThan(least));
          }
        }
      }
    }, skip: skip(town));
  }

  test('Falling Blocks go under a foot and as the fight begins', () {
    // The blocks of the gate that show, by the second.
    final shown = <double, int>{};
    final run = playScene(
      town,
      'BeaconTownDamaged',
      dialog: main,
      node: 'cs_gateCrasher',
      option: 'falling_blocks',
      until: 57,
      pilot: true,
      answers: {23.5: 2, 40: 2, 46: 2},
      each: (g) {
        final all = g.lua.sm.doString(_corners).first;
        shown[g.clock] = all.isEmpty ? 0 : all.split('|').length;
      },
    );
    expect(run.errors, isEmpty);
    int at(double time) => shown.entries.lastWhere((e) => e.key <= time).value;
    expect(at(10.2), 31);
    expect(at(16), inInclusiveRange(5, 25));
    expect(shown.values.reduce(math.max), 31);
  }, skip: skip(town));
}

/// A block that shows at a time: its lowest corner, how many corners are at that
/// height, its middle and its width.
typedef _Block = ({
  double time,
  double low,
  int corners,
  Vector3 at,
  double wide,
});

bool _moved(_Block a, _Block b) => a.at.distanceTo(b.at) > 0.003;

/// Lua for the blocks that show, by their numbers.
const _corners = '''
  local all = {}
  for index = 1, 200 do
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
      all[#all + 1] = string.format("%d %.3f %d %.3f %.3f %.3f %.2f",
        index, low, count, at.x, at.y, at.z, size)
    end
  end
  return table.concat(all, "|")
''';

/// Lua for those who have a block in them, and for the camera if one is nearer
/// than 1.5 m.
const _close = '''
  local scene = AgentGetScene("Jesse")
  local people, all = {}, {}
  for _, agent in ipairs(SceneGetAgents(scene)) do
    local name = AgentGetName(agent)
    if AgentHasProperty(agent, "Skeleton File") and not AgentIsHidden(agent) and name ~= "Colossus"
        and not name:find("^obj_") and not name:find("^fx_") and not name:find("^ui_") then
      people[name] = AgentGetWorldPos(agent)
    end
  end
  local view = AgentGetWorldPos(SceneGetCamera(scene))
  for index = 1, 200 do
    local block = "obj_extraFalling_" .. index
    if AgentExists(block) and not AgentIsHidden(block) then
      local at = AgentGetWorldPos(block)
      if VectorDistance(at, view) < 1.5 then all[#all + 1] = "camera" end
      for name, feet in pairs(people) do
        local beside = math.sqrt((at.x - feet.x) ^ 2 + (at.z - feet.z) ^ 2)
        if beside < 0.8 and at.y > feet.y - 0.5 and at.y < feet.y + 2 then all[#all + 1] = name end
      end
    end
  end
  return table.concat(all, " ")
''';

/// Plays [node] of [dialog] in Beacon Town up to [until] and follows each block.
({SceneRun run, Map<int, List<_Block>> blocks, Set<String> close}) _play(
  String town,
  String dialog,
  String node,
  String? option,
  double until,
) {
  final blocks = <int, List<_Block>>{}, close = <String>{};
  final run = playScene(
    town,
    'BeaconTownDamaged',
    dialog: dialog,
    node: node,
    option: option,
    until: until,
    pilot: true,
    fps: 60,
    each: (g) {
      final all = g.lua.sm.doString(_corners).first;
      if (all.isEmpty) return;
      final near = g.lua.sm.doString(_close).first;
      if (near.isNotEmpty) close.add(near);
      for (final block in all.split('|')) {
        final v = [for (final n in block.split(' ')) double.parse(n)];
        (blocks[v[0].round()] ??= []).add((
          time: g.clock,
          low: v[1],
          corners: v[2].round(),
          at: Vector3(v[3], v[4], v[5]),
          wide: v[6],
        ));
      }
    },
  );
  return (run: run, blocks: blocks, close: close);
}
