part of 'look_passes.dart';

/// An agent of a view's walk between its passes: what placing it found, its
/// look, sets, memo, the flags of what holds since last frame and its
/// objects' bounds, and what the solve gave its objects.
final class _AgentWalk {
  late SceneAgent agent;
  bool excluded = false;
  late AgentLook look;
  late _AgentSets kept;
  _AgentMemo? memo;

  /// A rigid agent in last frame's place, a skinned one with last frame's
  /// look and sets, a rigid one that moved with them, a posed one in last
  /// frame's place, and one whose pose version holds.
  bool still = false, posed = false, moved = false, placed = false;
  bool poseHeld = false;
  int pose = -1;
  late _Bounds bounds;

  /// Each object's packed lighting and its lighting as solved, the lightings
  /// in the order of the bounds' objects, and whether they are the memo's.
  // alloc: once per walk record
  final lighting = KeptMap<LookObject, Float32List>.identity();
  // alloc: once per walk record
  final solved = KeptMap<LookObject, ObjectLighting>.identity();
  // alloc: once per walk record
  final lits = KeptList<ObjectLighting>();
  bool litHeld = false;
}

/// The records of a view's walk in the order of its agents, kept from frame
/// to frame.
final class _AgentWalks {
  final _all = <_AgentWalk>[];
  int length = 0;

  /// Starts a view's walk.
  void begin() => length = 0;

  /// The next agent's record.
  _AgentWalk next() {
    // alloc: once per walk record
    if (length == _all.length) _all.add(_AgentWalk());
    return _all[length++];
  }

  _AgentWalk operator [](int i) => _all[i];
}

/// The passes of a view's walk of its agents before their draws
/// ([_TtAgentDraws._agentDraws]): each agent placed with its sets and
/// bounds, then the lighting of every agent's objects. The passes run over
/// the agents in the view's order. An agent's own steps keep their order, and
/// no pass reads what another agent's later pass writes.
extension _TtAgentWalk on LookPasses {
  /// Places [a] into [w]: its look, sets and memo, what holds since last
  /// frame and its objects' bounds. [excluded] is true when the camera's
  /// `Exclude Agents` names it.
  void _placeAgent(_AgentWalk w, SceneAgent a, bool excluded, LookFrame frame) {
    final look = frame.agent(a.name);
    // An unskinned agent whose look, textures and place are last frame's
    // has last frame's sets and bounds (_AgentMemo), by view, frame and
    // agent.
    final memo = _memos[a]?.value as _AgentMemo?;
    // Its sets (look_agent_sets.dart) are the memo's while the agent's
    // versions hold, else last frame's while what they read holds, whatever
    // moved.
    final heldSets = memo?.agentSets;
    final kept =
        heldSets != null &&
            identical(memo!.agent, a) &&
            heldSets.heldBy(a, look)
        ? heldSets
        : _agentSets(a, look, frame);
    final still =
        memo != null &&
        a.bones == null &&
        identical(memo.look, look) &&
        identical(memo.textures, a.textures) &&
        identical(memo.sets, kept.sets) &&
        _TtAgentDraws._sameWorld(memo.world, a.world);
    // A skinned agent whose look, textures and sets are last frame's keeps
    // its draws, whatever its pose: they bind its joints by role. Its
    // bounds, lighting, joints and caster box are this frame's.
    final posed =
        memo != null &&
        a.bones != null &&
        identical(memo.look, look) &&
        identical(memo.textures, a.textures) &&
        identical(memo.sets, kept.sets);
    // A rigid agent that moved with the same look, textures and sets keeps
    // its draws too. Its object blocks, bounds, lighting and caster box are
    // this frame's.
    final moved =
        memo != null &&
        !still &&
        a.bones == null &&
        identical(memo.look, look) &&
        identical(memo.textures, a.textures) &&
        identical(memo.sets, kept.sets);
    // A posed agent in the same place, bit for bit, has last frame's bounds,
    // and one whose pose version holds last frame's rows.
    final placed = posed && LookPasses._sameBits(memo.world, a.world);
    final pose = a.bones == null ? -1 : a.poseVersion;
    final poseHeld =
        memo != null &&
        identical(memo.agent, a) &&
        pose >= 0 &&
        memo.poseVersion == pose;
    // The draws, then their objects' bounds (one per light group and
    // family, as LookBinding groups them) and lighting.
    final sets = kept.sets;
    // Last frame's bounds of the same sets are written again in place.
    final bounds = still || placed
        ? memo.bounds
        : memo != null && identical(memo.sets, sets)
        ? (memo.bounds..reset())
        // alloc: an agent whose sets changed
        : _Bounds(sets);
    if (!still && !placed) {
      for (var i = 0; i < sets.length; i++) {
        final (_, tt, _, o, _) = sets[i];
        // Its bound (LookBinding._bound): the material's sphere through
        // the agent's world, merged per group.
        final s = tt.sphereCenter;
        final v = LookPasses._transformInto(a.world, s, _setCenter);
        final b = bounds.indexOf(o);
        final c = bounds.centers[b];
        bounds.radii[b] = mergeSphere(c, bounds.radii[b], v, tt.sphereRadius);
      }
      if (posed) memo.world.setAll(0, a.world);
    }
    w
      ..agent = a
      ..excluded = excluded
      ..look = look
      ..kept = kept
      ..memo = memo
      ..still = still
      ..posed = posed
      ..moved = moved
      ..placed = placed
      ..poseHeld = poseHeld
      ..pose = pose
      ..bounds = bounds;
  }

