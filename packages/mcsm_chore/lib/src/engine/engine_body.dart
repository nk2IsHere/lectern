// Clips and turns on a part of an agent's body, over what else plays on it.
part of 'engine.dart';

/// A clip on the joints of some of its agent's bone groups. The rest of the
/// body keeps the values of the other chores and clips. Its controller gives
/// the time, the weight and the priority.
class BodyClip extends ClipLayer {
  BodyClip(
    super.agent,
    super.anm,
    super.controller,
    this.groups, {
    super.owned,
    super.scene,
  });

  /// The share of the clip by the skeleton's groups, such as
  /// `{'AG_BodyUpper': 1}`, in the form of a chore resource's include.
  final Map<String, double> groups;
}

/// A turn of joints about an axis, on top of the pose that the chores and
/// clips give. Each joint takes a share of [angle]. The turn counts with the
/// weight of its controller.
class JointTurn extends ClipLayer {
  JointTurn(
    String agent,
    Controller controller, {
    required this.joints,
    required this.shares,
    this.axisX = 0,
    this.axisY = 1,
    this.axisZ = 0,
    super.scene,
  }) : assert(joints.length == shares.length, 'a share for each joint'),
       super(agent, '', controller);

  /// The joints by their names or symbols, and the share of each one.
  final List<String> joints;
  final List<double> shares;

  /// The unit axis in the frame of each joint and the turn in radians. They can
  /// change in each frame.
  double axisX, axisY, axisZ, angle = 0;

  /// Writes the rotation of a joint with [share] into [q].
  void rotationInto(Quaternion q, double share) {
    final half = angle * share / 2, s = libm.sin(half);
    q.setValues(axisX * s, axisY * s, axisZ * s, libm.cos(half));
  }
}

/// A pose of some joints as numbers, over the pose of the chores and clips below
/// it. The joints keep the places that they have at rest. The pose counts with
/// the weight of its controller.
class JointPose extends ClipLayer {
  JointPose(
    String agent,
    Controller controller, {
    required this.joints,
    super.scene,
  }) : rotations = Float64List(4 * joints.length),
       super(agent, '', controller) {
    for (var i = 0; i < joints.length; i++) {
      rotations[4 * i + 3] = 1;
    }
  }

  /// The joints by their names or symbols.
  final List<String> joints;

  /// The rotation of each joint in the frame of its parent as x, y, z and w. They
  /// can change in each frame.
  final Float64List rotations;

  /// Writes the rotation of the joint number [i] into [q].
  void rotationInto(Quaternion q, int i) => q.setValues(
    rotations[4 * i],
    rotations[4 * i + 1],
    rotations[4 * i + 2],
    rotations[4 * i + 3],
  );
}

extension ChoreEngineBody on ChoreEngine {
  /// Adds [layer] to the playing clips. It leaves at the removal of its
  /// controller.
  void addLayer(ClipLayer layer) {
    clipLayers.add(layer);
    _route.changes++;
    layer.controller.onRemoved.add(stopClipFn(layer.controller));
  }

  /// The joints of [agent] that the pose of the root chore [r] reaches.
  GroupMask _rootMask(ChoreInst r, String agent, SkeletonData? sk) {
    final p = r.part;
    return p == null || p.agent != agent
        ? ChoreEngine._noMask
        : _groupMask(p.groups, sk);
  }

  /// The parts of the turn [l] in this frame, or null when it adds nothing.
  _Parts? _turnParts(JointTurn l) {
    final c = l.controller;
    if (!_patchOn(_poseOps, c, _patchLayer)) return null;
    final sk = _skeleton(l.agent);
    final layer = _layer(sk);
    final ops = layer.ops;
    if (!_wantJoints || sk == null || ops == null) return layer.parts();
    final w = c.contribution;
    for (var i = 0; i < l.joints.length; i++) {
      final j = _hostIndex(sk, l.joints[i]);
      if (j == null) continue;
      l.rotationInto(_poseQ, l.shares[i]);
      ops.writeEntry(
        layer.joints,
        j,
        _poseQ,
        _noMove,
        c.priority,
        w,
        1,
        true,
        w,
      );
      final at = ops.lastRecord;
      ops
        ..addPatch(l, null, at, _patchTurn, l.shares[i])
        ..addPatch(c, null, at + 4, _patchWeight, 1)
        ..addPatch(c, null, at + 7, _patchWeight, 1);
    }
    return layer.parts();
  }

