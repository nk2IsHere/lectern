// The clear way from the camera to the player. Leaves and vines give way to it, as
// there are too many of them for the camera to go around each.
import 'package:lectern_mod/game.dart' show Agent, Game, Property, SceneAgent;
import 'package:prismarine_snap/prismarine_snap.dart';

const _to = Property('Clear Way To');
const _height = Property('Clear Way Height');
const _radius = Property('Clear Way Radius');
const _near = Property('Clear Way Near');
const _gives = Property('Render Clears Way');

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
  /// Clears the way of the [camera] to the [player] among the agents of the
  /// [scene].
  void begin(Game game, Agent camera, Agent player, List<SceneAgent> scene) {
    if (!_isOn) return;
    camera
      ..setText(_to, player.name)
      ..setNumber(_height, _chest)
      ..setNumber(_radius, radius)
      ..setNumber(_near, near);
    final figures = {
      for (final o in scene)
        if (o.skeleton.isNotEmpty) o.agent,
    };
    final all = [
      for (final o in scene)
        if (o.kind == 'mesh' && !_isHeld(o.agent, figures)) o.agent,
    ];
    game.readShown(all);
    for (final a in all) {
      if (!a.isShown) continue;
      _things.add(a);
      a.setFlag(_gives, true);
    }
  }

  /// Whether [a] hangs on a figure. A sword before the player stays whole.
  static bool _isHeld(Agent a, Set<Agent> figures) {
    for (var at = (a..read()).parent; at != null; at = (at..read()).parent) {
      if (figures.contains(at)) return true;
    }
    return false;
  }

  // alloc-cold: once per fight
  void end(Agent camera) {
    if (!_isOn) return;
    camera
      ..clear(_to)
      ..clear(_height)
      ..clear(_radius)
      ..clear(_near);
    for (final a in _things) {
      a.clear(_gives);
    }
    _things.clear();
  }

  void snapWrite(SnapWriter w) => w.list(_things, (a) => w.ref(a));
  void snapRead(SnapReader r) => r.listInto(_things, () => r.ref<Agent>());
}
