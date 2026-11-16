import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_math/libm.dart' as libm;
import 'package:mcsm_snap/mcsm_snap.dart';
import 'package:vector_math/vector_math.dart';

/// Each agent's node, holding its anchor (the Mover's local transform);
/// null for an agent no mover or attachment has placed.
abstract interface class AgentNodes {
  JointValue? anchor(String agent);
  void setAnchor(String agent, JointValue value);
}

/// Anchors in a map, by lower-cased agent name.
class MapAgentNodes implements AgentNodes {
  final _anchors = <String, JointValue>{};
  @override
  JointValue? anchor(String agent) => _anchors[lowerName(agent)];
  @override
  void setAnchor(String agent, JointValue value) =>
      _anchors[lowerName(agent)] = value;

  /// The agent has no anchor any more (a replica's agent left).
  void removeAnchor(String agent) => _anchors.remove(lowerName(agent));
}

/// A sim world's changes for a replica: attachments, poses
/// and anchors by lower-cased agent name (null: gone).
/// One agent's anchor for [AgentWorld.takeDelta]'s `visitAnchors`: its name,
/// translation and rotation.
typedef AnchorVisit =
    void Function(
      String name,
      double tx,
      double ty,
      double tz,
      double qx,
      double qy,
      double qz,
      double qw,
    );

final class WorldDelta {
  const WorldDelta({
    this.locations = const {},
    this.poses = const {},
    this.absolutePoses = const {},
    this.anchors = const {},
    this.removedLocations = const [],
    this.poseRecords,
  });
  final Map<String, LocationInfo?> locations;

  /// Runtime attachments dropped (the scene's answer stands again).
  final List<String> removedLocations;
  final Map<String, Map<String, JointValue>?> poses, absolutePoses;
  final Map<String, JointValue?> anchors;

  /// Poses in a flat form a reader turns into its own kept pose objects
  /// before [AgentWorld.applyPoses] (the game's packed poses: one list
  /// crosses where a map and an object per pose did); null when none.
  final Object? poseRecords;

  bool get isEmpty =>
      poseRecords == null &&
      locations.isEmpty &&
      poses.isEmpty &&
      absolutePoses.isEmpty &&
      anchors.isEmpty &&
      removedLocations.isEmpty;
}

/// A property read: the runtime's overlay, then the slice.
typedef PropertyRead = Object? Function(String agent, String key);

/// Each agent's placement as GameApp.exe keeps it, in the Telltale frame:
/// the Mover anchor (the node's local transform in its parent's space), its
/// parent (the scene's `Scene: Location Info`, then runtime attachments)
/// and, for skeletal agents, the joint chain of the
/// last pose. The binding renders [local]; look-at reads [worldOf].
class AgentWorld {
  AgentWorld(this.slice, {AgentNodes? nodes})
    : nodes = nodes ?? MapAgentNodes();
  final SliceIndex slice;

  /// Where the anchors live: one node per agent (the game session backs it
  /// with its agents' nodes, so movers and Lua setters share them).
  final AgentNodes nodes;
  final _location = <String, LocationInfo?>{};
  final _poses = <String, Map<String, JointValue>>{};
  final _absolutePoses = <String, Map<String, JointValue>>{};

  /// Whether an attachment target exists (default: the slice has it; the
  /// game session answers from its live scenes).
  late bool Function(String agent) agentExists = (a) => slice.agent(a) != null;

  /// The agent's scene time scale (the Mover's dtS factor `[agent+0x54]+0x20`;
  /// default 1; the game session answers from its scenes).
  double Function(String agent) timeScaleOf = (_) => 1;

  /// Whether the agent's Mover is disabled (S2's `AgentEnableMover(agent,
  /// false)` sets its flag bit 4, and the Mover's update then writes
  /// nothing; the game session answers, S1 never disables one).
  bool Function(String agent) moverDisabled = (_) => false;

  /// A snapshot of the world: attachments, last poses, the Movers' own
  /// state and the attachment scan's progress. (What a replica was sent
  /// starts fresh: the replica does.)
  void snapWrite(SnapWriter w) {
    w
      ..map(_location, w.str, w.ref)
      ..map(_poses, w.str, w.ref)
      ..map(_absolutePoses, w.str, w.ref)
      ..map(_movers, w.str, (m) {
        w
          ..str(m.agent)
          ..ref(m.anchor)
          ..ref(m.written);
      })
      ..strs(_scanned)
      ..map(_scanKeys, w.str, w.strs)
      ..int_(_viewedRead)
      ..strs(_viewedNames)
      ..strs(_rescanned)
      ..value(_scanStampEnd)
      ..int_(_locationEdits)
      ..int_(_locationEditsEnd);
  }

