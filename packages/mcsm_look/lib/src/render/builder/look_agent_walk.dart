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

  /// Whether the agent is where last frame drew it, in the same pose. One that
  /// no frame drew yet counts as such.
  bool rests = false;

  /// The frames for which an agent that moved still counts as a moving one. A
  /// large thing that moves slowly has the same pose in single frames, and a
  /// map that holds it only then would be drawn anew each time.
  int unrest = 0;
  static const _settles = 30;

  /// Each object's lighting as solved, and whether the lightings are those
  /// that the memo's kept sets hold.
  // alloc: once per walk record
  final solved = KeptMap<LookObject, ObjectLighting>.identity();
  bool litHeld = false;
}

/// [_TtAgentWalk]'s scratch.
final _boundCenter = Vector3.zero();
final _litPack = Float32List(_litFloats);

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
    // The memo's look, with no texture's keys moved since it was made.
    final sameLook =
        memo != null &&
        identical(memo.look, look) &&
        memo.textureEpoch == look.textureEpoch;
    final still =
        memo != null &&
        a.bones == null &&
        sameLook &&
        identical(memo.textures, a.textures) &&
        identical(memo.sets, kept.sets) &&
        _TtAgentDraws._sameWorld(memo.world, a.world);
    // A skinned agent whose look, textures and sets are last frame's keeps
    // its draws, whatever its pose: they bind its joints by role. Its
    // bounds, lighting, joints and caster box are this frame's.
    final posed =
        memo != null &&
        a.bones != null &&
        sameLook &&
        identical(memo.textures, a.textures) &&
        identical(memo.sets, kept.sets);
    // A rigid agent that moved with the same look, textures and sets keeps
    // its draws too. Its object blocks, bounds, lighting and caster box are
    // this frame's.
    final moved =
        memo != null &&
        !still &&
        a.bones == null &&
        sameLook &&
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
    // Last frame's bounds of the same sets, in their rows.
    final bounds = still || placed
        ? memo.bounds
        : memo != null && identical(memo.sets, sets)
        ? memo.bounds
        // alloc: an agent whose sets changed
        : _Bounds(sets);
    // Rows that the store gave again hold no bounds yet.
    final given = _boundRows(bounds);
    if (!still && !placed || given) _placeBounds(a, sets, bounds);
    if (!still && !placed && posed) memo.world.setAll(0, a.world);
    final rests =
        memo == null ||
        still ||
        (a.bones == null
            ? _TtAgentDraws._sameWorld(memo.world, a.world)
            : placed && poseHeld);
    final before = memo?.unrest ?? 0;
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
      ..rests = rests
      ..unrest = !rests
          ? _AgentWalk._settles
          : before > 0
          ? before - 1
          : 0
      ..pose = pose
      ..bounds = bounds;
  }

  /// Gives [bounds]' objects their entities in the view's rows. Returns true
  /// when they were given anew, for new bounds or a store made again.
  bool _boundRows(_Bounds bounds) {
    final stores = _rows.store.stores;
    if (bounds.store == stores) return false;
    for (var i = 0; i < bounds.objects.length; i++) {
      bounds.ids[i] = _objectIdOf(bounds.objects[i]);
    }
    bounds.store = stores;
    return true;
  }

  /// PlaceBounds: writes the [SetBounds] of [bounds]' objects, each set's
  /// sphere through [a]'s world merged per object in the order of [sets]
  /// (LookBinding._bound).
  void _placeBounds(
    SceneAgent a,
    List<(String, TtMaterial, int, LookObject, _Prim)> sets,
    _Bounds bounds,
  ) {
    final t = _rows.store.t.setBounds;
    for (var b = 0; b < bounds.ids.length; b++) {
      final e = bounds.ids[b];
      t
        ..setCenter(e, 0, 0)
        ..setCenter(e, 1, 0)
        ..setCenter(e, 2, 0)
        ..setRadius(e, 0);
    }
    final c = _boundCenter;
    for (var i = 0; i < sets.length; i++) {
      final (_, tt, _, o, _) = sets[i];
      final s = tt.sphereCenter;
      final v = _transformInto(a.world, s, _setCenter);
      final e = bounds.idOf(o);
      c.setValues(t.center(e, 0), t.center(e, 1), t.center(e, 2));
      final r = mergeSphere(c, t.radius(e), v, tt.sphereRadius);
      t
        ..setCenter(e, 0, c.x)
        ..setCenter(e, 1, c.y)
        ..setCenter(e, 2, c.z)
        ..setRadius(e, r);
    }
  }

  /// SolveLights: solves the lighting of [w]'s objects (LookFrame.solve)
  /// and packs it into their [Lit] where it changed.
  void _solveLights(_AgentWalk w, LookFrame frame) {
    final a = w.agent, look = w.look, memo = w.memo, bounds = w.bounds;
    final scale = look.renderScaleValue;
    // Each set's object of a skinned agent takes the skinned factors.
    final skinned = w.kept.rig != null;
    Vector3? lightEnvPoint;
    final solved = w.solved..clear();
    // The solve's LightEnv point is last frame's while the agent's place and
    // pose hold.
    final pointHeld = w.still || (w.placed && w.poseHeld);
    final envOff =
        frame.probes == null || !frame.scene.lightEnvEnabled || !look.lightEnv;
    final rows = _rows, t = rows.store.t;
    final stamp = memo?.stamp ?? -1;
    var litHeld = memo != null;
    for (var b = 0; b < bounds.objects.length; b++) {
      final o = bounds.objects[b], e = bounds.ids[b];
      final r = t.setBounds.radius(e);
      // 1.1f for a render object with a skinned mesh (LookBinding._bound,
      // formats/telltale/visual/shading.md "The 1.1 radius factor").
      o
        ..center.setValues(
          t.setBounds.center(e, 0),
          t.setBounds.center(e, 1),
          t.setBounds.center(e, 2),
        )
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
      if (litHeld &&
          !(identical(rows.heldFrom[e], l) && rows.heldStamp[e] == stamp)) {
        litHeld = false;
      }
      // Packed again only from another lighting.
      if (!identical(rows.litFrom[e], l)) {
        final pack = _litPack;
        _packLit(pack, l);
        t.lit
          ..writeSh(e, pack)
          ..writeLight(e, pack, _litLightAt);
        rows.litFrom[e] = l;
      }
    }
    w.litHeld = litHeld;
  }
}

/// Writes [s] through the world [w] into [out] and returns [out].
Vector3 _transformInto(Float32List w, Vector3 s, Vector3 out) => out
  ..setValues(
    w[0] * s.x + w[4] * s.y + w[8] * s.z + w[12],
    w[1] * s.x + w[5] * s.y + w[9] * s.z + w[13],
    w[2] * s.x + w[6] * s.y + w[10] * s.z + w[14],
  );
