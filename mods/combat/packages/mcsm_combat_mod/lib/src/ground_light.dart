// The light on the blocks of the player.
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart' show symbolOf;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import 'gait.dart' show rootOf;
import 'turn.dart';

final _groupsOf = symbolOfLua('Render Lighting Groups');
final _groups = symbolOfLua('Light Groups');
final _type = symbolOfLua('Light Type');
final _on = symbolOfLua('Light Turned On');
final _colour = symbolOfLua('Light Color');
final _strength = symbolOfLua('Light Intensity');
final _reach = symbolOfLua('Light Max Distance');
final _own = symbolOfLua('Render Diffuse Color');

/// Lets a made block have the light of the scene and not that of the figures.
///
/// The meshes of a scene of the first season have their light in maps, and the
/// lights in the scene are for the figures. A made mesh has no map. It gets two
/// lights of its own here, whose sum is 1 on its upper side and less on the
/// others, and its colour is the light that the scene has baked on the ground
/// under it.
final class GroundLight {
  /// The light from above and from all sides and the one from the side of the
  /// figures' own light.
  GameAgent? _sky, _side;

  /// Whether the second one has its place. The rig with the lights of the figures
  /// still stands for the last shot as the fight begins.
  bool _turned = false;

  /// The group of the blocks, which no light of the game has.
  static final group = {r'$sym': symbolOf('freeCombatGround')};

  /// The names of what the scripts have to make. Without a mesh it is a light.
  static const things = [('sky', ''), ('side', '')];

  // alloc-cold: once per fight
  /// Takes the light [a] that a script made. False for another thing.
  bool take(GameSession s, String name, GameAgent a, GameAgent player) {
    switch (name) {
      case 'sky':
        _sky = a;
        _set(s, a, player, 2, 0.42);
      case 'side':
        _side = a;
        _set(s, a, player, 0, 0.72);
      default:
        return false;
    }
    return true;
  }

  // alloc-cold: once per light and fight
  void _set(GameSession s, GameAgent a, GameAgent player, int type, double k) {
    var groups = '';
    for (final o in player.scene.agents) {
      if (s.propsOf(o).get(_groups) case final v?) groups = v.type;
    }
    if (groups.isEmpty) return;
    s.runtime.agentTransientSet(a.name, entry: a.data)
      ..setLocal(_groups, groups, [group])
      ..setLocal(_type, 'LightType', {
        r'$type': 'LightType',
        'mLightType': type,
      })
      ..setLocal(_colour, 'Color', const [1.0, 1.0, 1.0, 1.0])
      ..setLocal(_strength, 'float', k)
      ..setLocal(_on, 'bool', true);
  }

  // alloc-cold: once per fight
  /// Turns the light [a] to the side from which the strongest light of the
  /// figures comes.
  void _turn(GameSession s, GameAgent a, GameAgent player) {
    final mine = '${s.propsOf(player).get(_groupsOf)?.value}';
    final to = Float64List(7), at = Float64List(7);
    player.worldInto(at, 0);
    var most = 0.0, dx = 0.5, dz = 0.86;
    for (final o in player.scene.agents) {
      final p = s.propsOf(o), k = p.get(_strength)?.value;
      if (k is! num || k <= most || p.get(_on)?.value == false) continue;
      // The others throw shadows alone or have no side.
      if (p.get(_type)?.value case {
        'mLightType': final int type,
      } when type != 0 && type != 1 && type != 7) {
        continue;
      }
      final reaches = switch (p.get(_groups)?.value) {
        final List<Object?> all => all.any(
          (g) => g is Map && mine.contains('${g[r'$sym']}'),
        ),
        _ => false,
      };
      if (!reaches) continue;
      o.worldInto(to, 0);
      final x = to[0] - at[0], z = to[2] - at[2], far = rootOf(x * x + z * z);
      // Those of the rig hang far away and reach farther. The lamps of the place
      // are near or do not reach the player.
      final reach = p.get(_reach)?.value;
      if (far < 40 || reach is num && reach < far) continue;
      most = k.toDouble();
      dx = x / far;
      dz = z / far;
    }
    final q = Turn()..setFacing(dx * 0.6, 0.8, dz * 0.6);
    a.placeWorld(at[0], at[1] + 10, at[2], q.x, q.y, q.z, q.w);
  }

  // alloc-cold: once per block and piece
  /// Gives [a] the baked light [light] of the ground under it, red, green and blue.
  /// Without one, or in a season whose meshes have no such group, it keeps the
  /// light of the thing [like].
  void lights(
    GameSession s,
    GameAgent a,
    Float64List? light, {
    required GameAgent player,
    required GameAgent like,
  }) {
    final had = s.propsOf(like).get(_groupsOf);
    if (had == null) return;
    final side = _side, own = light != null && _sky != null && side != null;
    if (own && !_turned) {
      _turned = true;
      _turn(s, side, player);
    }
    s.runtime.agentTransientSet(a.name, entry: a.data)
      ..setLocal(
        _groupsOf,
        had.type,
        own
            ? {
                r'$map': [
                  [group, group],
                ],
              }
            : had.value,
      )
      ..setLocal(
        _own,
        'Color',
        own ? [light[0], light[1], light[2], 1.0] : const [1.0, 1.0, 1.0, 1.0],
      );
  }

  void snapWrite(SnapWriter w) => w
    ..ref(_sky)
    ..ref(_side)
    ..boolean(_turned);

  void snapRead(SnapReader r) {
    _sky = r.ref<GameAgent?>();
    _side = r.ref<GameAgent?>();
    _turned = r.boolean();
  }
}