  void snapRead(SnapReader r) {
    r.mapInto(_location, r.str, r.ref<LocationInfo?>);
    r.mapInto(_poses, r.str, r.ref<Map<String, JointValue>>);
    r.mapInto(_absolutePoses, r.str, r.ref<Map<String, JointValue>>);
    r.mapInto(
      _movers,
      r.str,
      () => _MoverState(r.str(), r.ref<JointValue>(), r.ref<JointValue>()),
    );
    r.setInto(_scanned, r.str);
    r.mapInto(_scanKeys, r.str, r.strs);
    _viewedRead = r.int_();
    r.setInto(_viewedNames, r.str);
    r.setInto(_rescanned, r.str);
    _scanStampEnd = r.value();
    _locationEdits = r.int_();
    _locationEditsEnd = r.int_();
    _sentLocation.clear();
    _sentPoses.clear();
    _sentAbsolute.clear();
    _sentAnchors.clear();
    _anchorStamp.clear();
  }

  /// The agent's last pose, or its last absolute pose (without additive
  /// layers): the look-at's stage 2 and stage 0 sources (null: never posed).
  Map<String, JointValue>? pose(String agent, {bool absolute = false}) =>
      (absolute ? _absolutePoses : _poses)[lowerName(agent)];

  /// The anchor after the last mover (null: never driven).
  JointValue? anchor(String agent) => nodes.anchor(agent);

  /// The agent's local transform: the anchor, else the scene's own.
  JointValue local(String agent) => nodes.anchor(agent) ?? sceneLocal(agent);

  /// The scene's local transform (the manifest's `rotation`/`translation`,
  /// the scene Location Info's `mInitialLocalTransform`).
  JointValue sceneLocal(String agent) {
    final j = slice.agent(agent)?.json ?? const {};
    final t = (j['translation'] as List?)?.cast<num>() ?? const [0, 0, 0];
    final q = (j['rotation'] as List?)?.cast<num>() ?? const [0, 0, 0, 1];
    return JointValue(
      Quaternion(
        q[0].toDouble(),
        q[1].toDouble(),
        q[2].toDouble(),
        q[3].toDouble(),
      ),
      Vector3(t[0].toDouble(), t[1].toDouble(), t[2].toDouble()),
    );
  }

  // --- Replication ----------------------------------------------------------
  final _sentLocation = <String, LocationInfo?>{};
  final _sentPoses = <String, Map<String, JointValue>>{};
  final _sentAbsolute = <String, Map<String, JointValue>>{};
  final _sentAnchors = <String, JointValue>{};

  static Map<String, V?> _diff<V>(
    Map<String, V> now,
    Map<String, V> sent,
    bool Function(V a, V b) same,
  ) {
    // Made on the first change (perf: a map per delta a frame, most empty).
    Map<String, V?>? out;
    // forEach, and the removed keys collected only when there are any
    // (perf: no MapEntry per agent or copy of the keys each frame).
    now.forEach((key, value) {
      if (sent.containsKey(key) && same(sent[key] as V, value)) return;
      (out ??= <String, V?>{})[key] = value;
      sent[key] = value;
    });
    if (sent.length != now.length) {
      for (final k in [...sent.keys]) {
        if (now.containsKey(k)) continue;
        (out ??= <String, V?>{})[k] = null;
        sent.remove(k);
      }
    }
    return out ?? <String, V?>{};
  }

