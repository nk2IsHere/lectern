// A playing BlendGraph (BlendGraphInst) and the free walk's
// BlendGraphManager instance (BlendGraphManagerInst): one controller per
// graph under the manager's owner controller, one per entry under its graph,
// the entries' weights from the graph's parameter, their times mapped from
// one phase through their correspondence points, and the start → loop → stop
// hand-overs at matching ease windows. See formats/s2/walk-animator.md "The
// blend graph manager" and "A blend graph".
import 'package:mcsm_chore/mcsm_chore.dart' show Controller;
import 'package:mcsm_lua/mcsm_lua.dart' show f32;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'blend_graph_data.dart';

/// The graph kinds (PlaybackData's kind).
const kindStart = 1, kindLoop = 2, kindStop = 3;

/// The entry controllers' priorities: 100000 − index.
const _entryPriority = 100000;

class BlendGraphInst {
  BlendGraphInst(
    this.graph,
    this.kind,
    this.ctrl,
    this.param, {
    List<Controller>? entries,
  }) {
    if (entries != null) entryCtrls.addAll(entries);
    for (final (i, e) in graph.entries.indexed) {
      if (entries != null) break;
      entryCtrls.add(
        Controller(
            length: e.length,
            priority: _entryPriority - i,
            looping: graph.looping,
            manualTime: true,
            parent: ctrl,
          )
          ..ownContribution = 0
          ..play(),
      );
    }
    times = List.filled(graph.entries.length, 0);
    master = [...?graph.entries.firstOrNull?.points];
  }

  final BlendGraph graph;
  final int kind;
  final Controller ctrl;
  final entryCtrls = <Controller>[];

  /// The graph's parameter, read from the agent.
  final double Function(int? symbol) param;

  /// The entries' times (BlendEntryInst+0x20).
  late List<double> times;

  /// The master points: entry 0's, their times the weighted means.
  late List<CorrPoint> master;

  double p = 0, v = 0, phase = 0;

  /// 1 parameters read, 2 cross-fading, 4 held, 8 at a hold point,
  /// 0x10 steering, 0x20 the open window ends at a hold point,
  /// 0x40 transition.
  int flags = 0;

  /// The open ease-out window (its letter bit, 0 for none) and the phase's
  /// fraction through it.
  int window = 0;
  double windowFrac = 1;
  int _winStart = -1, _winEnd = -1;
  int _keySeg = -1, _cpSeg = -2;
  List<(double, int)> _w = const [], _prevW = const [];

  bool get _weightsChanged {
    if (_w.length != _prevW.length) return true;
    var sum = 0.0;
    for (var i = 0; i < _w.length; i++) {
      if (_w[i].$2 != _prevW[i].$2) return true;
      final d = _w[i].$1 - _prevW[i].$1;
      sum += d * d;
    }
    return sum > 1e-12;
  }

  /// UpdateParameters: undamped, the parameter is the target; the weights
  /// interpolate between the two keys around it (the end key alone past
  /// either end).
  void _parameters(double dt, double target) {
    if (graph.dampen && graph.damping.isNotEmpty) {
      final k = graph.damping.first, den = (1 + k * dt) * (1 + k * dt);
      if (den > 0) {
        v = f32((v - k * k * dt * (p - target)) / den);
        p = f32(p + v * dt);
      }
    } else {
      v = f32(target - p);
      p = target;
    }
    final keys = graph.keys;
    if (keys.isEmpty) return;
    var seg = 0;
    for (var j = 1; j < keys.length; j++) {
      if (keys[j].$1 <= p) seg = j;
    }
    if (keys.length == 1 || p < keys[0].$1 || seg == keys.length - 1) {
      _w = [(1.0, keys[seg].$2)];
    } else {
      final f = (p - keys[seg].$1) / (keys[seg + 1].$1 - keys[seg].$1);
      if (!f.isFinite || f.abs() >= 1e30) return;
      final c = f32(f.clamp(0.0, 1.0));
      _w = [(f32(1 - c), keys[seg].$2), (c, keys[seg + 1].$2)];
    }
    _keySeg = seg;
  }

  void _readParameters(double dt) =>
      _parameters(dt, graph.parameter == null ? 0 : param(graph.parameter));

