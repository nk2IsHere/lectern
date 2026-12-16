// The poses pass's per-binding lookups: each animation binding's group mask
// and the row of its clip's plan in the pose store.
part of 'engine.dart';

/// The row of an animation binding's plan in the pose store's asset
/// tables, and the clip, skeleton, group mask and mirror table that it is
/// of.
final class _PlanRef {
  _PlanRef(this.clip, this.skeleton, this.mask, this.mirror, this.row);

  final Clip clip;
  final SkeletonData skeleton;
  final GroupMask mask;
  final List<int>? mirror;
  final int row;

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

  /// The row of [b]'s plan of [clip] over [sk] under [gm] and [mirror],
  /// kept on the binding while they hold.
  int _planOf(
    ResourceBinding b,
    PoseAssets assets,
    Clip clip,
    SkeletonData sk,
    GroupMask gm,
    List<int>? mirror,
  ) {
    final had = b.posePlan;
    if (had is _PlanRef && had.holds(clip, sk, gm, mirror)) return had.row;
    return _newPlanRef(b, assets, clip, sk, gm, mirror);
  }

  // alloc-cold: once per binding, clip and skeleton
  int _newPlanRef(
    ResourceBinding b,
    PoseAssets assets,
    Clip clip,
    SkeletonData sk,
    GroupMask gm,
    List<int>? mirror,
  ) {
    final row = assets.plan(clip, sk, gm, mirror);
    b.posePlan = _PlanRef(clip, sk, gm, mirror, row);
    return row;
  }
}
