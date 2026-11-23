// The free walk's BlendGraphManager instance (BlendGraphManagerInst): the
// start, loop and stop graphs under one owner controller, a queue of
// requested graphs, and the hand-over from the current graph to the next at
// an ease-out window of the current one that the next eases in through,
// cross-faded over the manager's transition time. See formats/s2/
// walk-animator.md "The blend graph manager".
import 'package:mcsm_chore/mcsm_chore.dart' show Controller;
import 'package:mcsm_lua/mcsm_lua.dart' show f32;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'blend_graph.dart';
import 'blend_graph_data.dart';

/// The graphs' controllers' priority after `WalkAnimatorUsePrioritiesVer2`.
const graphPriority = -549;

/// BlendGraphManagerInst's states (printed "Inactive" … "Stopping").
const bgmInactive = 0, bgmStarting = 2, bgmLooping = 4, bgmStopScheduled = 5;
const bgmStopping = 6;

class BlendGraphManagerInst {
  BlendGraphManagerInst(
    this.bgm,
    this.owner,
    this.param, {
    bool restore = false,
  }) {
    if (restore) return;
    for (final (kind, g) in [
      (kindStart, bgm.start),
      (kindLoop, bgm.loop),
      (kindStop, bgm.stop),
    ]) {
      if (g == null) continue;
      final c = Controller(
        length: 1,
        priority: graphPriority,
        looping: g.looping,
        parent: owner,
      )..ownContribution = 0;
      c.play();
      graphs[kind] = BlendGraphInst(g, kind, c, param);
    }
  }

  final BlendGraphManager bgm;
  final double Function(int? symbol) param;

  /// The owner controller: its contribution is the walker's fade.
  final Controller owner;
  final graphs = <int, BlendGraphInst>{};

  final queue = <BlendGraphInst>[];
  BlendGraphInst? current, next;
  bool crossfading = false;
  double left = 0;
  int state = bgmInactive;

  double get _transition => bgm.transitionTime;

  bool _already(BlendGraphInst g) =>
      identical(g, current) || identical(g, next) || queue.contains(g);

  void _schedule(BlendGraphInst? g) {
    if (g == null) return;
    switch (g.kind) {
      case kindStart:
        if (!_already(g) || next?.kind == kindStop) {
          queue
            ..clear()
            ..add(g);
        }
      case kindLoop:
        if (!_already(g) &&
            (current?.kind == kindStart && !crossfading ||
                next?.kind == kindStart ||
                queue.any((q) => q.kind == kindStart))) {
          queue.add(g);
        }
      default:
        if (!_already(g)) queue.add(g);
    }
    _updateState();
  }

  /// RequestStart: the start graph, then the loop.
  void requestStart() {
    _schedule(graphs[kindStart]);
    _schedule(graphs[kindLoop]);
  }

  /// RequestStop: the stop graph, its parameters read again.
  void requestStop() {
    final g = graphs[kindStop];
    if (g == null) return;
    g.flags = 0;
    _schedule(g);
  }

  /// CancelStop: queued stops leave the queue.
  void cancelStop() {
    queue.removeWhere((g) => g.kind == kindStop);
    _updateState();
  }

  /// Steering: looping, or the current graph past its "STICK CONTROL ON".
  bool get steering => state == bgmLooping || (current?.flags ?? 0) & 0x10 != 0;

  /// The next graph's cross-fade weight.
  double get nextContribution => next?.ctrl.ownContribution ?? 0;

  /// The stop can fade out: no current graph, or its open window ends at
  /// a hold point.
  bool get canFadeOut => current == null || current!.flags & 0x20 != 0;

  /// The current graph's update by [dt] (the walker's scaled time); true
  /// when it ended (a non-looping graph's end or hold point, a loop's wrap).
  bool update(double dt) {
    if (current == null) _activate();
    var ended = false;
    if (current case final c?) ended = c.update(dt);
    if (crossfading) {
      _crossfade(dt);
    } else if (queue.isNotEmpty) {
      _tryBegin();
    }
    _updateState();
    return ended;
  }