  /// Advance: the weights onto the entry controllers (and, when they
  /// changed, the phase and master times from them), then the phase by
  /// [dt], wrapped or held, mapped to the entries' times.
  bool _advance(double dt, {required bool wrap, bool setOnly = false}) {
    if (!setOnly && flags & 8 != 0) dt = 0;
    if (_weightsChanged) {
      for (final c in entryCtrls) {
        c.ownContribution = 0;
      }
      for (final (w, i) in _w) {
        if (i >= 0 && i < entryCtrls.length) entryCtrls[i].ownContribution = w;
      }
      if (!setOnly) {
        var s = 0.0;
        for (var e = 0; e < times.length; e++) {
          s += entryCtrls[e].ownContribution * times[e];
        }
        phase = f32(s);
      }
      for (var k = 0; k < master.length; k++) {
        var s = 0.0;
        for (var e = 0; e < times.length; e++) {
          final pts = graph.entries[e].points;
          if (k < pts.length) s += entryCtrls[e].ownContribution * pts[k].time;
        }
        master[k] = master[k].withTime(f32(s));
      }
      _prevW = _w;
    }
    if (setOnly) {
      _entryTimes(phase);
      return false;
    }
    var np = f32(phase + dt);
    var ended = false;
    if (flags & 8 != 0) {
      ended = true;
    } else if (master.isNotEmpty) {
      final l = master.last.time;
      if (np > l && l >= 0) {
        ended = true;
        np = wrap && l > 0 ? f32(np - (np / l).truncate() * l) : l;
      } else {
        for (var k = 0; k + 1 < master.length; k++) {
          if (master[k].time <= np && np <= master[k + 1].time) {
            if (master[k].flags & 8 != 0) {
              flags |= 8;
              np = master[k].time;
              ended = true;
            }
            break;
          }
        }
      }
    }
    _entryTimes(np);
    phase = np;
    return ended && !wrap;
  }

  /// SetEntryTimes: each entry's time is the phase's place in its master
  /// segment, mapped into the same segment of the entry's own points.
  void _entryTimes(double np) {
    final n = master.length;
    if (n == 0) return;
    var k = -1;
    if (np > master.last.time) {
      k = n;
    } else if (np >= master.first.time) {
      for (var j = 0; j + 1 < n; j++) {
        if (master[j].time <= np && np <= master[j + 1].time) {
          k = j;
          break;
        }
      }
      if (k < 0) k = n - 1;
    }
    for (var e = 0; e < times.length; e++) {
      final pts = graph.entries[e].points;
      if (pts.isEmpty) continue;
      double t;
      if (k == n) {
        t = pts.last.time;
      } else if (k < 0) {
        final m0 = master.first.time;
        t = m0 != 0 && np >= 0 ? f32(np / m0 * pts.first.time) : 0;
      } else if (k + 1 >= n || k + 1 >= pts.length) {
        t = pts[k.clamp(0, pts.length - 1)].time;
      } else {
        final span = master[k + 1].time - master[k].time;
        final f = span == 0 ? 0.0 : f32((np - master[k].time) / span);
        t = f32(pts[k].time + f * (pts[k + 1].time - pts[k].time));
      }
      if (!graph.looping && t > graph.entries[e].length) {
        t = graph.entries[e].length;
      }
      times[e] = t;
    }
    if (k >= 0 && k < n) {
      _openWindow(k, np);
      if (k != _cpSeg) {
        final cp = master[k];
        if (cp.steering & 1 != 0) flags |= 0x10;
        if (cp.steering & 2 != 0) flags &= ~0x10;
        if (cp.transition & 1 != 0) {
          flags |= 0x40;
        } else if (cp.steering & 2 != 0) {
          flags &= ~0x40;
        }
      }
    }
    _cpSeg = k;
  }

  /// OpenWindowUpdate: walking back from point [k], the most recent
  /// ease-out window opened and not yet closed.
  void _openWindow(int k, double np) {
    final n = master.length, l = master.last.time;
    double unwrap(double t, double from) => t < from ? t + l : t;
    // Cross-fading, the open window stays and only its fraction moves, so
    // the incoming graph's pinned phase follows it.
    if (flags & 6 != 0) {
      if (window == 0 || _winStart < 0) return;
      final ts = master[_winStart].time;
      final te = unwrap(master[_winEnd].time, ts);
      windowFrac = te == ts ? 1 : (unwrap(np, ts) - ts) / (te - ts);
      return;
    }
    var closed = 0, win = 0, start = -1;
    for (var s = 0; s < n; s++) {
      final j = (k - s) % n;
      final cp = master[j];
      closed |= cp.easeOutEnd;
      final open = cp.easeOutStart & ~closed;
      if (open != 0) {
        win = open & -open;
        start = j;
        break;
      }
    }
    if (win == 0) {
      window = 0;
      windowFrac = 1;
      return;
    }
    final ts = master[start].time;
    final p = unwrap(np, ts);
    if (win != window || start != _winStart) {
      var end = start;
      for (var s = 1; s <= n; s++) {
        final j = (start + s) % n;
        if (master[j].easeOutEnd & win != 0) {
          end = j;
          break;
        }
      }
      _winStart = start;
      _winEnd = end;
      window = win;
      flags = master[end].flags & 8 != 0 ? flags | 0x20 : flags & ~0x20;
      final te = unwrap(master[end].time, ts);
      windowFrac = te == ts ? 1 : ((p - ts) / (te - ts)).clamp(0.0, 1.0);
    } else {
      final te = unwrap(master[_winEnd].time, ts);
      windowFrac = te == ts ? 1 : (p - ts) / (te - ts);
    }
  }

