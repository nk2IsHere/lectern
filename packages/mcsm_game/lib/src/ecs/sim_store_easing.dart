part of 'sim_store.dart';

/// The state of the option Smooth Transitions in a session.
final class _Easing {
  _Easing(GameSession game) : switches = PoseSwitches(game.runtime.engine);

  final easer = PoseEaser();
  final PoseSwitches switches;

  /// The agent whose switches [switched] asks for, in lower case.
  String agent = '';
  late final bool Function() switched = _switched;
  bool _switched() => switches.of(agent);

  /// The session's time, the shown camera and its place in the last frame.
  double time = 0;
  String camera = '';
  final at = Vector3.zero(), step = Vector3.zero(), ahead = Vector3.zero();
  final world = Matrix4.zero();

  /// The frames until a pose can be eased after a cut.
  int cut = _afterCut;
  static const _afterCut = 2;

  /// The time in the session until which nothing is eased after a fight or a
  /// prompt.
  double acts = 0;
  static const _afterAct = 1.0;

  /// The agents of the prompts among the live agents of the version [live].
  final prompts = KeptList<GameAgent>();
  int live = -1;

  /// A camera that leaves its motion by more than this in metres or turns by
  /// more than 6 degrees in a frame cuts.
  static const _jump = 0.25;
  static final double _turn = math.cos(6 * math.pi / 180);
}

/// Eases the poses that the game changes in one frame without a cut
/// ([PoseEaser]). Only the frame's own copy of a pose changes. The session
/// keeps the pose that the game has.
extension _EasedPoses on SimStore {
  void _easePoses(FrameWriter w, SimTables t, int hw) {
    final e = _easing!, now = game.runtime.time;
    final dt = now - e.time;
    // A paused game shows its last frame again.
    if (dt <= 0 && !_full) return;
    // A held frame does not show. The next one goes on from the last that did,
    // as between two exchanges of a dialog.
    if (!game.render.drawn && !_full) return;
    e.time = now;
    if (_full || _cuts(e)) e.cut = _Easing._afterCut;
    if (_actsNow(e)) e.acts = now + _Easing._afterAct;
    final still = e.cut > 0 || now < e.acts;
    e
      ..easer.begin(dt, cut: still)
      ..switches.begin(dt);
    if (e.cut > 0) e.cut--;
    final p = t.pose, drawn = game.drawnAgents;
    for (var id = 1; id < hw; id++) {
      if (!w.isAlive(id) || p.skeleton(id) < 0) continue;
      final name = _nameOf[id]!, agent = _agentOf[id]!;
      if (agent.hidden || !(drawn?.skeletonDrawnLast(agent.name) ?? true)) {
        continue;
      }
      final pose = game.runtime.world.pose(name);
      if (pose is! PoseView) continue;
      final skeleton = pose.skeleton;
      if (skeleton == null) continue;
      e.agent = name;
      if (e.easer.ease(
        id,
        agent,
        skeleton,
        pose.data,
        pose.offset,
        agent.localTransform,
        e.switched,
      )) {
        p.writeJoints(id, e.easer.out);
      } else if (e.easer.ended) {
        // The session's own pose follows the last eased one.
        final flat = _flatOf(pose.length);
        for (var k = 0; k < flat.length; k++) {
          flat[k] = pose.data[pose.offset + k];
        }
        p.writeJoints(id, flat);
      }
    }
    e.switches.end();
  }

  /// Whether the player fights or answers a prompt. The hits are meant to be
  /// abrupt.
  bool _actsNow(_Easing e) {
    if (e.live != game.scenes.liveVersion) _findPrompts(e);
    if (game.scenes.scene('ui_combat')?.active ?? false) return true;
    for (var i = 0; i < e.prompts.length; i++) {
      final a = e.prompts[i];
      if (a.alive && !a.hidden && !a.scene.hidden) return true;
    }
    return false;
  }

  // alloc-cold: the live agents changed.
  void _findPrompts(_Easing e) {
    e
      ..live = game.scenes.liveVersion
      ..prompts.clear();
    for (final s in game.scenes.active) {
      for (final a in s.agents) {
        if (Autopilot.isPrompt(lowerName(a.name))) e.prompts.add(a);
      }
    }
  }

  /// Whether the shown camera changed or left its motion in this frame.
  bool _cuts(_Easing e) {
    final name = game.scenes.bottomScene?.camera?.name;
    if (name == null) return true;
    game.runtime.world.worldInto(name, e.world);
    final m = e.world.storage;
    final x = m[12] - e.at.x, y = m[13] - e.at.y, z = m[14] - e.at.z;
    final a = x - e.step.x, b = y - e.step.y, c = z - e.step.z;
    final same = m[8] * e.ahead.x + m[9] * e.ahead.y + m[10] * e.ahead.z;
    final cut =
        name != e.camera ||
        a * a + b * b + c * c > _Easing._jump * _Easing._jump ||
        same < _Easing._turn;
    e
      ..camera = name
      ..at.setValues(m[12], m[13], m[14])
      ..ahead.setValues(m[8], m[9], m[10]);
    cut ? e.step.setZero() : e.step.setValues(x, y, z);
    return cut;
  }
}