  /// What changed since the last delta: attachments, poses (by identity:
  /// each frame's are new maps) and [anchors] (every agent's current anchor
  /// by name, null without one; compared by value).
  ///
  /// [visitAnchors] instead of [anchors]: calls its argument with each
  /// agent's name and anchor values (translation x, y, z; rotation x, y, z,
  /// w), and only changed anchors become values (perf: the same delta
  /// without a JointValue and two map entries per agent per frame).
  ///
  /// [onPose]: each changed pose (null: dropped) given to it instead of the
  /// delta's maps (perf: the game's packer writes them as records; the maps
  /// were made each frame only to be emptied).
  WorldDelta takeDelta({
    Map<String, JointValue?> anchors = const {},
    void Function(AnchorVisit visit)? visitAnchors,
    void Function(String agent, Map<String, JointValue>? pose, bool absolute)?
    onPose,
  }) {
    // forEach, and the removed keys looked for only when there are any
    // (perf: a MapEntry per attachment and a copy of the keys each frame);
    // the map and list made on the first entry (most frames have none).
    Map<String, LocationInfo?>? locs;
    final sentLocation = _sentLocation;
    _location.forEach((key, value) {
      if (sentLocation.containsKey(key) && sentLocation[key] == value) return;
      (locs ??= <String, LocationInfo?>{})[key] = value;
      sentLocation[key] = value;
    });
    // A forgotten attachment: the replica drops it too (the scene's answer
    // is recomputed there). Every attachment is in the sent map now, so it
    // holds more only when one was forgotten.
    List<String>? removed;
    if (sentLocation.length != _location.length) {
      for (final k in [...sentLocation.keys]) {
        if (_location.containsKey(k)) continue;
        sentLocation.remove(k);
        (removed ??= <String>[]).add(k);
      }
    }
    final Map<String, JointValue?> anchorDelta;
    if (visitAnchors != null) {
      anchorDelta = _anchorDelta(visitAnchors);
    } else {
      final now = <String, JointValue>{
        for (final MapEntry(:key, :value) in anchors.entries)
          if (value != null) lowerName(key): value,
      };
      anchorDelta = _diff(now, _sentAnchors, _sameValue);
    }
    if (onPose != null) {
      _posesTo(_poses, _sentPoses, false, onPose);
      _posesTo(_absolutePoses, _sentAbsolute, true, onPose);
    }
    return WorldDelta(
      locations: locs ?? const {},
      poses: onPose != null ? const {} : _diff(_poses, _sentPoses, identical),
      absolutePoses: onPose != null
          ? const {}
          : _diff(_absolutePoses, _sentAbsolute, identical),
      anchors: anchorDelta,
      removedLocations: removed ?? const [],
    );
  }

  /// [_diff] of poses by identity, each change given to [onPose].
  static void _posesTo(
    Map<String, Map<String, JointValue>> now,
    Map<String, Map<String, JointValue>> sent,
    bool absolute,
    void Function(String, Map<String, JointValue>?, bool) onPose,
  ) {
    now.forEach((key, value) {
      if (identical(sent[key], value)) return;
      onPose(key, value, absolute);
      sent[key] = value;
    });
    if (sent.length != now.length) {
      for (final k in [...sent.keys]) {
        if (now.containsKey(k)) continue;
        onPose(k, null, absolute);
        sent.remove(k);
      }
    }
  }

  // [_anchorDelta]'s visit stamps per lower-cased name, and a scratch value
  // in float32 storage as a sent anchor holds it.
  final _anchorStamp = <String, int>{};
  int _anchorGen = 0;
  final _anchorScratch = JointValue(Quaternion(0, 0, 0, 1), Vector3.zero());

  /// `_diff` of every visited anchor (by lower-cased name; the first visit of
  /// a name counts) against the last sent ones, as [takeDelta]'s map form
  /// gives it: changed or new anchors in visit order, then the names not
  /// visited (null) in the sent map's order.
  Map<String, JointValue?> _anchorDelta(
    void Function(AnchorVisit visit) visitAnchors,
  ) {
    final out = <String, JointValue?>{};
    final gen = ++_anchorGen;
    final stamp = _anchorStamp, sent = _sentAnchors, v = _anchorScratch;
    final vq = v.rotation, vt = v.translation;
    visitAnchors((name, tx, ty, tz, qx, qy, qz, qw) {
      final key = lowerName(name);
      if (stamp[key] == gen) return;
      stamp[key] = gen;
      // Through float32 storage, as the JointValue the map form built.
      vq.setValues(qx, qy, qz, qw);
      vt.setValues(tx, ty, tz);
      final old = sent[key];
      if (old != null && _sameValue(old, v)) return;
      final copy = JointValue(
        Quaternion(vq.x, vq.y, vq.z, vq.w),
        Vector3(vt.x, vt.y, vt.z),
      );
      out[key] = copy;
      sent[key] = copy;
    });
    List<String>? gone;
    for (final k in sent.keys) {
      if (stamp[k] != gen) (gone ??= []).add(k);
    }
    if (gone != null) {
      for (final k in gone) {
        out[k] = null;
        sent.remove(k);
        stamp.remove(k);
      }
    }
    return out;
  }

  static bool _sameValue(JointValue a, JointValue b) =>
      a.translation.x == b.translation.x &&
      a.translation.y == b.translation.y &&
      a.translation.z == b.translation.z &&
      a.rotation.x == b.rotation.x &&
      a.rotation.y == b.rotation.y &&
      a.rotation.z == b.rotation.z &&
      a.rotation.w == b.rotation.w;

  /// Applies a sim world's delta (this world is its replica; its [nodes]
  /// are a [MapAgentNodes]).
  void applyDelta(WorldDelta d) {
    _locationEdits++;
    d.locations.forEach((k, v) => _location[k] = v);
    for (final k in d.removedLocations) {
      _location.remove(k);
    }
    void poses(
      Map<String, Map<String, JointValue>?> from,
      Map<String, Map<String, JointValue>> to,
    ) {
      from.forEach((k, v) => v == null ? to.remove(k) : to[k] = v);
    }

    poses(d.poses, _poses);
    poses(d.absolutePoses, _absolutePoses);
    final n = nodes;
    if (n is MapAgentNodes) {
      d.anchors.forEach(
        (k, v) => v == null ? n.removeAnchor(k) : n.setAnchor(k, v),
      );
    }
  }

