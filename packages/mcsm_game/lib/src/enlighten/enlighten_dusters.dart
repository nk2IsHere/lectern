// The session's side of the GPU duster pass (formats/s2/enlighten.md "The
// duster pass"): which gathered point and spot lights the exe would run the
// pass for, and the read-back visibility handed to the solver three frames
// after the pass, as the oracle's update picked it up. The renderer runs the
// pass (packages/mcsm_enlighten/shaders) on its own shadow maps and reports
// back through [EnlightenDusters.dispatched] and [EnlightenDusters.deliver].
import 'dart:typed_data';

import 'package:mcsm_enlighten/mcsm_enlighten.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import '../lua/objects.dart' show symbolOfLua;
import '../scenes/scenes.dart';
import '../session/session.dart';
import '../util/math3d.dart' show Quat, Vec;

final _type = symbolOfLua('EnvLight - Type');
final _radius = symbolOfLua('EnvLight - Radius');
final _outer = symbolOfLua('EnvLight - Spot Angle Outer');
final _enabled = symbolOfLua('EnvLight - Enabled');
final _enabledGroup = symbolOfLua('EnvLight - Enabled Group');
final _lod = symbolOfLua('EnvLight - LOD Active');
final _mobility = symbolOfLua('EnvLight - Mobility');
final _nearClip = symbolOfLua('EnvLight - Shadow Near Clip');
final _depthBias = symbolOfLua('EnvLight - Shadow Depth Bias');

/// Updates from a pass's dispatch to the one that first uses its result.
const dusterLatency = 3;

class EnlightenDusters {
  /// Each point or spot light's re-arming state at the last update: its
  /// radius, outer spot angle, shadow near clip and depth bias, enable and
  /// visible bits, LOD and mobility, whose setters re-arm the pass, and a
  /// Moveable light's world frame.
  final _key = <String, String>{};

  /// Lights whose pass is due (first gathered, or re-armed since).
  final _armed = <String>{};

  /// Lights seen in the gather at least once (the exe's per-light objects).
  final _known = <String>{};

  /// The visibility in use per light and system.
  final _dust = <String, Map<int, Uint8List>>{};

  /// Results waiting for their update: (update, light, system, words).
  final _pending = <(int, String, int, Uint8List)>[];

  /// The update count, advanced by [update].
  int frame = 0;

  /// The lights committed this update, in the solver's light order.
  final committed = <GameAgent>[];

  /// The committed lights whose pass is due this update, with their light
  /// index: the renderer dispatches each that has a shadow-map layer, then
  /// calls [dispatched]; one without a layer stays due.
  Iterable<(int, GameAgent)> get requests sync* {
    for (var j = 0; j < committed.length; j++) {
      if (_armed.contains(committed[j].name)) yield (j, committed[j]);
    }
  }

  /// Whether [light]'s pass is due.
  bool isDue(String light) => _armed.contains(light);

  /// Whether any committed light's pass is due.
  bool get anyDue {
    for (var j = 0; j < committed.length; j++) {
      if (_armed.contains(committed[j].name)) return true;
    }
    return false;
  }

  /// The renderer recorded [light]'s pass this update.
  void dispatched(GameAgent light) => _armed.remove(light.name);

  /// [dispatched] and [deliver] by the light's name, as the renderer's
  /// isolate reports a pass back once its words are read.
  void deliverNamed(String light, int system, Uint8List words, int at) {
    _armed.remove(light);
    _pending.add((at + dusterLatency, light, system, words));
  }

  /// [light]'s visibility words in [system] from the pass dispatched at
  /// update [at]; they light the solve from update [at] + [dusterLatency].
  void deliver(
    GameAgent light,
    int system,
    Uint8List words, {
    required int at,
  }) => _pending.add((at + dusterLatency, light.name, system, words));

