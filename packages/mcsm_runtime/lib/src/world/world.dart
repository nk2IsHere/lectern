import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:prismarine_kept/prismarine_kept.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:vector_math/vector_math.dart';

import 'world_anchors.dart';

part 'joint_poser.dart';
part 'world_agents.dart';
part 'world_movers.dart';

/// Each agent's node, holding its anchor (the Mover's local transform);
/// null for an agent no mover or attachment has placed.
abstract interface class AgentNodes {
  JointValue? anchor(String agent);
  void setAnchor(String agent, JointValue value);
}

/// [AgentNodes] that read and write an anchor's seven numbers without a
/// value of their own.
abstract interface class AgentNodesInPlace implements AgentNodes {
  /// The anchor into [q] and [t]; false when the agent has none.
  bool anchorInto(String agent, Quaternion q, Vector3 t);

  /// [setAnchor] of rotation [q] and translation [t], which the caller may
  /// change after the call.
  void setAnchorParts(String agent, Quaternion q, Vector3 t);
}

/// Anchors in a map, by lower-cased agent name.
class MapAgentNodes implements AgentNodes {
  final _anchors = <String, JointValue>{};
  @override
  JointValue? anchor(String agent) => _anchors[lowerName(agent)];
  @override
  void setAnchor(String agent, JointValue value) =>
      _anchors[lowerName(agent)] = value;

  /// [key]'s anchor from seven floats of [v] at [at] ([AnchorRecords]),
  /// its value written in place once made.
  void setAnchorAt(String key, Float32List v, int at) {
    final had = _anchors[key];
    if (had == null) {
      _anchors[key] = JointValue(
        Quaternion(v[at + 3], v[at + 4], v[at + 5], v[at + 6]),
        Vector3(v[at], v[at + 1], v[at + 2]),
      );
    } else {
      had.translation.setValues(v[at], v[at + 1], v[at + 2]);
      had.rotation.setValues(v[at + 3], v[at + 4], v[at + 5], v[at + 6]);
    }
  }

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
    this.anchorRecords,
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

  /// The anchors as flat records ([anchors] is empty then).
  final AnchorRecords? anchorRecords;

  bool get isEmpty =>
      poseRecords == null &&
      anchorRecords == null &&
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

  /// Each agent's record by lower-cased name and by the names as spelled.
  final _byLower = <String, _WorldAgent>{};
  final _byExact = <String, _WorldAgent>{};

  /// The records with a runtime attachment and those with a pose, each in
  /// the order in which they got it.
  final _location = <String, _WorldAgent>{};
  final _posed = <String, _WorldAgent>{};

