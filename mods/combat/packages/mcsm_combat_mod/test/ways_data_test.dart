@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import 'street.dart';

/// The camera on ways that were played, in the blocks of their scenes. A row of a
/// way has the time, the player's x, y and z, the yaw and the pitch of the look,
/// the distance, the height and the side of the view and the height of a jump, in
/// hundredths and thousandths.
void main() {
  setUpAll(registerStreet);

  /// The blocks of a scene as the fight at the dialog [node] has them.
  (SpaceGround, FollowValues) fightAt(
    String slice,
    String season,
    String script,
    String dialog,
    String node,
  ) {
    mods(on: true);
    final g =
        GameSession(
            convertedSlice(slice, season: season),
            timeSeed: fixedTimeSeed,
            log: (_) {},
          )
          ..setDevice(1920, 1080)
          ..controls.focused = true;
    g
      ..bootDebugEntry(g.bootEpisodeSet, script, null)
      ..drive = DriveScript([
        DriveStep(
          'GetTotalTime() > 8',
          'local id = Dialog_GetCurrentID() if id then DlgStop(id) end '
              "Game_SetSceneDialog('$dialog') "
              "Dialog_Run('$dialog', '$node', false)",
        ),
      ]);
    while (g.clock < 60) {
      g.tick(1 / 60);
      final f = fightOf(g);
      if (f?.ground case final SpaceGround s) {
        return (s, f!.camera.follow.values);
      }
    }
    throw StateError('no fight at $node');
  }

  /// Goes the ways [names] and tells what is wrong with the camera on them.
  void check((SpaceGround, FollowValues) place, List<String> names) {
    final (ground, v) = place;
    final half = math.tan(v.half);
    for (final name in names) {
      final parts = jsonDecode(File('test/ways/$name.json').readAsStringSync());
      var near = 0, gone = 0, frames = 0, pairs = 0, lens = 0;
      var fastIn = 0.0, fastOut = 0.0;
      for (final part in parts as List) {
        final rows = [
          for (final r in part as List) (r as List).cast<num>().toList(),
        ];
        final c = FollowCamera(v);
        final aways = <double>[];
        final end = rows.last[0] / 100;
        for (var i = 0, n = 0; i / 60 < end; i++) {
          final t = i / 60 * 100;
          while (n + 2 < rows.length && rows[n + 1][0] <= t) {
            n++;
          }
          final a = rows[n], b = rows[n + 1];
          final k = ((t - a[0]) / (b[0] - a[0])).clamp(0.0, 1.0);
          double at(int j) => (a[j] + (b[j] - a[j]) * k) / 100;
          final x = at(1), y = at(2), z = at(3), over = at(9);
          c
            ..yaw = a[4] / 1000 + wrapAngle((b[4] - a[4]) / 1000) * k
            ..pitch = at(5) / 10;
          if (i == 0) {
            c.cut(
              x,
              y,
              z,
              distance: at(6),
              height: at(7),
              aside: at(8),
              room: ground,
            );
          } else {
            c.update(
              1 / 60,
              x,
              y - over,
              z,
              at(6),
              at(7),
              at(8),
              ground,
              over: over,
            );
          }
          frames++;
          aways.add(c.away);
          if (c.away < 1.8) near++;
          // Something solid within half a metre before the lens.
          final flat = math.cos(c.tilt) * 0.5;
          if (ground.free(
                c.x,
                c.y,
                c.z,
                c.x + math.sin(c.yaw) * flat,
                c.y - math.sin(c.tilt) * 0.5,
                c.z + math.cos(c.yaw) * flat,
              ) <
              1) {
            lens++;
          }
          if (aways.length > 6) {
            final speed = (c.away - aways[aways.length - 7]) * 10;
            fastIn = math.max(fastIn, -speed);
            fastOut = math.max(fastOut, speed);
          }
          // The head and the trunk in the frame, 16 to 9.
          final sn = math.sin(c.yaw), cs = math.cos(c.yaw);
          final st = math.sin(c.tilt), ct = math.cos(c.tilt);
          for (final h in const [1.62, 1.0]) {
            final dx = x - c.x, dy = y + h - c.y, dz = z - c.z;
            final ahead = dx * sn + dz * cs, right = dz * sn - dx * cs;
            final deep = ahead * ct - dy * st, up = ahead * st + dy * ct;
            if (deep > 0.2 &&
                up.abs() < deep * half &&
                right.abs() < deep * half * 16 / 9) {
              continue;
            }
            gone++;
            break;
          }
        }
        pairs += _pairs(aways);
      }
      printOnFailure(
        '$name: near $near, gone $gone, lens $lens of $frames, in $fastIn, out $fastOut, '
        'pairs $pairs',
      );
      expect(near / frames, lessThan(0.005), reason: '$name near the head');
      expect(lens / frames, lessThan(0.05), reason: '$name at the lens');
      expect(gone / frames, lessThan(0.005), reason: '$name out of the frame');
      // A player who is thrown to the camera adds to its own speed, and it slips
      // past a trunk right before the lens.
      expect(fastIn, lessThan(15), reason: '$name nearer');
      expect(fastOut, lessThan(3), reason: '$name farther away');
      expect(pairs, lessThan(2), reason: '$name in and out');
    }
  }

  Object skip(String slice, String season) {
    final dir = convertedSlice(slice, season: season);
    return Directory(dir).existsSync() ? false : 'no slice at $dir';
  }

  test('the camera is calm in the horde', () {
    check(
      fightAt(
        'ep105_male',
        's1',
        'JungleFortressNight',
        'env_jungleFortressNight.dlog',
        'cs_fightSetup',
      ),
      ['horde', 'horde_still', 'horde_trunks'],
    );
  }, skip: skip('ep105_male', 's1'));

  test('the camera is calm in the first night', () {
    check(
      fightAt(
        'ep101_male',
        's1',
        'Wilderness',
        'env_wilderness.dlog',
        'cs_combatBegins',
      ),
      ['night', 'night_still'],
    );
  }, skip: skip('ep101_male', 's1'));

  test('the camera is calm in the street', () {
    check(
      fightAt(
        'ep202_male',
        's2',
        'BeaconTownRebuilt',
        'env_beaconTownRebuilt.dlog',
        'cs_fightZombies',
      ),
      ['street_1', 'street_2', 'street_3'],
    );
  }, skip: noStreet);
}

/// How often the distance goes in by more than 0.7 m and out again within three
/// seconds.
int _pairs(List<double> aways) {
  final turns = <(int, double)>[];
  var low = aways.first, high = low, lowAt = 0, highAt = 0, way = 0;
  for (final (i, v) in aways.indexed) {
    if (v > high) (high, highAt) = (v, i);
    if (v < low) (low, lowAt) = (v, i);
    if (way >= 0 && high - v > 0.7) {
      turns.add((highAt, high));
      way = -1;
      (low, lowAt) = (v, i);
    } else if (way <= 0 && v - low > 0.7) {
      turns.add((lowAt, low));
      way = 1;
      (high, highAt) = (v, i);
    }
  }
  var out = 0;
  for (var i = 1; i + 1 < turns.length; i++) {
    final far = turns[i - 1], near = turns[i], again = turns[i + 1];
    if (near.$2 < far.$2 && again.$1 - far.$1 < 180) out++;
  }
  return out;
}