  /// Before the gather: re-arms lights whose arming state changed.
  void watch(GameSession s, GameScene scene) {
    for (final a in scene.agents) {
      if (!a.alive) continue;
      final p = s.propsOf(a);
      final version = p.deepVersion;
      final had = _watched[a];
      if (had != null && had.holds(a, p, version)) {
        if (had.light) _rearm(a.name, had.key);
        continue;
      }
      final t = switch (p.get(_type)?.value) {
        {'mVal': final num n} => n.toInt(),
        final num n => n.toInt(),
        _ => null,
      };
      final w = had ?? (_watched[a] = _Watched());
      w
        ..props = p
        ..version = version
        ..light = t != null && t <= 1; // point 0, spot 1
      if (!w.light) continue;
      final mobility = p.get(_mobility)?.value;
      final world = switch (mobility) {
        {'mVal': 2} || 2 => a.world,
        _ => null,
      };
      w
        ..hidden = a.hidden
        ..world = world;
      // The key's parts, the same objects as the last key's giving its text
      // again (values are not changed in place).
      final parts = w.parts;
      final same =
          _keep(parts, 0, world) &
              _keep(parts, 1, p.get(_radius)?.value) &
              _keep(parts, 2, p.get(_outer)?.value) &
              _keep(parts, 3, p.get(_nearClip)?.value) &
              _keep(parts, 4, p.get(_depthBias)?.value) &
              _keep(parts, 5, p.get(_enabled)?.value) &
              _keep(parts, 6, p.get(_enabledGroup)?.value) &
              _keep(parts, 7, a.hidden) &
              _keep(parts, 8, p.get(_lod)?.value) &
              _keep(parts, 9, mobility);
      if (!same || w.key.isEmpty) {
        w.key = [
          // A Moveable light's frame: the exe's frame update re-arms the pass
          // (formats/s2/enlighten.md "The duster pass").
          ?world,
          for (var i = 1; i < parts.length; i++) parts[i],
        ].toString();
      }
      _rearm(a.name, w.key);
    }
  }

  /// Sets [parts]`[i]` to [v]. Returns whether it held [v] already.
  static bool _keep(List<Object?> parts, int i, Object? v) {
    final had = parts[i];
    parts[i] = v;
    return identical(had, v);
  }

  /// Arms [light] when its key differs from the last one watched.
  void _rearm(String light, String key) {
    final last = _key[light];
    if (last != null && last != key) _armed.add(light);
    _key[light] = key;
  }

  /// What [watch] read last of each agent, kept while its properties, its
  /// hidden flag and a Moveable light's frame hold.
  final _watched = Map<GameAgent, _Watched>.identity();

  /// After the gather and commit: arms first-gathered lights, takes the
  /// results whose update has come and hands every committed light's
  /// visibility to [solver] (it keeps none across a light list change).
  void update(EnlightenScene solver) {
    for (final a in committed) {
      if (_known.add(a.name)) _armed.add(a.name);
    }
    _pending.removeWhere((r) {
      if (r.$1 > frame) return false;
      (_dust[r.$2] ??= {})[r.$3] = r.$4;
      return true;
    });
    for (var j = 0; j < committed.length; j++) {
      final d = _dust[committed[j].name];
      if (d == null) continue;
      for (final MapEntry(key: i, value: w) in d.entries) {
        solver.setDust(j, i, w);
      }
    }
    frame++;
  }

  void snapWrite(SnapWriter w) {
    w
      ..int_(frame)
      ..int_(_key.length);
    for (final MapEntry(:key, :value) in _key.entries) {
      w
        ..str(key)
        ..str(value);
    }
    w.int_(_armed.length);
    _armed.forEach(w.str);
    w.int_(_known.length);
    _known.forEach(w.str);
    w.int_(_dust.length);
    for (final MapEntry(:key, :value) in _dust.entries) {
      w
        ..str(key)
        ..int_(value.length);
      for (final MapEntry(key: i, value: b) in value.entries) {
        w
          ..int_(i)
          ..bytes(b);
      }
    }
    w.int_(_pending.length);
    for (final (f, a, i, b) in _pending) {
      w
        ..int_(f)
        ..str(a)
        ..int_(i)
        ..bytes(b);
    }
  }

  void snapRead(SnapReader r) {
    _watched.clear();
    frame = r.int_();
    _key.clear();
    for (var n = r.int_(); n > 0; n--) {
      _key[r.str()] = r.str();
    }
    _armed
      ..clear()
      ..addAll([for (var n = r.int_(); n > 0; n--) r.str()]);
    _known
      ..clear()
      ..addAll([for (var n = r.int_(); n > 0; n--) r.str()]);
    _dust.clear();
    for (var n = r.int_(); n > 0; n--) {
      final a = r.str();
      _dust[a] = {for (var m = r.int_(); m > 0; m--) r.int_(): r.bytes()};
    }
    _pending
      ..clear()
      ..addAll([
        for (var n = r.int_(); n > 0; n--)
          (r.int_(), r.str(), r.int_(), r.bytes()),
      ]);
  }
}

/// An agent's reads of [EnlightenDusters.watch]: its property set and that
/// set's deep version, whether it is a point or spot light and, for a
/// light, its hidden flag and a Moveable light's frame.
final class _Watched {
  Object? props;
  int version = -1;
  bool light = false;
  bool hidden = false;
  (Vec, Quat)? world;
  String key = '';

  /// The parts that [key] was made of.
  final parts = List<Object?>.filled(10, null);

  /// Whether [a]'s reads give the key of the last watch again.
  bool holds(GameAgent a, Object p, int v) =>
      identical(props, p) &&
      version == v &&
      (!light ||
          (hidden == a.hidden && (world == null || identical(world, a.world))));
}
