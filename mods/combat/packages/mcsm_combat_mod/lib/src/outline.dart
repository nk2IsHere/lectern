// What the frame shows of the outline of the next block. The screen draws it over
// the frame, thus the parts behind something have to be found here.
import 'package:mcsm_space/mcsm_space.dart';

import 'fight.dart';
import 'reach.dart';

/// The sight of the edges of a cube of one unit.
final class OutlineSight {
  /// The parts of an edge that are seen or hidden each for itself.
  static const parts = 8;

  final _line = Line();
  final _hit = SpaceHit();

  /// Returns a bit for each part of the edge from [ax], [ay], [az] to [bx], [by],
  /// [bz] that nobody and no block hides from the camera of [f].
  int of(
    Fight f,
    SpaceGrid grid,
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) {
    var out = 0;
    for (var i = 0; i < parts; i++) {
      final u = (i + 0.5) / parts;
      final x = ax + (bx - ax) * u, y = ay + (by - ay) * u;
      if (_sees(f, grid, x, y, az + (bz - az) * u)) out |= 1 << i;
    }
    return out;
  }

  bool _sees(Fight f, SpaceGrid grid, double x, double y, double z) {
    final c = f.follow, l = _line..set(c.x, c.y, c.z, x, y, z);
    if (l.touches(f.x, f.feet.shown, f.z, _wide, _high)) return false;
    for (var i = 0; i < f.foes.length; i++) {
      final o = f.foes[i], k = o.values;
      if (o.alive && l.touches(o.x, o.feet.shown, o.z, k.body, k.height)) {
        return false;
      }
    }
    for (var i = 0; i < f.friends.all.length; i++) {
      final o = f.friends.all[i];
      if (o.agent == null) continue;
      if (l.touches(o.x, o.feet.shown, o.z, _wide, _high)) return false;
    }
    if (!grid.ray(c.x, c.y, c.z, x, y, z, _hit, mask: SpaceKind.body)) {
      return true;
    }
    // The edges lie on the ground and on other blocks.
    final dx = _hit.x - x, dy = _hit.y - y, dz = _hit.z - z;
    return dx * dx + dy * dy + dz * dz < 0.12 * 0.12;
  }

  /// Half the width of a figure with its arms, and its height.
  static const _wide = 0.42, _high = 1.95;
}