  /// Poses and absolute poses by (lower-cased) agent, null for a dropped
  /// one: [WorldDelta.poseRecords] as a reader turned them into its poses.
  void applyPoses(
    Map<String, Map<String, JointValue>?> poses,
    Map<String, Map<String, JointValue>?> absolutePoses,
  ) {
    poses.forEach(_setPose);
    absolutePoses.forEach(_setAbsolute);
  }

  void _setPose(String k, Map<String, JointValue>? v) =>
      v == null ? _poses.remove(k) : _poses[k] = v;

  void _setAbsolute(String k, Map<String, JointValue>? v) =>
      v == null ? _absolutePoses.remove(k) : _absolutePoses[k] = v;

  /// Each agent's pose of the frame (the chore engine's [ChoreEngine.
  /// evaluatePoses], after [update] placed the nodes).
  void recordPoses(Map<String, AgentState> states) {
    // forEach: no MapEntry per agent (perf).
    states.forEach((agent, s) {
      final key = lowerName(agent);
      _poses[key] = s.pose;
      _absolutePoses[key] = s.absolutePose;
    });
  }

  /// The agent was destroyed: its pose and runtime attachment go, so a
  /// same-named agent (another scene's) starts from its own scene data.
  void forget(String agent) {
    final key = lowerName(agent);
    _rescan(key);
    _movers.remove(key);
    _location.remove(key);
    _poses.remove(key);
    _absolutePoses.remove(key);
  }

  /// A host applied [info] to [agent]'s node itself (its Location Info key
  /// callback ran): recorded as the current attachment so
  /// [update] doesn't apply the same info again over later moves.

  void noteLocation(String agent, LocationInfo info) {
    final key = lowerName(agent);
    _rescan(key);
    _location[key] = info;
  }

  /// The agent's current attachment (runtime, else the scene's).
  LocationInfo? parentOf(String agent) {
    final key = lowerName(agent);
    if (_location.containsKey(key)) return _location[key];
    return _sceneLocation(agent);
  }

  LocationInfo? _sceneLocation(String agent) {
    // The entry the name resolves to now (scenes open and close); what it
    // says is fixed, so it is read once per entry (each frame asks for every
    // agent).
    final a = slice.agent(agent);
    if (a == null) return null;
    return (_sceneLocations[a] ??= (_sceneLocationOf(a),)).$1;
  }

  final _sceneLocations = Expando<(LocationInfo?,)>('scene Location Info');

  LocationInfo? _sceneLocationOf(SliceAgent a) {
    final li = LocationInfo.parse(
      slice.agentValueOf(a, 'Scene: Location Info'),
    );
    if (li != null) return li;
    final j = a.json;
    final to = j['attachAgent'] as String?;
    if (to == null || to.isEmpty) return null;
    return LocationInfo(
      to,
      (j['attachNode'] as String?) ?? LocationInfo.rootNode,
      const [0, 0, 0, 1],
      const [0, 0, 0],
    );
  }

  /// The Mover's own state for agents whose node shows a transient mix
  /// (by lower-cased name): its anchor (Mover+0x50) and the transform it
  /// last wrote (Mover+0x10). Absent while the node is the anchor.
  final _movers = <String, _MoverState>{};

