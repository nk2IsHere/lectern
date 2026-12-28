import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:prismarine_kept/prismarine_kept.dart';

/// Finds the frames in which the engine switches something of a character.
/// Such a switch is a chore that starts or ends, a clip or a place that counts
/// or no longer counts from one frame to the next, or a place with a stepped
/// key. A hit is left out as it is meant to be abrupt. So is a pose that the
/// game holds for less than [hold], which would blur.
final class PoseSwitches {
  PoseSwitches(this._engine);

  final ChoreEngine _engine;

  /// The least time in seconds that a pose or a place counts for.
  static const hold = 0.2;

  /// The chores that played in the last frame.
  final _before = KeptList<ChoreInst>();
  int _version = -1;
  double _dt = 0;
  String _agent = '';

  /// The chores that play hits, by the words of their file.
  static final _abrupt = RegExp(
    'knockback|struggle|qte|combat|damage|_hit|attack|punch|dodge',
    caseSensitive: false,
  );
  final _isAbrupt = Map<ChoreData, bool>.identity();

  /// Starts a frame that is [dt] seconds after the last one.
  // ignore: use_setters_to_change_properties
  void begin(double dt) => _dt = dt;

  /// Ends the frame.
  void end() {
    if (_engine.playingVersion == _version) return;
    _version = _engine.playingVersion;
    _before.clear();
    for (final c in _engine.playing) {
      _before.add(c);
    }
  }

  /// Whether the frame switches something of [agent], a scene's agent in lower
  /// case, that lasts.
  bool of(String agent) {
    _agent = agent;
    _short = false;
    var found = false;
    for (final c in _engine.playing) {
      final started = _engine.playingVersion != _version && !_played(c);
      if (started ? _drives(c) : _switches(c, 0)) {
        if (_short || _hits(c.data)) return false;
        found = true;
      }
    }
    if (_engine.playingVersion != _version) {
      for (var i = 0; i < _before.length; i++) {
        final c = _before[i];
        if (_plays(c) || !_drives(c)) continue;
        if (_hits(c.data)) return false;
        found = true;
      }
    }
    return found;
  }

  bool _played(ChoreInst c) {
    for (var i = 0; i < _before.length; i++) {
      if (identical(_before[i], c)) return true;
    }
    return false;
  }

  bool _plays(ChoreInst c) {
    for (final p in _engine.playing) {
      if (identical(p, c)) return true;
    }
    return false;
  }

  /// Whether [d] plays a hit or is shorter than [hold].
  bool _hits(ChoreData d) =>
      // alloc: once per chore
      _isAbrupt[d] ??= d.length < hold || _abrupt.hasMatch(d.name);

  bool _drives(ChoreInst c) {
    for (final a in c.agents) {
      if (lowerName(a.sceneAgent) == _agent) return true;
    }
    return false;
  }

  bool _switches(ChoreInst c, int depth) {
    final t = c.controller.time;
    for (final a in c.agents) {
      final mine = lowerName(a.sceneAgent) == _agent;
      for (final b in a.bindings) {
        if (b.nested case final n? when depth < _deepest) {
          final weight = b.resource.controls['contribution']?.floats;
          final counts = weight == null || weight.evalFloat(t) > 0.01;
          if (counts && _switches(n, depth + 1)) return true;
        }
        if (mine && _changes(b.resource, t)) return true;
      }
    }
    return false;
  }

  static const _deepest = 4;

  /// Whether a change that [of] found lasts for less than [hold] or ends
  /// something that did.
  bool _short = false;

  /// Whether [r] starts or stops to count in the frame that ends at [t], or
  /// has a stepped key of its place or its target place in it. The cycles of a
  /// walk have such keys too, but no joint leaps at them.
  bool _changes(ResourceData r, double t) {
    // An additive clip moves a face or a hand over the pose.
    if (r.flags & _additive != 0 ||
        r.kind != ResourceKind.animation &&
            r.kind != ResourceKind.chore &&
            r.kind != ResourceKind.blocking) {
      return false;
    }
    final weight = r.controls['contribution']?.floats;
    if (weight == null || weight.isEmpty) return false;
    final from = t - _dt * _reach;
    final now = weight.evalFloat(t), was = weight.evalFloat(from);
    if ((now - was).abs() > 0.5) {
      final other = weight.evalFloat(now > was ? t + hold : from - hold);
      if (other <= 0.5) _short = true;
      return true;
    }
    if (now <= 0.5) return false;
    final places = r.kind == ResourceKind.blocking
        ? r.controls['absoluteNode']?.values
        : r.targetedBlocking?.values;
    if (places == null || places.isEmpty) return false;
    final k = places.indexAt(from), next = places.indexAt(t);
    if (k < 0 || next == k || places.tangentAt(k) != 1) return false;
    if (r.kind != ResourceKind.blocking) return true;
    final until = next + 1 < places.length ? places.timeAt(next + 1) : null;
    if (k > 0 && from - places.timeAt(k) < hold ||
        until != null && until - t < hold && places.tangentAt(next) == 1) {
      _short = true;
    }
    return true;
  }

  /// The resource's flag for an additive clip.
  static const _additive = 1;

  /// The part of the last frame that counts as this one, for a time that is
  /// rounded.
  static const _reach = 1.2;
}