  /// Whether a master point eases in through window [win].
  bool easesIn(int win) => master.any((c) => c.easeInStart & win != 0);

  /// SetPhaseFromWindow: the phase at [frac] through this graph's ease-in
  /// window [win], held at a hold point on the way.
  void phaseFromWindow(int win, double frac) {
    final n = master.length;
    final j = master.indexWhere((c) => c.easeInStart & win != 0);
    if (j < 0) return;
    var end = j;
    for (var s = 1; s <= n; s++) {
      if (master[(j + s) % n].easeInEnd & win != 0) {
        end = (j + s) % n;
        break;
      }
    }
    if (flags & 1 == 0) {
      _readParameters(0);
      flags |= 1;
    }
    if (flags & 8 == 0) {
      final l = master.last.time, tj = master[j].time;
      var te = master[end].time;
      if (end < j) te += l;
      var ph = f32(tj + (te - tj) * frac);
      for (final c in master) {
        if (c.flags & 8 != 0 && c.time > tj && c.time <= ph) {
          flags |= 8;
          ph = c.time;
          break;
        }
      }
      if (ph > l) ph = f32(ph - l);
      phase = ph;
    }
    _advance(0, wrap: graph.looping, setOnly: true);
    window = win;
  }

  /// The graph's update: true when a looping graph wrapped or a
  /// non-looping one reached its end or a hold point.
  bool update(double dt) {
    dt = graph.timeScale > 0 ? f32(dt * graph.timeScale) : dt;
    if (graph.looping) {
      _readParameters(dt);
      final old = phase;
      _advance(dt, wrap: true);
      applyTimes();
      return old >= phase;
    }
    if (flags & 1 == 0) {
      _readParameters(dt);
      flags |= 1;
    }
    final ended = _advance(dt, wrap: false);
    applyTimes();
    return ended;
  }

  /// ApplyTimes: the entries' controllers take their times (wrapped by the
  /// clip's length).
  void applyTimes() {
    for (var e = 0; e < times.length; e++) {
      var t = times[e];
      final len = graph.entries[e].length;
      if (len > 0 && t > len + 1e-6) t = f32(t - (t / len).truncate() * len);
      entryCtrls[e].time = t;
    }
  }

  /// Reset: parameters, weights, flags and times to zero.
  void reset() {
    p = v = phase = 0;
    _w = const [];
    _prevW = const [];
    _keySeg = -1;
    _cpSeg = -2;
    flags = 0;
    window = 0;
    windowFrac = 1;
    _winStart = _winEnd = -1;
    for (var e = 0; e < times.length; e++) {
      times[e] = 0;
      entryCtrls[e]
        ..ownContribution = 0
        ..time = 0;
    }
  }

  /// The controllers, written before the state ([BlendGraphManagerInst]
  /// makes the instance from them on a restore).
  void snapWriteControllers(SnapWriter w) => w
    ..ref(ctrl)
    ..list(entryCtrls, w.ref);

  void snapWrite(SnapWriter w) {
    w
      ..f64(p)
      ..f64(v)
      ..f64(phase)
      ..int_(flags)
      ..int_(window)
      ..f64(windowFrac)
      ..int_(_winStart)
      ..int_(_winEnd)
      ..int_(_keySeg)
      ..int_(_cpSeg)
      ..list(times, w.f64)
      ..list(master, (c) => w.f64(c.time));
    void weights(List<(double, int)> l) => w.list(l, (e) {
      w
        ..f64(e.$1)
        ..int_(e.$2);
    });
    weights(_w);
    weights(_prevW);
  }

  void snapRead(SnapReader r) {
    p = r.f64();
    v = r.f64();
    phase = r.f64();
    flags = r.int_();
    window = r.int_();
    windowFrac = r.f64();
    _winStart = r.int_();
    _winEnd = r.int_();
    _keySeg = r.int_();
    _cpSeg = r.int_();
    times = r.list(r.f64);
    final mt = r.list(r.f64);
    for (var k = 0; k < master.length && k < mt.length; k++) {
      master[k] = master[k].withTime(mt[k]);
    }
    List<(double, int)> weights() => r.list(() => (r.f64(), r.int_()));
    _w = weights();
    _prevW = weights();
  }
}
