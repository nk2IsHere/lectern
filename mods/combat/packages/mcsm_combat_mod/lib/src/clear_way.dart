// The clear way from the camera to the player. Leaves and vines give way to it, as
// there are too many of them for the camera to go around each.
import 'package:lectern_mod/game.dart' show Agent;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import 'bridge.dart';
import 'float_key.dart';
import 'shown.dart';

final _to = symbolOfLua('Clear Way To');
final _height = symbolOfLua('Clear Way Height');
final _radius = symbolOfLua('Clear Way Radius');
final _near = symbolOfLua('Clear Way Near');
final _gives = symbolOfLua('Render Clears Way');

/// Leaves out what is cut from a texture, such as leaves, where it is close to the
/// camera of a fight, and where it is nearer than the player and covers the player
/// or the middle of the frame. The programs of the meshes do it by the keys that this sets once. The
/// shadows of the leaves stay.
final class ClearWay {
  ClearWay(this.radius, this.near);

  /// The radius of the clear way at the player, 0 for none.
  final double radius;

  /// The share of the way to the player on which the whole frame is clear, 0 for
  /// none.
  final double near;

  bool get _isOn => radius > 0 || near > 0;

  /// The things of the scene that give way.
  final _things = <Agent>[];

  /// The height of the chest of the player.
  static const _chest = 1.15;

  // alloc-cold: once per fight
  void begin(GameSession s, Agent camera, Agent player) {
    if (!_isOn) return;
    s.runtime
        .agentTransientSet(camera.name, entry: camera.data)
        .setLocal(_to, 'string', player.name);
    setFloat(s, camera, _height, _chest);
    setFloat(s, camera, _radius, radius);
    setFloat(s, camera, _near, near);
    for (final a in player.scene.handles) {
      if (a.data.kind != 'mesh' || _isHeld(a) || !isShown(s, a)) continue;
      _things.add(a);
      s.runtime
          .agentTransientSet(a.name, entry: a.data)
          .setLocal(_gives, 'bool', true);
    }
  }

  /// Whether [a] hangs on a figure. A sword before the player stays whole.
  static bool _isHeld(Agent a) {
    for (var at = a.liveParent; at != null; at = at.liveParent) {
      if (at.data.skeleton != null) return true;
    }
    return false;
  }

  // alloc-cold: once per fight
  void end(GameSession s, Agent camera) {
    if (!_isOn) return;
    s.runtime.agentTransientSet(camera.name, entry: camera.data)
      ..remove(_to)
      ..remove(_height)
      ..remove(_radius)
      ..remove(_near);
    for (final a in _things) {
      if (!a.alive) continue;
      s.runtime.agentTransientSet(a.name, entry: a.data).remove(_gives);
    }
    _things.clear();
  }

  void snapWrite(SnapWriter w) => w.list(_things, (a) => w.ref(a));
  void snapRead(SnapReader r) => r.listInto(_things, () => r.ref<Agent>());
}