  void _activate() {
    if (next case final n?) {
      current?.ctrl.ownContribution = 0;
      current = n;
      n.ctrl.ownContribution = 1;
      next = null;
    } else if (queue.isNotEmpty) {
      final g = current = queue.removeAt(0);
      g.ctrl.ownContribution = 1;
      g.flags &= ~2;
    }
    _updateState();
  }

  void _tryBegin() {
    final c = current;
    if (c == null || c.flags & 6 != 0 || c.window == 0) return;
    for (var i = 0; i < queue.length; i++) {
      final g = queue[i];
      if (!g.easesIn(c.window)) continue;
      queue.removeRange(0, i + 1);
      g.ctrl.priority = c.ctrl.priority + 1;
      next = g;
      g.flags &= ~0x40;
      c.flags = (c.flags | 2) & ~0x40;
      g.flags |= 2;
      left = _transition;
      crossfading = true;
      g.phaseFromWindow(c.window, c.windowFrac);
      g.applyTimes();
      return;
    }
  }

  void _crossfade(double dt) {
    final c = current, n = next;
    if (c == null || n == null) {
      crossfading = false;
      return;
    }
    left = f32(left - dt);
    final t = _transition;
    final done = t == 0 || left <= 0;
    if (done) left = 0;
    n.ctrl.ownContribution = done ? 1 : f32((1 - left / t).clamp(0.0, 1.0));
    if (done) {
      c.flags &= ~2;
      c.ctrl.ownContribution = 0;
      c.reset();
      n.flags &= ~2;
      n.ctrl
        ..ownContribution = 1
        ..priority = graphPriority;
      current = n;
      next = null;
      crossfading = false;
    } else {
      n.phaseFromWindow(c.window, c.windowFrac);
      n.applyTimes();
    }
    _updateState();
  }

  /// Drops the current graph (a stop that reached its hold point when
  /// walking starts again).
  void dropCurrent() {
    final c = current;
    if (c == null) return;
    c.ctrl.ownContribution = 0;
    c.reset();
    current = null;
    _updateState();
  }

  /// ResetToInactive: the graphs' contributions 0, nothing queued, the
  /// state inactive; a held stop stays current (the next start drops it
  /// first, a frame before the start plays).
  void resetToInactive() {
    for (final g in graphs.values) {
      g.ctrl.ownContribution = 0;
    }
    queue.clear();
    next = null;
    crossfading = false;
    left = 0;
    state = bgmInactive;
  }

  /// Every graph out, nothing queued.
  void reset() {
    for (final g in graphs.values) {
      g.ctrl.ownContribution = 0;
      g.ctrl.priority = graphPriority;
      g.reset();
    }
    queue.clear();
    current = next = null;
    crossfading = false;
    left = 0;
    state = bgmInactive;
  }

  void _updateState() {
    final c = current, n = next;
    if (c != null && c.flags & 6 != 0 && n != null) {
      state = n.kind * 2 - 1;
    } else if (c != null) {
      // A stop the walker set inactive stays so.
      if (c.kind != kindStop || state != bgmInactive) state = c.kind * 2;
    } else {
      state = bgmInactive;
    }
  }

  void snapWrite(SnapWriter w) {
    int k(BlendGraphInst? g) => g?.kind ?? 0;
    w
      ..ints([...graphs.keys])
      ..ints([for (final g in queue) g.kind])
      ..int_(k(current))
      ..int_(k(next))
      ..boolean(crossfading)
      ..f64(left)
      ..int_(state);
    for (final g in graphs.values) {
      g
        ..snapWriteControllers(w)
        ..snapWrite(w);
    }
  }

  void snapRead(SnapReader r) {
    final kinds = r.ints();
    final qk = r.ints(), ck = r.int_(), nk = r.int_();
    crossfading = r.boolean();
    left = r.f64();
    state = r.int_();
    graphs.clear();
    for (final kind in kinds) {
      final g = switch (kind) {
        kindStart => bgm.start,
        kindLoop => bgm.loop,
        _ => bgm.stop,
      }!;
      final c = r.ref<Controller>();
      final entries = r.list(r.ref<Controller>);
      graphs[kind] = BlendGraphInst(g, kind, c, param, entries: entries)
        ..snapRead(r);
    }
    queue
      ..clear()
      ..addAll([for (final k in qk) ?graphs[k]]);
    current = graphs[ck];
    next = graphs[nk];
  }
}
