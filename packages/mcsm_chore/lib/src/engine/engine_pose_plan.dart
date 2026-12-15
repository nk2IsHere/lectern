// The poses pass's flat per-binding tables: each animation binding's clip
// joints for its skeleton and group mask, made once and read by index.
part of 'engine.dart';

/// An animation binding's clip joints for one skeleton, group mask and
/// mirroring, the pose layer's first and then the additive layer's. Per
/// joint it holds the skeleton joint it writes (−1 when it writes none),
/// its mask weight and whether it samples mirrored, and two key search
/// hints. [maskJoints] are the joints the clip does not animate that the
/// mask reaches, with their weights in [maskWeights], for the identity
/// entries of an additive mask.
final class _PosePlan {
  _PosePlan(
    this.clip,
    this.skeleton,
    this.mask,
    this.mirror,
    this.joints,
    this.poseCount,
    this.target,
    this.weight,
    this.mirrored,
    this.hints,
    this.maskJoints,
    this.maskWeights,
  );

  final Clip clip;
  final SkeletonData skeleton;
  final GroupMask mask;
  final List<int>? mirror;
  final List<ClipJoint> joints;
  final int poseCount;
  final Int32List target;
  final Float64List weight;
  final Uint8List mirrored;
  final Int32List hints;
  final Int32List maskJoints;
  final Float64List maskWeights;

  bool holds(Clip c, SkeletonData sk, GroupMask m, List<int>? mi) =>
      identical(clip, c) &&
      identical(skeleton, sk) &&
      identical(mask, m) &&
      identical(mirror, mi);
}

extension _ChorePosePlans on ChoreEngine {
  /// [b]'s group mask over [sk], kept on the binding while [sk] holds.
  GroupMask _bindingMask(ResourceBinding b, SkeletonData? sk) {
    final include = b.resource.groupInclude;
    if (include.isEmpty) return const GroupMask(false, null);
    if (b.maskMade && identical(b.maskSkeleton, sk)) {
      return b.mask! as GroupMask;
    }
    final m = _groupMask(include, sk);
    b
      ..mask = m
      ..maskSkeleton = sk
      ..maskMade = true;
    return m;
  }

  /// [b]'s plan of [clip] over [sk] under [gm] and [mirror], kept on the
  /// binding while they hold.
  _PosePlan _posePlanOf(
    ResourceBinding b,
    Clip clip,
    SkeletonData sk,
    GroupMask gm,
    List<int>? mirror,
  ) {
    final had = b.posePlan;
    if (had is _PosePlan && had.holds(clip, sk, gm, mirror)) return had;
    final p = _newPosePlan(clip, sk, gm, mirror);
    b.posePlan = p;
    return p;
  }

  // alloc-cold: once per binding, clip and skeleton
  _PosePlan _newPosePlan(
    Clip clip,
    SkeletonData sk,
    GroupMask gm,
    List<int>? mirror,
  ) {
    final (pose, add) = clip.bind(sk, sk.indexOfFn);
    final joints = [...pose, ...add];
    final n = joints.length;
    final target = Int32List(n);
    final weight = Float64List(n);
    final mirrored = Uint8List(n);
    final weights = gm.weights;
    final count = sk.joints.length;
    for (var i = 0; i < n; i++) {
      final cj = joints[i];
      var j = cj.joint;
      if (mirror != null && cj.mirrors) {
        mirrored[i] = 1;
        j = mirror[j];
        // −1: no mirror bone in this skeleton, the value is dropped.
        if (j < 0 || j >= count) {
          target[i] = -1;
          continue;
        }
      }
      final mw = weights?[j] ?? 1.0;
      target[i] = mw <= 0 ? -1 : j;
      weight[i] = mw;
    }
    final animated = _animatedJoints(clip, sk, pose, add);
    final maskJoints = <int>[];
    final maskWeights = <double>[];
    for (var j = 0; j < count; j++) {
      if (animated[j]) continue;
      final mw = weights?[j] ?? 1.0;
      if (mw <= 0) continue;
      maskJoints.add(j);
      maskWeights.add(mw);
    }
    return _PosePlan(
      clip,
      sk,
      gm,
      mirror,
      joints,
      pose.length,
      target,
      weight,
      mirrored,
      Int32List(2 * n),
      Int32List.fromList(maskJoints),
      Float64List.fromList(maskWeights),
    );
  }

  /// The joint entries of [b]'s clip by [plan] into [jl], at contribution
  /// [w]: each joint's sample at the binding's time, then, under an
  /// additive mask, the identity entries that carry the mask.
  void _addPlanEntries(
    _PosePlan plan,
    ResourceBinding b,
    JointLayer jl,
    double w,
  ) {
    final f = _frame;
    final clip = plan.clip, sk = plan.skeleton;
    final t = b.time, pri = b.controller.priority, am = b.additiveMix;
    final joints = plan.joints, target = plan.target, weight = plan.weight;
    final mirrored = plan.mirrored, hints = plan.hints;
    final poseCount = plan.poseCount;
    for (var i = 0; i < joints.length; i++) {
      final j = target[i];
      if (j < 0) continue;
      final additive = i >= poseCount;
      final int slot;
      if (mirrored[i] != 0) {
        final v = clip.sampleMirrored(
          joints[i].name,
          sk.joints[j].name,
          t,
          additive: additive,
        );
        if (v == null) continue;
        slot = f.load(v);
      } else {
        slot = clip.sampleJointSlot(joints[i], t, additive, f, hints, 2 * i);
      }
      final ew = w * weight[i];
      f.addEntry(jl, j, slot, pri, ew, am, additive, ew);
    }
    // A resource whose `additive` curve is above 0 masks the lower groups'
    // additive layers on every bone its group mask reaches, not only on the
    // bones its clip animates: w[bone] = bone mask · contribution · wParent
    // (see formats/telltale/chore-mixing.md, "Additive masks") [ORACLE ep105
    // use_reggie_5]. The bones the clip lacks get an additive identity entry
    // that only carries the mask.
    if (am < 1 - 1e-6 && w >= 1e-5) {
      final mj = plan.maskJoints, mw = plan.maskWeights;
      for (var k = 0; k < mj.length; k++) {
        final ew = w * mw[k];
        f.addEntry(
          jl,
          mj[k],
          f.load(ChoreEngine._maskIdentity),
          pri,
          ew,
          am,
          true,
          ew,
        );
      }
    }
  }
}