  /// This frame's Movers (see formats/telltale/chore-values.md, "The
  /// Mover"): the relativeNode velocity integrated
  /// over [dt]; a re-base when something else moved the node since the
  /// Mover last wrote it (step 2); lerp/slerp toward the absolute mix by
  /// its weight, then its additive part, kept as the anchor (step 3); then
  /// the transient mix (values flagged 0x100000) on top for this frame only
  /// (step 4), written as the node's local transform. Then attachments: a
  /// changed `Scene: Location Info` restarts the node at its transform.
  /// With [movers] false only the attachments are scanned.
  void update(
    Map<String, AgentState> states,
    PropertyRead props, {
    Iterable<String> propertyAgents = const [],
    double dt = 0,
    Object? Function()? scanStamp,
    Iterable<String> Function()? written,
    bool movers = true,
  }) {
    if (movers) {
      // forEach (perf: a MapEntry per agent a frame).
      states.forEach((agent, s) {
        final key = lowerName(agent);
        _poses[key] = s.pose;
        _absolutePoses[key] = s.absolutePose;
        if (!moverDisabled(agent)) _move(agent, s, dt);
      });
      // A Mover whose agent left the states still drops its transient mix
      // (the movers copied only when one did: _move changes them).
      var left = false;
      for (final m in _movers.values) {
        if (!states.containsKey(m.agent)) {
          left = true;
          break;
        }
      }
      if (left) {
        for (final m in [..._movers.values]) {
          if (!states.containsKey(m.agent) && !moverDisabled(m.agent)) {
            _move(m.agent, null, dt);
          }
        }
      }
    }
    // The attachment scan reads every agent's Location Info. With
    // [scanStamp] (the store's parent-list clock and the live agents'
    // version: which agent a name resolves to, whether an attachment target
    // exists) unchanged since the end of the last scan, an agent scanned
    // then reads the same value against the same attachment unless the key
    // was written in its property chain ([written]) or its attachment was
    // recorded or forgotten here: only those and agents new to the scan are
    // read (the exe applies a change in the key's callback instead of
    // polling). Agents don't affect each other's result.
    final stamp = scanStamp?.call();
    final full =
        stamp == null ||
        written == null ||
        stamp != _scanStampEnd ||
        _locationEdits != _locationEditsEnd;
    final scanned = _scanned;
    if (full) {
      scanned.clear();
      _scanKeys.clear();
      written?.call();
    } else {
      for (final a in written()) {
        _rescan(lowerName(a));
      }
    }
    void scan(String agent) {
      (_scanKeys[lowerName(agent)] ??= []).add(agent);
      var li = LocationInfo.parse(props(agent, 'Scene: Location Info'));
      if (li == null) return;
      // An attachment agent that doesn't exist: no node is found and the
      // key callback detaches the node to the scene root with the info's
      // transform (see formats/telltale/engine-api/properties.md, "Engine
      // key callbacks from agent setup").
      if (li.attached && !agentExists(li.agent)) li = li.detached;
      final key = lowerName(agent);
      final was = _location.containsKey(key)
          ? _location[key]
          : _sceneLocation(agent);
      if (li == was) return;
      _location[key] = li;
      nodes.setAnchor(
        agent,
        JointValue(
          Quaternion(
            li.rotation[0],
            li.rotation[1],
            li.rotation[2],
            li.rotation[3],
          ),
          Vector3(li.translation[0], li.translation[1], li.translation[2]),
        ),
      );
    }

    // The agents as they are now: a read can make a view, which the next
    // frame scans. (Rescans asked from here on wait for the next call, as a
    // pass over the whole list would only meet them then.)
    final rescanned = [..._rescanned];
    _rescanned.clear();
    // The list's length now: views a scan below makes wait for the next call.
    final viewedLength = propertyAgents is List<String>
        ? propertyAgents.length
        : 0;
    final viewedNow = propertyAgents is List<String>
        ? null
        : propertyAgents.toList(growable: false);
    for (final agent in states.keys) {
      if (scanned.add(agent)) scan(agent);
    }
    if (propertyAgents is List<String>) {
      // An append-only list (Runtime.propertyAgentList): since the last
      // full pass every entry before [_viewedRead] is in [scanned] unless a
      // rescan took it out ([_rescanned]), so only those and the new
      // entries can scan (perf: thousands of views in an episode, walked
      // twice a frame). Each agent's scan is its own, so the order doesn't
      // matter.
      final viewed = propertyAgents;
      final n = viewedLength;
      if (full) {
        _viewedRead = 0;
        _viewedNames.clear();
      } else {
        for (final agent in rescanned) {
          if (_viewedNames.contains(agent) && scanned.add(agent)) scan(agent);
        }
      }
      for (var i = _viewedRead; i < n; i++) {
        final agent = viewed[i];
        _viewedNames.add(agent);
        if (scanned.add(agent)) scan(agent);
      }
      _viewedRead = n;
    } else {
      for (final agent in viewedNow!) {
        if (scanned.add(agent)) scan(agent);
      }
    }
    // Reads can make sets (a new view) and so move the clocks: the next
    // frame trusts this scan only if nothing moved while it ran.
    final end = scanStamp?.call();
    _scanStampEnd = end == stamp ? end : null;
    _locationEditsEnd = _locationEdits;
  }

  /// The agents the attachment scan has read since its last full pass.
  final _scanned = <String>{};

  /// [_scanned]'s names by lower-cased name (a state's and a view's spelling
  /// of one agent can differ).
  final _scanKeys = <String, List<String>>{};

  /// [key]'s agent is read again by the next scan.
  void _rescan(String key) {
    final names = _scanKeys.remove(key);
    if (names == null) return;
    for (final n in names) {
      _scanned.remove(n);
      _rescanned.add(n);
    }
  }

