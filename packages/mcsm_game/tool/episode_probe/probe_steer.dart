part of 'probe_run.dart';

/// The registry for a snapshot of plain values (the walk boxes' flags).
final _noCodecs = SnapRegistry();

/// The player agent's name, or an empty string.
const _playerName =
    'local j = Game_GetPlayer() return j and AgentGetName(j) or ""';

extension _ProbeSteer on ProbeRun {
  /// Holds the walk keys toward [where] (a Lua expression for a world
  /// position, or nil) along the walk boxes, as a person follows a
  /// corridor round its bends. False when there is nowhere to go or Jesse
  /// is within [reach] metres.
  bool _personSteer(String where, {required double reach}) {
    final r = lua(
      'local w = $where local p = Game_GetPlayer() '
      'if not w or not p then return "" end '
      'local pp = AgentGetWorldPos(p) '
      'if VectorLength(Vector(w.x - pp.x, 0, w.z - pp.z)) < $reach then return "" end '
      'return string.format("%.3f,%.3f,%.3f", w.x, w.y, w.z)',
    );
    final v = r.isEmpty ? '' : '${r.first}';
    if (v.isEmpty) return false;
    final w = v.split(',').map(double.parse).toList();
    final goal = Vec(w[0], w[1], w[2]);
    final next = _pathAhead(goal) ?? goal;
    return _personSteerAt(
      'Vector(${next.x.toStringAsFixed(3)}, ${next.y.toStringAsFixed(3)}, '
      '${next.z.toStringAsFixed(3)})',
    );
  }

  /// The point a metre along the walk boxes' path from Jesse to [goal], or
  /// null when the boxes give no path. The search marks the boxes' tris.
  /// Their flags are put back after it, since a replay of the route does
  /// not search and must find the same flags.
  Vec? _pathAhead(Vec goal) {
    final r = lua(_playerName);
    final j = r.isEmpty ? null : s.lua.toAgent(r.first);
    final wb = j == null ? null : s.walkBoxesOf(j);
    if (j == null || wb == null) return null;
    final w = SnapWriter(_noCodecs);
    wb.snapWrite(w);
    final flags = w.takeBytes();
    final path = wb.path(j.world.$1, goal, r: 0.3);
    wb.snapRead(SnapReader(_noCodecs, flags));
    if (path == null) return null;
    final gx = path.end.x - goal.x, gz = path.end.z - goal.z;
    person
      ..pathLeft = path.length
      ..pathGap = math.sqrt(gx * gx + gz * gz)
      ..pathDrop = (path.end.y - goal.y).abs();
    if (path.length < 0.1) return null;
    return path.sample(math.min(1.0, path.length));
  }

  /// The name of the walk boxes Jesse is on, or null.
  String? _personBoxes() {
    final r = lua(_playerName);
    final j = r.isEmpty ? null : s.lua.toAgent(r.first);
    return j == null ? null : s.walkBoxesOf(j)?.name;
  }

  /// Holds the walk keys whose screen direction a step from Jesse toward
  /// [where] takes: W up the screen, S down, A left, D right, two at once
  /// on a diagonal. False when there is nowhere to go.
  bool _personSteerAt(String where) {
    final p = person;
    final r = lua(
      'local w = $where '
      'local p = Game_GetPlayer() local cam = SceneGetCamera(Game_GetScene()) '
      'if not w or not p or not cam then return "" end '
      'local pp = AgentGetWorldPos(p) '
      'local d = Vector(w.x - pp.x, 0, w.z - pp.z) '
      'local l = VectorLength(d) if l < 0.01 then return "" end '
      'local q = Vector(pp.x + d.x * 0.6 / l, pp.y, pp.z + d.z * 0.6 / l) '
      'local a = CameraGetScreenPosFromWorldPos(cam, pp) '
      'local b = CameraGetScreenPosFromWorldPos(cam, q) '
      'if not a or not b then return "" end '
      'return string.format("%.5f,%.5f,%.3f,%.3f", b.x - a.x, b.y - a.y, pp.x, pp.z)',
    );
    final v = r.isEmpty ? '' : '${r.first}';
    if (v.isEmpty) return false;
    final d = v.split(',').map(double.parse).toList();
    final len = d[0] * d[0] + d[1] * d[1];
    if (len <= 0) return false;
    // Held against a wall corner (no 15 cm of headway in 0.6 s), the keys
    // turn 45 degrees each way in turn, then 90, as a person works along
    // the wall.
    final from = p.steerFrom;
    final dx = from == null ? 0.0 : d[2] - from.$1;
    final dz = from == null ? 0.0 : d[3] - from.$2;
    if (from == null || p.walkKeys.isEmpty || dx * dx + dz * dz > 0.0225) {
      p
        ..steerFrom = (d[2], d[3])
        ..steerMoved = t
        ..wiggle = 0;
    } else if (t - p.steerMoved > 0.6) {
      p
        ..steerMoved = t
        ..wiggle += 1;
    }
    final turn = const [0, 1, -1, 2, -2][p.wiggle % 5] * math.pi / 4;
    final sx = d[0] * math.cos(turn) - d[1] * math.sin(turn);
    final sy = d[0] * math.sin(turn) + d[1] * math.cos(turn);
    final n = 0.38 * math.sqrt(len);
    final want = {
      if (sy < -n) 0x57,
      if (sy > n) 0x53,
      if (sx < -n) 0x41,
      if (sx > n) 0x44,
    };
    for (final k in [...p.walkKeys]) {
      if (!want.contains(k)) {
        p.walkKeys.remove(k);
        s.controls.keysDown.remove(k);
        s.post(InputEvent(k, 1));
      }
    }
    for (final k in want) {
      if (p.walkKeys.add(k)) {
        s.controls.keysDown.add(k);
        s.post(InputEvent(k, 0));
      }
    }
    return true;
  }

  void _personStopWalk() {
    _personReleaseWalkKeys();
    person.walkTo = null;
  }

  void _personReleaseWalkKeys() {
    final p = person;
    for (final k in p.walkKeys) {
      s.controls.keysDown.remove(k);
      s.post(InputEvent(k, 1));
    }
    p.walkKeys.clear();
  }
}
