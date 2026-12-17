import 'package:prismarine_ecs/prismarine_ecs.dart';

import 'clock_system.dart' show clockUpdated;
import 'poses.g.dart';
import 'root_system.dart' show rootActive;

/// The `Routing.bits`. The binding contributes, its own contribution is at
/// 1e-5 or more, its additive mix is under 1, its additive mix is under
/// 1 - 1e-6.
const routeAlive = 1, routeActive = 2, routeMasking = 4, routeCovers = 8;

/// Sets each binding's `Weight` and `Routing` from its clock and those of its
/// chores, as the poses pass's walk reads them. The contribution is
/// `Controller.contribution`, its own times its chore's, 0 while it is not
/// active, up to the root chore's controller. A binding under a chore
/// without a root's row, such as a look-at's axis chore, gets 0 and no bits.
final class RoutingStep extends ChunkSystem {
  // alloc-cold: once per store and isolate
  RoutingStep(this.t)
    : super(
        'routing step',
        Query(t.clock.store, all: [t.clock, t.routing, t.weight]),
        writes: [t.routing, t.weight],
        readsOthers: [t.clock, t.rootClock],
      );

  final PosesTables t;

  /// The chain of a binding's clocks up to its root, deepest first.
  final _chain = List<int>.filled(64, 0);

  @override
  void runChunk(int chunk, int from, int to, int since) {
    final route = t.routing..view(chunk);
    final weight = t.weight..view(chunk);
    final c = t.clock..view(chunk);
    for (var r = from; r < to; r++) {
      final w = _contribution(c.idAt(r));
      final flags = c.flagsAt(r);
      final own = c.ownAt(r), add = c.additiveAt(r);
      weight
        ..setWAt(r, w)
        ..setTAt(r, c.timeAt(r))
        ..setAAt(r, add);
      route.setBitsAt(
        r,
        (flags & clockUpdated != 0 && !(w < 1e-5) ? routeAlive : 0) |
            (own >= 1e-5 ? routeActive : 0) |
            (add < 1 ? routeMasking : 0) |
            (add < 1 - 1e-6 ? routeCovers : 0),
      );
    }
  }

  /// `Controller.contribution` of the binding of clock [id].
  double _contribution(int id) {
    final c = t.clock, root = t.rootClock, chain = _chain;
    var n = 0, e = id;
    while (c.has(e) && n < chain.length) {
      chain[n++] = e;
      e = c.chore(e);
    }
    if (!root.has(e)) return 0;
    var w = root.flags(e) & rootActive != 0 ? root.own(e) * 1.0 : 0.0;
    for (var k = n - 1; k >= 0; k--) {
      final b = chain[k];
      w = c.flags(b) & rootActive != 0 ? c.own(b) * w : 0.0;
    }
    return w;
  }
}