  /// The parts of the pose [l] in this frame, or null when it adds nothing.
  _Parts? _poseParts(JointPose l) {
    final c = l.controller;
    if (!_patchOn(_poseOps, c, _patchLayer)) return null;
    final sk = _skeleton(l.agent);
    final layer = _layer(sk);
    final ops = layer.ops;
    if (!_wantJoints || sk == null || ops == null) return layer.parts();
    final w = c.contribution;
    for (var i = 0; i < l.joints.length; i++) {
      final j = _hostIndex(sk, l.joints[i]);
      if (j == null) continue;
      l.rotationInto(_poseQ, i);
      ops.writeEntry(
        layer.joints,
        j,
        _poseQ,
        sk.joints[j].rest.translation,
        c.priority,
        w,
        1,
        false,
        w,
      );
      final at = ops.lastRecord;
      ops
        ..addPatch(l, null, at, _patchPose, i + 0.0)
        ..addPatch(c, null, at + 4, _patchWeight, 1)
        ..addPatch(c, null, at + 7, _patchWeight, 1);
    }
    return layer.parts();
  }
}

final _noMove = Vector3.zero();

// alloc-cold: a snapshot
/// Adds the codecs of the body's layers to [reg].
void _registerBodySnap(SnapRegistry reg) {
  void names(SnapWriter w, ClipLayer o) => w
    ..str(o.agent)
    ..str(o.anm)
    ..ref(o.controller)
    ..boolean(o.owned)
    ..strOrNull(o.scene);
  reg
    ..codec<BodyClip>(
      'chore.BodyClip',
      writeNew: (w, o) {
        names(w, o);
        w.map(o.groups, w.str, w.f64);
      },
      make: (r) {
        final agent = r.str(), anm = r.str(), c = r.ref<Controller>();
        final owned = r.boolean(), scene = r.strOrNull();
        return BodyClip(
          agent,
          anm,
          c,
          r.map(r.str, r.f64),
          owned: owned,
          scene: scene,
        );
      },
    )
    ..codec<JointTurn>(
      'chore.JointTurn',
      writeNew: (w, o) {
        names(w, o);
        w
          ..strs(o.joints)
          ..doubles(o.shares);
      },
      make: (r) {
        final agent = r.str();
        r.str();
        final c = r.ref<Controller>();
        r.boolean();
        final scene = r.strOrNull();
        final joints = r.strs(), shares = r.doubles();
        return JointTurn(
          agent,
          c,
          joints: joints,
          shares: shares,
          scene: scene,
        );
      },
      write: (w, o) => w.doubles([o.axisX, o.axisY, o.axisZ, o.angle]),
      read: (r, o) {
        final d = r.doubles();
        o
          ..axisX = d[0]
          ..axisY = d[1]
          ..axisZ = d[2]
          ..angle = d[3];
      },
    )
    ..codec<JointPose>(
      'chore.JointPose',
      writeNew: (w, o) {
        names(w, o);
        w.strs(o.joints);
      },
      make: (r) {
        final agent = r.str();
        r.str();
        final c = r.ref<Controller>();
        r.boolean();
        final scene = r.strOrNull();
        return JointPose(agent, c, joints: r.strs(), scene: scene);
      },
      write: (w, o) => w.doubles(o.rotations),
      read: (r, o) => o.rotations.setAll(0, r.doubles()),
    );
}