  // The incremental pass over an append-only propertyAgents list ([update]):
  // how much of it was read, its names read so far, and the names a rescan
  // took out of [_scanned] since.
  int _viewedRead = 0;
  final _viewedNames = <String>{};
  final _rescanned = <String>{};

  Object? _scanStampEnd;
  int _locationEdits = 0, _locationEditsEnd = -1;

  void _move(String agent, AgentState? s, double dt) {
    final key = lowerName(agent);
    final add = s?.moverAdditive;
    final rel = s?.relative;
    final tr = s?.moverTransient;
    final trAdd = s?.moverTransientAdditive;
    final held = _movers[key];
    if (s?.mover == null &&
        add == null &&
        rel == null &&
        tr == null &&
        trAdd == null &&
        held == null) {
      return;
    }
    final node = local(agent);
    // Step 2: the anchor is re-based on the node when something else moved
    // it since the Mover last wrote it (exact rotation, |Δt|² ≥ 1e-8).
    var next = held != null && _same(node, held.written) ? held.anchor : node;
    // Step 1: anchor.t += node.q · lerp(0, rel.t, w) · dtS, the velocity's
    // rotation dropped; dtS = frame dt × scene time scale.
    if (rel != null && dt > 0) {
      final dtS = dt * timeScaleOf(agent);
      if (dtS != 0 && s!.relativeWeight > 0) {
        final d = JointOps.rotate(
          node.rotation,
          rel.translation * (s.relativeWeight * dtS),
        );
        next = JointValue(next.rotation, next.translation + d);
      }
    }
    // Step 3: the absolute mix (+0x70) and its additive part, persisted.
    if (s?.mover case final m?) {
      final w = s!.moverWeight;
      next = w >= 0.99999 ? m : blend(next, m, w);
    }
    if (add != null) next = const JointOps().applyAdditive(next, add);
    // Step 4: the transient mix (+0x74) on top, this frame only.
    var out = next;
    if (tr != null) {
      final w = s!.moverTransientWeight;
      out = w >= 0.99999 ? tr : blend(next, tr, w);
    }
    if (trAdd != null) out = const JointOps().applyAdditive(out, trAdd);
    nodes.setAnchor(agent, out);
    if (identical(out, next)) {
      _movers.remove(key);
    } else {
      // As the node holds it (the session's nodes round to f32). A value of
      // the state's own is copied: the chore engine refills its states'
      // values in place two frames on.
      _movers[key] = _MoverState(
        agent,
        _kept(next, s),
        _kept(nodes.anchor(agent) ?? out, s),
      );
    }
  }

  /// [v], or a copy when it is one of [s]'s mover values.
  static JointValue _kept(JointValue v, AgentState? s) =>
      s != null &&
          (identical(v, s.mover) ||
              identical(v, s.moverAdditive) ||
              identical(v, s.relative) ||
              identical(v, s.moverTransient) ||
              identical(v, s.moverTransientAdditive))
      ? JointValue(Quaternion.copy(v.rotation), Vector3.copy(v.translation))
      : v;

  /// Mover+0x10 against the node (the Mover's step 2): rotations exactly,
  /// translations within |Δt|² < 1e-8.
  static bool _same(JointValue a, JointValue b) {
    final p = a.rotation, q = b.rotation;
    if (p.x != q.x || p.y != q.y || p.z != q.z || p.w != q.w) return false;
    return (a.translation - b.translation).length2 < 1e-8;
  }

  /// The world transform of [agent]'s root, or of its [joint] (a name or its
  /// Symbol) under [pose] (default: the last pose; joints it lacks are at
  /// rest).
  Matrix4 worldOf(
    String agent, {
    String? joint,
    Map<String, JointValue>? pose,
    int depth = 0,
  }) =>
      worldInto(agent, Matrix4.zero(), joint: joint, pose: pose, depth: depth);

  /// [worldOf] written into [out] (returned): the parents' matrices are
  /// scratch per depth, so a frame's placements allocate none (perf).
  Matrix4 worldInto(
    String agent,
    Matrix4 out, {
    String? joint,
    Map<String, JointValue>? pose,
    int depth = 0,
  }) {
    final v = local(agent);
    out.setFromTranslationRotationScale(v.translation, v.rotation, _one);
    final li = parentOf(agent);
    if (li != null && li.attached && depth < 16) {
      final bone =
          li.node == LocationInfo.rootNode || li.node == symbolOf(li.agent)
          ? null
          : li.node;
      // `parent * m` (operator * is clone()..multiply: the same floats).
      while (_parents.length <= depth) {
        _parents.add(Matrix4.zero());
      }
      final parent = worldInto(
        li.agent,
        _parents[depth],
        joint: bone,
        depth: depth + 1,
      )..multiply(out);
      out.setFrom(parent);
    }
    if (joint == null) return out;
    // Into scratch: multiplied in at once, after any parent's recursion
    // (perf: a matrix per joint world a frame).
    final j = jointLocal(agent, joint, pose: pose, into: _jointScratch);
    return j == null ? out : (out..multiply(j));
  }