  /// Solves the lighting of [w]'s objects (LookFrame.solve) and packs it.
  void _solveLights(_AgentWalk w, LookFrame frame) {
    final a = w.agent, look = w.look, memo = w.memo, bounds = w.bounds;
    final scale = look.renderScaleValue;
    // Each set's object of a skinned agent takes the skinned factors.
    final skinned = w.kept.rig != null;
    final lighting = w.lighting..clear();
    final lits = w.lits..clear();
    Vector3? lightEnvPoint;
    final solved = w.solved..clear();
    // The solve's LightEnv point is last frame's while the agent's place and
    // pose hold.
    final pointHeld = w.still || (w.placed && w.poseHeld);
    final envOff =
        frame.probes == null || !frame.scene.lightEnvEnabled || !look.lightEnv;
    final litFrom = memo?.litFrom;
    var litHeld = litFrom != null && litFrom.length == bounds.objects.length;
    for (var b = 0; b < bounds.objects.length; b++) {
      final o = bounds.objects[b], c = bounds.centers[b];
      final r = bounds.radii[b];
      // 1.1f for a render object with a skinned mesh (LookBinding._bound,
      // formats/telltale/visual/shading.md "The 1.1 radius factor").
      o
        ..center.setFrom(c)
        ..radius = skinned
            ? LookPasses._f32(LookPasses._f32(r) * LookPasses._f32(1.1))
            : r;
      final ObjectLighting l;
      if (_rtt == null && (envOff || pointHeld) && frame.solveHolds(o, look)) {
        // The solve would give its last lighting again.
        l = o.lighting!;
      } else {
        // The LightEnv point, only where the solve samples the probes: the
        // agent's `Render LightEnv Node` joint (default the head), else its
        // root, as the look reads it (LookBinding's lightEnvNode).
        final p = envOff
            ? null
            : lightEnvPoint ??= LookPasses._lightEnvPoint(a, look, scale);
        // A render texture's view takes the lighting the scene's own view
        // solved this frame: the solve steps the slot-0 hysteresis, once a
        // frame (look_render_textures.dart).
        l = _rtt != null
            ? o.lighting ?? frame.solve(o, lightEnvPoint: p)
            : frame.solve(o, lightEnvPoint: p);
      }
      solved[o] = l;
      lits.add(l);
      if (litHeld && !identical(litFrom![b], l)) litHeld = false;
      // Rewritten in place and only from another lighting. An object's
      // packed lighting is read within its agent's draws only.
      // alloc: once per object
      final packed = _packedLighting[o] ??= Float32List(_litFloats);
      if (!identical(_packedFrom[o], l)) {
        _packLit(packed, l);
        _packedFrom[o] = l;
      }
      lighting[o] = packed;
    }
    w.litHeld = litHeld;
  }
}
