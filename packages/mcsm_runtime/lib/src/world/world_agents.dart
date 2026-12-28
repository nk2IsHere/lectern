// Each agent's entries in the world, one record per lower-cased name.
part of 'world.dart';

/// An agent's poses, runtime attachment and Mover state, with what the last
/// delta sent of them. The world keeps the record of a name for its life,
/// also while the agent has none of them.
final class _WorldAgent {
  _WorldAgent(this.key);

  /// The lower-cased agent name.
  final String key;

  /// The last pose and absolute pose, null for none.
  Map<String, JointValue>? pose, absolute;

  /// In [AgentWorld._posed].
  bool posed = false;

  /// The runtime attachment while [located], which [AgentWorld._location]
  /// lists.
  LocationInfo? location;
  bool located = false;

  /// The Mover's own state, as [AgentWorld._movers] holds it, and the state
  /// that the Mover writes in place.
  _MoverState? mover, keptMover;

  /// The weight and the place of the last frame's Mover value, which tell a
  /// fade in from a fade out. Only the mod Original Game Fixes keeps them.
  double moverWeight = 0;
  final Vector3 moverPlace = Vector3.zero();

  /// The values the last delta sent, null when it sent none, and the
  /// serials of their first sends, which give the order of removals.
  Map<String, JointValue>? sentPose, sentAbsolute;
  LocationInfo? sentLocation;
  bool locationSent = false;
  int sentPoseAt = 0, sentAbsoluteAt = 0, sentLocationAt = 0;
}

extension _WorldAgents on AgentWorld {
  /// The record of [agent], made on the first ask.
  _WorldAgent _rec(String agent) => _byExact[agent] ?? _newRec(agent);

  // alloc-cold: once per spelling of a name
  _WorldAgent _newRec(String agent) =>
      _byExact[agent] = _recLower(lowerName(agent));

  /// The record of the lower-cased name [key].
  _WorldAgent _recLower(String key) => _byLower[key] ?? _newRecLower(key);

  // alloc-cold: once per name
  _WorldAgent _newRecLower(String key) => _byLower[key] = _WorldAgent(key);

  void _setPose(_WorldAgent r, Map<String, JointValue>? v) {
    final had = r.pose;
    if ((had == null) != (v == null)) _poseCount += v == null ? -1 : 1;
    r.pose = v;
    _posedNow(r);
    if (!identical(had, v)) onPose?.call(r.key, v);
  }

  void _setAbsolute(_WorldAgent r, Map<String, JointValue>? v) {
    if ((r.absolute == null) != (v == null)) {
      _absoluteCount += v == null ? -1 : 1;
    }
    r.absolute = v;
    _posedNow(r);
  }

  /// [r] in [AgentWorld._posed] while it has a pose of either kind. A record
  /// that comes back goes last.
  void _posedNow(_WorldAgent r) {
    final now = r.pose != null || r.absolute != null;
    if (now == r.posed) return;
    r.posed = now;
    now ? _posed[r.key] = r : _posed.remove(r.key);
  }

  void _setLocation(_WorldAgent r, LocationInfo? li) {
    r
      ..location = li
      ..located = true;
    _location[r.key] = r;
    onLocation?.call(r.key);
  }

  void _dropLocation(_WorldAgent r) {
    if (!r.located) return;
    r
      ..location = null
      ..located = false;
    _location.remove(r.key);
    onLocation?.call(r.key);
  }

  void _setMover(_WorldAgent r, _MoverState? m) {
    r.mover = m;
    m == null ? _movers.remove(r.key) : _movers[r.key] = m;
  }

  /// Each pose of one kind that differs from the one last sent, in the
  /// order of [AgentWorld._posed], then each sent one that is gone, in the
  /// order of their first sends.
  void _posesTo(
    bool absolute,
    void Function(String, Map<String, JointValue>?, bool) onPose,
  ) {
    _posed.forEach((_, r) {
      final v = absolute ? r.absolute : r.pose;
      if (v == null) return;
      final sent = absolute ? r.sentAbsolute : r.sentPose;
      if (identical(sent, v)) return;
      onPose(r.key, v, absolute);
      if (absolute) {
        if (sent == null) {
          r.sentAbsoluteAt = _sentSerial++;
          _sentAbsoluteCount++;
        }
        r.sentAbsolute = v;
      } else {
        if (sent == null) {
          r.sentPoseAt = _sentSerial++;
          _sentPoseCount++;
        }
        r.sentPose = v;
      }
    });
    final count = absolute ? _absoluteCount : _poseCount;
    if ((absolute ? _sentAbsoluteCount : _sentPoseCount) == count) return;
    for (final r in _gone(absolute ? 1 : 0)) {
      onPose(r.key, null, absolute);
      if (absolute) {
        r.sentAbsolute = null;
        _sentAbsoluteCount--;
      } else {
        r.sentPose = null;
        _sentPoseCount--;
      }
    }
  }

  // alloc-cold: a world whose deltas carry poses as maps, without a pose store
  /// [_posesTo]'s changes as a map, null for a pose that is gone.
  Map<String, Map<String, JointValue>?> _posesDiff(bool absolute) {
    final out = <String, Map<String, JointValue>?>{};
    _posesTo(absolute, (k, v, _) => out[k] = v);
    return out;
  }

  // alloc-cold: a frame that drops a sent entry
  /// The records whose sent pose (kind 0), absolute pose (1) or attachment
  /// (2) is gone, in the order of their first sends.
  List<_WorldAgent> _gone(int kind) {
    final out = <_WorldAgent>[
      for (final r in _byLower.values)
        if (switch (kind) {
          0 => r.sentPose != null && r.pose == null,
          1 => r.sentAbsolute != null && r.absolute == null,
          _ => r.locationSent && !r.located,
        })
          r,
    ];
    int at(_WorldAgent r) => switch (kind) {
      0 => r.sentPoseAt,
      1 => r.sentAbsoluteAt,
      _ => r.sentLocationAt,
    };
    return out..sort((a, b) => at(a).compareTo(at(b)));
  }

  /// Forgets what the deltas sent: the next delta sends everything.
  void _unsend() {
    for (final r in _byLower.values) {
      r
        ..sentPose = null
        ..sentAbsolute = null
        ..sentLocation = null
        ..locationSent = false;
    }
    _sentPoseCount = _sentAbsoluteCount = _sentLocationCount = 0;
  }
}