  /// [worldInto]'s parent matrices by depth, and its joint matrix.
  final _parents = <Matrix4>[];
  final _jointScratch = Matrix4.zero();
  static final _one = Vector3(1, 1, 1);

  /// [agent]'s skeleton joint [joint] (a name or its Symbol) in the agent's
  /// root space under [pose] (default: the last pose; joints it lacks are
  /// at rest): the chain from the root joint composed. Null without a
  /// skeleton or such a joint. [prefixes], kept by a caller across calls
  /// for one agent and pose, holds each chain joint's product by joint
  /// index: a later joint continues from its nearest ancestor's instead of
  /// composing from the root again (the same products in the same order).
  ///
  /// [into]: written into it (returned) instead of a new matrix.
  Matrix4? jointLocal(
    String agent,
    String joint, {
    Map<String, JointValue>? pose,
    JointPrefixes? prefixes,
    Matrix4? into,
  }) => jointPoser(
    agent,
    pose: pose,
  )?.local(joint, prefixes: prefixes, into: into);

  /// [jointLocal]'s lookups for [agent] (its skeleton and pose), made once
  /// for many joints: a skinning palette poses dozens a frame, and each
  /// call looked the agent up again by name. Null without a skeleton.
  JointPoser? jointPoser(String agent, {Map<String, JointValue>? pose}) {
    final stem = slice.agent(agent)?.skeleton;
    final sk = stem == null ? null : slice.skeleton(stem);
    if (sk == null) return null;
    final p = pose ?? _poses[lowerName(agent)] ?? const {};
    // The engine's pose over this skeleton: its values by joint index (the
    // same values its name lookup gives).
    final values = identical(poseSkeleton(p), sk) ? poseValues(p) : null;
    // The poser holds only these references: the last one made for the
    // agent again while they are the same objects (perf: a poser and a
    // record per ask, several asks per agent a frame).
    final had = _posers[agent];
    if (had != null &&
        identical(had._sk, sk) &&
        identical(had._pose, p) &&
        identical(had._byIndex, values)) {
      return had;
    }
    // The world's pose of the agent moved: its poser refilled (perf: a
    // poser per animated agent a frame); a pose given by the caller gets
    // one of its own, so a held world poser never takes it.
    if (pose == null && had != null && had._world) {
      return had
        .._sk = sk
        .._pose = p
        .._byIndex = values;
    }
    return _posers[agent] = JointPoser._(sk, p, values).._world = pose == null;
  }

  final _posers = <String, JointPoser>{};

  /// Lerp translation, shortest-arc slerp rotation (`Quaternion::Slerp`).
  static JointValue blend(JointValue a, JointValue b, double w) {
    final qa = a.rotation, qb = b.rotation;
    var c = qa.x * qb.x + qa.y * qb.y + qa.z * qb.z + qa.w * qb.w;
    final sign = c < 0 ? -1.0 : 1.0;
    c = c.abs();
    double s0, s1;
    if (1 - c > 1e-6) {
      final o = libm.acos(c.clamp(-1.0, 1.0));
      s0 = libm.sin((1 - w) * o) / libm.sin(o);
      s1 = libm.sin(w * o) / libm.sin(o);
    } else {
      s0 = 1 - w;
      s1 = w;
    }
    s1 *= sign;
    return JointValue(
      Quaternion(
        s0 * qa.x + s1 * qb.x,
        s0 * qa.y + s1 * qb.y,
        s0 * qa.z + s1 * qb.z,
        s0 * qa.w + s1 * qb.w,
      ),
      a.translation + (b.translation - a.translation) * w,
    );
  }
}

/// A Mover's anchor (Mover+0x50) and last written transform (Mover+0x10).
class _MoverState {
  _MoverState(this.agent, this.anchor, this.written);
  final String agent;
  final JointValue anchor, written;
}

/// One agent's skeleton under a pose, posing joints in its root space
/// (AgentWorld.jointLocal).
final class JointPoser {
  JointPoser._(this._sk, this._pose, this._byIndex);
  SkeletonData _sk;
  Map<String, JointValue> _pose;
  List<JointValue>? _byIndex;

  /// Made for the world's pose of its agent (refilled as it moves).
  bool _world = false;

