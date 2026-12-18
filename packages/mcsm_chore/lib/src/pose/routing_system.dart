import 'dart:typed_data';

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

  /// Each clock entity's contribution in this run, valid where its stamp is
  /// the run's. The bindings of a chore share its chain up to the root, which
  /// each binding walked in full.
  // alloc: once per system and isolate
  var _memo = Float64List(1024);
  // alloc: once per system and isolate
  var _stamp = Uint32List(1024);
  int _run = 0;

  @override
  void runChunk(int chunk, int from, int to, int since) {
    // The stamps of a run one higher than every stamp kept, 0 being none.
    _run = t.routingRun.run;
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

  /// `Controller.contribution` of the binding of clock [id], from the root
  /// down its chain in the same products, each clock's noted for the run.
  double _contribution(int id) {
    final c = t.clock, root = t.rootClock, chain = _chain, run = _run;
    var n = 0, e = id;
    double w;
    while (true) {
      if (e < _stamp.length && _stamp[e] == run) {
        w = _memo[e];
        break;
      }
      if (!c.has(e)) {
        if (!root.has(e)) {
          _note(chain, n, 0);
          return 0;
        }
        w = root.flags(e) & rootActive != 0 ? root.own(e) * 1.0 : 0.0;
        break;
      }
      // A chain longer than any chore nests has no root's contribution.
      if (n == chain.length) return 0;
      chain[n++] = e;
      e = c.chore(e);
    }
    for (var k = n - 1; k >= 0; k--) {
      final b = chain[k];
      w = c.flags(b) & rootActive != 0 ? c.own(b) * w : 0.0;
      _set(b, w);
    }
    return w;
  }

  /// Notes [w] for the [n] clocks of [chain].
  void _note(List<int> chain, int n, double w) {
    for (var k = 0; k < n; k++) {
      _set(chain[k], w);
    }
  }

  @pragma('vm:prefer-inline')
  void _set(int e, double w) {
    if (e >= _stamp.length) _grow(e);
    _memo[e] = w;
    _stamp[e] = _run;
  }

  void _grow(int e) {
    var n = _stamp.length * 2;
    while (n <= e) {
      n *= 2;
    }
    // alloc: an entity id past every one before
    _memo = Float64List(n)..setAll(0, _memo);
    // alloc: an entity id past every one before
    _stamp = Uint32List(n)..setAll(0, _stamp);
  }
}
