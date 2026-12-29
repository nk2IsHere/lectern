// A body that walks through the space of a scene.
import 'dart:math' as math;

import 'space_floors.dart';
import 'space_grid.dart';

/// A body that walks through a [SpaceGrid] by steps.
final class SpaceBody {
  /// The half width and the height of a person.
  static const halfWidth = 0.3, tall = 1.8;

  /// The place of the feet.
  double x = 0, y = 0, z = 0;
  double half = halfWidth, height = tall;

  /// The height that the body steps up without a jump. A whole block is 1.
  double up = 0.6;

  /// The deepest step down that the body takes. A deeper one stops it at the
  /// edge like a wall.
  double down = double.infinity;

  /// The places that the body keeps to, or null for a body that goes anywhere. A
  /// place with a mark of [never] stops it like an edge, and one without all
  /// marks of [only]. A body that starts on such a place goes on until it is
  /// off it.
  SpaceFloors? floors;
  int never = PlaceMark.lava, only = 0;

  /// Whether a wall or an edge stopped the last [walk] on each axis.
  bool stoppedX = false, stoppedZ = false;

  /// Whether an edge or the end of its places was among the things that stopped
  /// it.
  bool atEdge = false;

  /// The height of the ground under the body after the last [walk], or
  /// [SpaceGrid.none]. A body in the air stays there. The caller brings it down.
  double ground = SpaceGrid.none;

  /// The longest step on one axis. A longer one could pass a wall.
  static const _step = 0.2;

  /// The height above the ground up to which a body stands on it and goes down
  /// with it.
  static const _stands = 0.02;

  /// Moves the body by [dx] and [dz] along the walls, up steps and down with
  /// the ground. Returns whether nothing stopped it. A body that has no room
  /// where it starts goes through what is around it until it is out.
  bool walk(SpaceGrid g, double dx, double dz) {
    stoppedX = stoppedZ = atEdge = false;
    final n = math.max(1, (math.max(dx.abs(), dz.abs()) / _step).ceil());
    final sx = dx / n, sz = dz / n;
    ground = g.groundAt(x, y, z, half: half);
    for (var i = 0; i < n; i++) {
      if (sx != 0 && !stoppedX) stoppedX = !_to(g, x + sx, z);
      if (sz != 0 && !stoppedZ) stoppedZ = !_to(g, x, z + sz);
    }
    return !stoppedX && !stoppedZ;
  }

  bool _to(SpaceGrid g, double tx, double tz) {
    final stood = y - ground <= _stands || ground == double.infinity;
    var feet = y;
    if (!g.fits(tx, y, tz, half: half, height: height)) {
      final free = g.fits(x, y, z, half: half, height: height);
      if (free) {
        // The least step that has room, as a higher one can be a shelf.
        feet = _stepUp(g, tx, tz);
        if (feet.isInfinite) return false;
      }
    }
    final under = g.groundAt(tx, feet, tz, half: half);
    if (stood && under < feet - _stands && y - under > down) {
      atEdge = true;
      return false;
    }
    if (floors case final f?
        when !f.allows(tx, feet, tz, never: never, only: only) &&
            f.allows(x, y, z, never: never, only: only)) {
      atEdge = true;
      return false;
    }
    x = tx;
    z = tz;
    ground = under;
    // Only a body that stood on the ground goes down a small step with it.
    y = stood && under.isFinite && feet - under <= up ? under : feet;
    return true;
  }

  /// The height of the feet after a step up at [tx], [tz], or infinity.
  double _stepUp(SpaceGrid g, double tx, double tz) {
    // The surfaces of the step end within this many cells.
    final rise = g.cell / 2;
    for (var h = rise; h < up + rise; h += rise) {
      final top = math.min(h, up);
      final under = g.groundAt(tx, y + top, tz, half: half, down: top);
      if (under.isInfinite) continue;
      if (g.fits(tx, under, tz, half: half, height: height) &&
          g.fits(x, under, z, half: half, height: height)) {
        return under;
      }
    }
    return double.infinity;
  }
}