  /// Joint [joint] (a name or its Symbol) in the agent's root space; null
  /// without such a joint. [prefixes] as AgentWorld.jointLocal takes them.
  Matrix4? local(String joint, {JointPrefixes? prefixes, Matrix4? into}) {
    final i = indexOf(joint);
    return i == null ? null : localAt(i, prefixes: prefixes, into: into);
  }

  /// The skeleton the joints' indices ([indexOf]) are of.
  Object get skeleton => _sk;

  /// How many joints the skeleton has.
  int get jointCount => _sk.joints.length;

  /// Joint [joint]'s (a name or its Symbol) index in the skeleton; null
  /// without such a joint.
  int? indexOf(String joint) {
    // Per skeleton and name (the look-at input asks every frame; perf).
    final byName = _jointIndex[_sk] ??= {};
    return byName.containsKey(joint)
        ? byName[joint]
        : (byName[joint] = _find(_sk, joint));
  }

  static int? _find(SkeletonData sk, String j) {
    for (final (i, x) in sk.joints.indexed) {
      if (x.name == j || symbolOf(x.name) == j || x.name == symbolOf(j)) {
        return i;
      }
    }
    return null;
  }

  /// Joint [i] ([indexOf]) in the agent's root space, as [local]; written
  /// into [into] when given (returned), else into a new matrix.
  Matrix4 localAt(int i, {JointPrefixes? prefixes, Matrix4? into}) {
    final sk = _sk;
    // The chain from the root joint, per skeleton and joint (perf).
    final chains = _chains[sk] ??= List.filled(sk.joints.length, null);
    final chain = chains[i] ??= _chain(sk, i);
    final byIndex = _byIndex, p = _pose;
    // `m = m * compose(...)` per joint, in place with one scratch matrix
    // (the same floats).
    final m = into == null ? Matrix4.identity() : (into..setIdentity());
    final t = _scratch;
    var from = 0;
    if (prefixes != null) {
      for (var c = chain.length - 1; c >= 0; c--) {
        if (prefixes[chain[c]] case final known?) {
          m.setFrom(known);
          from = c + 1;
          break;
        }
      }
    }
    for (var c = from; c < chain.length; c++) {
      final k = chain[c];
      final j = sk.joints[k];
      if (byIndex == null &&
          p is PoseReader &&
          (p as PoseReader).readJoint(
            j.name,
            _readRotation,
            _readTranslation,
          )) {
        t.setFromTranslationRotationScale(
          _readTranslation,
          _readRotation,
          _one,
        );
      } else {
        final v = byIndex != null ? byIndex[k] : (p[j.name] ?? j.rest);
        t.setFromTranslationRotationScale(v.translation, v.rotation, _one);
      }
      m.multiply(t);
      prefixes?.keep(k, m);
    }
    return m;
  }

  static Int32List _chain(SkeletonData sk, int i) {
    final up = <int>[];
    for (var k = i; k >= 0; k = sk.joints[k].parent) {
      up.add(k);
    }
    return Int32List.fromList(up.reversed.toList());
  }

  static final _jointIndex = Expando<Map<String, int?>>('joint index');
  static final _chains = Expando<List<Int32List?>>('joint chains');
  static final _scratch = Matrix4.zero();

  /// A [PoseReader]'s joint as read (no JointValue per joint read).
  static final _readRotation = Quaternion.identity();
  static final _readTranslation = Vector3.zero();
  static final _one = Vector3(1, 1, 1);
}

/// Chain products by joint index for one agent and pose (JointPoser.localAt
/// continues a joint from its nearest ancestor's): its matrices are kept
/// from frame to frame, and [clear] only moves the stamp that says which
/// hold (perf: a palette's joints made a matrix each, every frame).
final class JointPrefixes {
  final _matrices = <Matrix4?>[];
  var _stamps = Int32List(0);
  int _stamp = 1;

  void clear() => _stamp++;

  Matrix4? operator [](int k) =>
      k < _stamps.length && _stamps[k] == _stamp ? _matrices[k] : null;

  void keep(int k, Matrix4 m) {
    if (k >= _stamps.length) {
      _stamps = Int32List(k + 32)..setAll(0, _stamps);
      while (_matrices.length < _stamps.length) {
        _matrices.add(null);
      }
    }
    (_matrices[k] ??= Matrix4.zero()).setFrom(m);
    _stamps[k] = _stamp;
  }
}

/// A pose whose joints read into the caller's vector_math objects, the
/// same float32 values its [Map] view gives as a new [JointValue] (perf:
/// the replica's packed poses made one per joint of every chain walked).
abstract interface class PoseReader {
  /// Joint [name]'s rotation and translation into [q] and [t]; false when
  /// the pose lacks the joint.
  bool readJoint(String name, Quaternion q, Vector3 t);
}
