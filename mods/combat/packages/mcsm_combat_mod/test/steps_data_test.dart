@Tags(['slicedata'])
library;

import 'dart:io';
import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import 'enemies.dart';
import 'values.dart';

/// The feet of each kind of enemy on the ground, by the clips of the game.
void main() {
  for (final (season, episode, agent, kind) in const [
    ('s1', 'ep105', 'Zombie01', 'ZombieSpawn'),
    ('s2', 'ep202', 'skm1_zombie_combat01', 'CombatZombie_Enabled'),
    ('s2', 'ep202', 'skM1_stray_combat01', 'CombatStray_Enabled'),
  ]) {
    final slice = convertedSlice('${episode}_male', season: season);
    test('$kind steps in all directions without a slide', () {
      final v = FightValues.read(
        rulesOf('$episode.yml'),
        '[{scene: a}]',
        [],
      ).single.foes[kind]!.steps;
      final index = SliceIndex(slice);
      for (final speed in [0.8, 1.5, 2.2, v.walk, v.walk * 1.25]) {
        for (var way = -135; way <= 180; way += 45) {
          final slid = slideOf(index, agent, v, speed, way * math.pi / 180);
          expect(slid, lessThan(0.07), reason: '$speed m/s at $way degrees');
        }
      }
    }, skip: Directory(slice).existsSync() ? false : 'no slice at $slice');
  }
}
