@Tags(['slicedata'])
library;

import 'dart:io';
import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import 'game_side.dart';
import 'steps.dart';
import 'street.dart' show mods;
import 'values.dart';

/// The feet of the player and of each kind of enemy on the ground, by the clips
/// of the game.
void main() {
  setUpAll(registerCombat);

  for (final (season, episode, agent, kind) in const [
    ('s1', 'ep105', 'Zombie01', 'ZombieSpawn'),
    ('s2', 'ep202', 'skm1_zombie_combat01', 'CombatZombie_Enabled'),
    ('s2', 'ep202', 'skM1_stray_combat01', 'CombatStray_Enabled'),
  ]) {
    final slice = convertedSlice('${episode}_male', season: season);
    test('$kind steps in all directions without a slide', () {
      final v = FightValues.read(
        rulesOf('$episode.yml'),
        fileOf('[{scene: a}]'),
        [],
      ).single.foes[kind]!.steps;
      final steps = Steps(slice);
      addTearDown(steps.dispose);
      for (final speed in [0.8, 1.5, 2.2, v.walk, v.walk * 1.25]) {
        for (var way = -135; way <= 180; way += 45) {
          final slid = steps.slideOf(agent, v, speed, way * math.pi / 180);
          expect(slid, lessThan(0.07), reason: '$speed m/s at $way degrees');
        }
      }
    }, skip: Directory(slice).existsSync() ? false : 'no slice at $slice');
  }

  for (final (season, episode) in const [('s1', 'ep105'), ('s2', 'ep202')]) {
    final slice = convertedSlice('${episode}_male', season: season);
    test('Jesse steps at each speed without a slide in $episode', () {
      // Some of the clips come from other episodes.
      mods(on: true);
      final v = FightValues.read(
        rulesOf('$episode.yml'),
        fileOf('[{scene: a}]'),
        [],
      ).single.steps;
      final steps = Steps(slice);
      addTearDown(steps.dispose);
      for (var speed = 1.0; speed <= v.sprint; speed += 0.2) {
        for (final way in [0.0, 45.0, 180.0]) {
          final slid = steps.slideOf('Jesse', v, speed, way * math.pi / 180);
          expect(slid, lessThan(0.05), reason: '$speed m/s at $way degrees');
        }
      }
    }, skip: Directory(slice).existsSync() ? false : 'no slice at $slice');
  }
}