  /// The records with a pose and an absolute pose, and those of them that
  /// the deltas sent.
  int _poseCount = 0, _absoluteCount = 0;
  int _sentPoseCount = 0, _sentAbsoluteCount = 0, _sentLocationCount = 0;
  int _sentSerial = 0;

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
      ..map(_location, w.str, (r) => w.ref(r.location))
      ..map(_posesOf(false), w.str, w.ref)
      ..map(_posesOf(true), w.str, w.ref)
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
    if (slice.fixes) _writeFades(w);
  }

  void snapRead(SnapReader r) {
    _byLower.clear();
    _byExact.clear();
    _location.clear();
    _posed.clear();
    _poseCount = _absoluteCount = 0;
    r
        .map(r.str, r.ref<LocationInfo?>)
        .forEach((k, v) => _setLocation(_recLower(k), v));
    _locationVersion++;
    r
        .map(r.str, r.ref<Map<String, JointValue>>)
        .forEach((k, v) => _setPose(_recLower(k), v));
    r
        .map(r.str, r.ref<Map<String, JointValue>>)
        .forEach((k, v) => _setAbsolute(_recLower(k), v));
    r.mapInto(
      _movers,
      r.str,
      () => _MoverState(r.str(), r.ref<JointValue>(), r.ref<JointValue>()),
    );
    _movers.forEach((k, m) => _recLower(k).mover = m);
    r.setInto(_scanned, r.str);
    r.mapInto(_scanKeys, r.str, r.strs);
    _viewedRead = r.int_();
    r.setInto(_viewedNames, r.str);
    r.setInto(_rescanned, r.str);
    _scanStampEnd = r.value();
    _locationEdits = r.int_();
    _locationEditsEnd = r.int_();
    if (slice.fixes) _readFades(r);
    _unsend();
    _sentAnchors.clear();
    _anchorWriter.reset();
  }

  /// The agent's last pose, or its last absolute pose (without additive
  /// layers): the look-at's stage 2 and stage 0 sources (null: never posed).
  Map<String, JointValue>? pose(String agent, {bool absolute = false}) {
    if (!absolute && poseOf != null) return poseOf!(agent);
    final r = _rec(agent);
    return absolute ? r.absolute : r.pose;
  }

  /// The world pose of [pose] and [jointPoser] for a replica whose poses are
  /// in a frame store. Null reads the poses that the deltas set.
  Map<String, JointValue>? Function(String agent)? poseOf;

  /// Receives each pose that an agent's record takes in place of another
  /// object, with the agent's lower-cased name, null for none. The game's
  /// frame store writes it.
  void Function(String key, Map<String, JointValue>? pose)? onPose;

  /// Receives the lower-cased name of each agent whose runtime attachment
  /// was recorded or dropped.
  void Function(String key)? onLocation;

  /// True while the lower-cased name [key] has a runtime attachment record,
  /// whose location [recordedLocation] gives.
  bool recorded(String key) => _byLower[key]?.located ?? false;

  /// The location of the runtime attachment record of the lower-cased name
  /// [key], null for none or for a detached record.
  LocationInfo? recordedLocation(String key) => _byLower[key]?.location;

  /// Gives [to] each agent's pose with its lower-cased name, in the order of
  /// the records, as [onPose] received them. A reader that starts after the
  /// poses were set, such as a frame store made after a snapshot was read,
  /// takes them this way.
  void visitPoses(void Function(String key, Map<String, JointValue>? pose) to) {
    for (final r in _posed.values) {
      if (r.pose case final p?) to(r.key, p);
    }
  }

  // alloc-cold: a snapshot
  /// The poses or the absolute poses by lower-cased name, in their order.
  Map<String, Map<String, JointValue>> _posesOf(bool absolute) {
    final out = <String, Map<String, JointValue>>{};
    for (final r in _posed.values) {
      final p = absolute ? r.absolute : r.pose;
      if (p != null) out[r.key] = p;
    }
    return out;
  }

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

  /// Returns the attachments, the poses and, with [sendsAnchors], the
  /// anchors that changed since the last delta. A pose changed when it is
  /// another object. [anchors] holds every agent's anchor by name, null for
  /// none, compared by value. [visitAnchors] and [anchorsInto] instead visit
  /// each agent's anchor, translation x, y, z then rotation x, y, z, w. Only
  /// the changed anchors become values then. [onPose] receives each changed
  /// pose in place of the delta's maps, null for a pose that is gone.
  /// [sendsPoses] false leaves the poses out, for a reader that gets them
  /// through [AgentWorld.onPose]. [sendsLocations] false leaves the
  /// attachments out, for a reader that gets them from a frame store.
  WorldDelta takeDelta({
    Map<String, JointValue?> anchors = const {},
    void Function(AnchorVisit visit)? visitAnchors,
    void Function(AnchorWriter writer)? anchorsInto,
    void Function(String agent, Map<String, JointValue>? pose, bool absolute)?
    onPose,
    bool sendsAnchors = true,
    bool sendsPoses = true,
    bool sendsLocations = true,
  }) {
    // forEach, and the removed keys looked for only when there are any
    // (perf: a MapEntry per attachment and a copy of the keys each frame);
    // the map and list made on the first entry (most frames have none).
    Map<String, LocationInfo?>? locs;
    if (sendsLocations) {
      _location.forEach((key, r) {
        if (r.locationSent &&
            (identical(r.sentLocation, r.location) ||
                r.sentLocation == r.location)) {
          return;
        }
        (locs ??= <String, LocationInfo?>{})[key] = r.location;
        if (!r.locationSent) {
          r
            ..locationSent = true
            ..sentLocationAt = _sentSerial++;
          _sentLocationCount++;
        }
        r.sentLocation = r.location;
      });
    }
    // A forgotten attachment: the replica drops it too (the scene's answer
    // is recomputed there). Every attachment is sent now, so more are sent
    // only when one was forgotten.
    List<String>? removed;
    if (sendsLocations && _sentLocationCount != _location.length) {
      for (final r in _gone(2)) {
        r
          ..locationSent = false
          ..sentLocation = null;
        _sentLocationCount--;
        (removed ??= <String>[]).add(r.key);
      }
    }
    var anchorDelta = const <String, JointValue?>{};
    AnchorRecords? anchorRecords;
    if (sendsAnchors && (anchorsInto != null || visitAnchors != null)) {
      // As records (world_anchors.dart); with [anchorsInto] the writer is
      // handed over (a visit through a function of seven doubles boxed
      // each; perf).
      _anchorWriter.begin();
      anchorsInto?.call(_anchorWriter);
      visitAnchors?.call(_anchorWriter.visit);
      anchorRecords = _anchorWriter.take();
    } else if (sendsAnchors) {
      final now = <String, JointValue>{
        for (final MapEntry(:key, :value) in anchors.entries)
          if (value != null) lowerName(key): value,
      };
      anchorDelta = _diff(now, _sentAnchors, _sameValue);
    }
    if (onPose != null && sendsPoses) {
      _posesTo(false, onPose);
      _posesTo(true, onPose);
    }
    final maps = onPose == null && sendsPoses;
    return WorldDelta(
      locations: locs ?? const {},
      poses: maps ? _posesDiff(false) : const {},
      absolutePoses: maps ? _posesDiff(true) : const {},
      anchors: anchorDelta,
      removedLocations: removed ?? const [],
      anchorRecords: anchorRecords,
    );
  }

  final _anchorWriter = AnchorWriter();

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
    // A delta without attachment changes leaves the attachments as they were.
    if (d.locations.isNotEmpty || d.removedLocations.isNotEmpty) {
      _locationVersion++;
    }
    d.locations.forEach((k, v) => _setLocation(_recLower(k), v));
    for (final k in d.removedLocations) {
      _dropLocation(_recLower(k));
    }
    d.poses.forEach(_setPoseOf);
    d.absolutePoses.forEach(_setAbsoluteOf);
    final n = nodes;
    if (n is MapAgentNodes) {
      d.anchors.forEach(
        (k, v) => v == null ? n.removeAnchor(k) : n.setAnchor(k, v),
      );
      if (d.anchorRecords case final r?) {
        for (var i = 0; i < r.keys.length; i++) {
          n.setAnchorAt(r.keys[i], r.values, i * 7);
        }
        for (final k in r.removed) {
          n.removeAnchor(k);
        }
      }
    }
  }

  /// Poses and absolute poses by (lower-cased) agent, null for a dropped
  /// one: [WorldDelta.poseRecords] as a reader turned them into its poses.
  void applyPoses(
    Map<String, Map<String, JointValue>?> poses,
    Map<String, Map<String, JointValue>?> absolutePoses,
  ) {
    poses.forEach(_setPoseOf);
    absolutePoses.forEach(_setAbsoluteOf);
  }

  void _setPoseOf(String k, Map<String, JointValue>? v) =>
      _setPose(_recLower(k), v);

  void _setAbsoluteOf(String k, Map<String, JointValue>? v) =>
      _setAbsolute(_recLower(k), v);

  /// Each agent's pose of the frame (the chore engine's [ChoreEngine.
  /// evaluatePoses], after [update] placed the nodes).
  /// forEach: no MapEntry per agent (perf).
  void recordPoses(Map<String, AgentState> states) =>
      states.forEach(recordPose);

  /// [recordPoses] for one agent's [s].
  void recordPose(String agent, AgentState s) {
    final r = _rec(agent);
    _setPose(r, s.pose);
    _setAbsolute(r, s.absolutePose);
  }

  /// The agent was destroyed: its pose and runtime attachment go, so a
  /// same-named agent (another scene's) starts from its own scene data.
  void forget(String agent) {
    final r = _rec(agent);
    _rescan(r.key);
    _setMover(r, null);
    _dropLocation(r);
    _locationVersion++;
    _setPose(r, null);
    _setAbsolute(r, null);
  }

  /// A host applied [info] to [agent]'s node itself (its Location Info key
  /// callback ran): recorded as the current attachment so
  /// [update] doesn't apply the same info again over later moves.

  void noteLocation(String agent, LocationInfo info) {
    final r = _rec(agent);
    _rescan(r.key);
    _setLocation(r, info);
    _locationVersion++;
  }

  /// The agent's current attachment (runtime, else the scene's).
  LocationInfo? parentOf(String agent) {
    final r = _rec(agent);
    if (r.located) return r.location;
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
      // forEach through tear-offs made once, the frame's values in fields
      // (perf: a MapEntry per agent, a closure and an iterator a frame).
      _frameDt = dt;
      _frameStates = states;
      states.forEach(_moveState);
      // A Mover whose agent left the states still drops its transient mix
      // (the movers copied only when one did: _move changes them).
      _anyLeft = false;
      _movers.forEach(_noteLeft);
      _frameStates = const {};
      if (_anyLeft) {
        for (final m in [..._movers.values]) {
          if (!states.containsKey(m.agent) && !moverDisabled(m.agent)) {
            _move(_rec(m.agent), m.agent, null, dt);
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
    _scanProps = props;
    // The agents as they are now: a read can make a view, which the next
    // frame scans. (Rescans asked from here on wait for the next call, as a
    // pass over the whole list would only meet them then.)
    final rescanned = _rescannedNow..clear();
    if (_rescanned.isNotEmpty) {
      _rescanned.forEach(_keepRescanned);
      _rescanned.clear();
    }
    // The list's length now: views a scan below makes wait for the next call.
    final viewedLength = propertyAgents is List<String>
        ? propertyAgents.length
        : 0;
    final viewedNow = propertyAgents is List<String>
        ? null
        : propertyAgents.toList(growable: false);
    states.forEach(_scanState);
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
        for (var i = 0; i < rescanned.length; i++) {
          final agent = rescanned[i];
          if (_viewedNames.contains(agent) && scanned.add(agent)) _scan(agent);
        }
      }
      for (var i = _viewedRead; i < n; i++) {
        final agent = viewed[i];
        _viewedNames.add(agent);
        if (scanned.add(agent)) _scan(agent);
      }
      _viewedRead = n;
    } else {
      for (final agent in viewedNow!) {
        if (scanned.add(agent)) _scan(agent);
      }
    }
    // Reads can make sets (a new view) and so move the clocks: the next
    // frame trusts this scan only if nothing moved while it ran.
    final end = scanStamp?.call();
    _scanStampEnd = end == stamp ? end : null;
    _locationEditsEnd = _locationEdits;
  }

  // The values of [update]'s walks, which its tear-offs read (perf: a
  // closure and an iterator for each walk a frame).
  double _frameDt = 0;
  Map<String, AgentState> _frameStates = const {};
  bool _anyLeft = false;
  PropertyRead _scanProps = _noProps;
  final _rescannedNow = KeptList<String>();
  late final _moveState = _moveStateOf;
  late final _noteLeft = _noteLeftOf;
  late final _scanState = _scanStateOf;
  late final _keepRescanned = _rescannedNow.add;

  static Object? _noProps(String agent, String key) => null;

  void _moveStateOf(String agent, AgentState s) {
    final r = _rec(agent);
    _setPose(r, s.pose);
    _setAbsolute(r, s.absolutePose);
    if (!moverDisabled(agent)) _move(r, agent, s, _frameDt);
  }

  void _noteLeftOf(String _, _MoverState m) {
    if (!_anyLeft && !_frameStates.containsKey(m.agent)) _anyLeft = true;
  }

  void _scanStateOf(String agent, AgentState _) {
    if (_scanned.add(agent)) _scan(agent);
  }

  /// The attachment scan of one agent: its `Scene: Location Info` against
  /// the attachment it has.
  void _scan(String agent) {
    (_scanKeys[lowerName(agent)] ??= []).add(agent);
    var li = LocationInfo.parse(_scanProps(agent, 'Scene: Location Info'));
    if (li == null) return;
    // An attachment agent that doesn't exist: no node is found and the
    // key callback detaches the node to the scene root with the info's
    // transform (see formats/telltale/engine-api/properties.md, "Engine
    // key callbacks from agent setup").
    if (li.attached && !agentExists(li.agent)) li = li.detached;
    final r = _rec(agent);
    final was = r.located ? r.location : _sceneLocation(agent);
    if (li == was) return;
    _setLocation(r, li);
    _locationVersion++;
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

  /// Counts the changes of the runtime attachments, which [parentOf] reads
  /// first.
  int get locationVersion => _locationVersion;
  int _locationVersion = 0;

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
    // The anchor is read in place where the nodes allow it. It holds the
    // same float32 values as the anchor's JointValue, which a moved anchor
    // makes anew.
    if (_anchorInto(agent, _localQ, _localT)) {
      out.setFromTranslationRotationScale(_localT, _localQ, _one);
    } else {
      final v = sceneLocal(agent);
      out.setFromTranslationRotationScale(v.translation, v.rotation, _one);
    }
    final li = parentOf(agent);
    if (li != null && li.attached && depth < 16) {
      final bone =
          li.node == LocationInfo.rootNode || li.node == symbolOf(li.agent)
          ? null
          : li.node;
      // `parent * m` (operator * is clone()..multiply: the same floats).
      while (_parents.length <= depth) {
        // alloc: a longer chain of parents than any before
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

  /// [worldInto]'s parent matrices by depth, its joint matrix and the
  /// parts of an agent's local transform.
  final _parents = <Matrix4>[];
  final _jointScratch = Matrix4.zero();
  final _localQ = Quaternion.identity();
  final _localT = Vector3.zero();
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
    final p =
        pose ??
        (poseOf == null ? _rec(agent).pose : poseOf!(agent)) ??
        const {};
    // The poser holds only these references: the last one made for the
    // agent again while they are the same objects (perf: a poser and a
    // record per ask, several asks per agent a frame).
    final posers = pose == null ? _worldPosers : _posers;
    final had = posers[agent];
    if (had != null && identical(had._sk, sk) && identical(had._pose, p)) {
      return had;
    }
    // A world's pose that moved refills its poser, which spares a poser per
    // animated agent a frame. A caller's pose gets a poser of its own, kept apart
    // from the world's. Asks of both kinds for one agent in a frame would
    // otherwise make a new poser at each turn.
    if (pose == null && had != null) {
      return had
        .._sk = sk
        .._pose = p;
    }
    return posers[agent] = JointPoser._(sk, p);
  }

  /// The posers of the world's poses and of callers' poses, by agent.
  final _worldPosers = <String, JointPoser>{}, _posers = <String, JointPoser>{};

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
