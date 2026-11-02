import '../slice/slice_index.dart';

/// What a resource's `mResourceGroupInclude` does to its values on one agent.
class GroupMask {
  const GroupMask(this.drop, this.weights);

  /// The value is not added to the agent.
  final bool drop;

  /// Per-joint weights, or null when every joint is at 1 (no mask).
  final List<double>? weights;
}

/// Resource groups (see formats/telltale/chore-mixing.md, "Priority mixers
/// and bone groups"): with a non-empty [include],
/// each bone gets w = clamp(Σ_g include_g · membership_g, 0, 1). All 0 drops
/// the value; all 1 is no mask; anything else is a mask. A non-empty include
/// on an agent without a skeleton drops its values.
GroupMask groupMask(Map<String, double> include, SkeletonData? skeleton) {
  if (include.isEmpty) return const GroupMask(false, null);
  if (skeleton == null) return const GroupMask(true, null);
  final w = [
    for (final j in skeleton.joints)
      include.entries
          .fold(0.0, (s, e) => s + e.value * (j.resourceGroups[e.key] ?? 0))
          .clamp(0.0, 1.0),
  ];
  if (w.every((x) => x == 0)) return const GroupMask(true, null);
  if (w.every((x) => x == 1)) return const GroupMask(false, null);
  return GroupMask(false, w);
}
