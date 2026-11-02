// The Location Info mixer.
part of 'mixer.dart';

/// `Scene: Location Info` values (`AnimationMixer<LocationInfo>`, vtable
/// 0xc60e84, ComputeValue 0x92d470 through 0x931fb0). [EXE; ORACLE
/// 2026-11-02, Wine oracle, ep108a: Ep108 snowy village, obj_bookOpenable
/// under Slab's free walk and the gladiator journal idle]
class LocationOps extends StepOps<Object?> {
  const LocationOps();
}

/// The Location Info mixer (0x92d470) as the exe behaves [ORACLE]: the
/// live entries are walked by priority from the lowest up (ties in
/// insertion order; the walk order is INFERRED from the results below, the
/// code reading of the list order is open), grouped by priority; a group's value is its last entry's (0x402770 per entry), at
/// the group's largest weight. Each entry's mask, 1 − (1 − additiveMix) ·
/// weight (0x92db24), is min'd into its group's; closing a group multiplies
/// the remaining additive by it (0x92d5d8), and a group above 0.99999 ends
/// the walk once that remainder is under 1e-5 (0x92d894). The result is the
/// last full group (weight above 0.99999) walked, or the last group walked
/// when none is full (0x92de1e–0x92de4e copies it, attachment and all; the
/// others only blend their world placement into it, 0x92dec0–0x92e136, not
/// modelled: S1's props under two Location Info controllers have a mover
/// that sets the node's local transform anyway). A higher chore fading in
/// takes the attachment only at full weight: the gladiator idle at
/// priority 5 over the Slab book idle at 0 leaves the book on Slab at
/// contributions 0.1–0.9 (its placement moved by under 6 cm) and detaches
/// it at 1 [ORACLE 2026-11-02, data/evidence/ep108a/scripts/exe-bookexp6.txt].
/// So a dialog's crossfade into a clone of its chore keeps the old
/// instance's attachments until the clone is full (Ep106 swamp
/// skeletonArrowDodge's arrows, Ep105 jungle stopClosingDoors' sword).
///
/// So a lower-priority chore whose resource keys `additive` 1 (mask 0)
/// holds a prop's attachment against every chore above it: Ep108's free
/// walk keeps Lukas's journal in Slab's hands under the use_Slab blocker's
/// `skM1_idle_gladiatorHoldsLukasJournal`, whose clip attaches it to
/// "GladiatorMaleA" (no such agent; the port had detached it to the scene
/// origin, run 20261101-195923 dumps 8, 9). The exe: the idle played over
/// the free walk at priority −999, −500 or 0 (even with the free walk at
/// contribution 0.3, or a live GladiatorMaleA agent) leaves the book on
/// Slab; at −1000 (one group, the idle last) or alone it detaches it; over
/// a top-level Slab book idle (no additive) at 0 the higher one wins either
/// way round.
MixParts<Object?> _locationParts(List<MixEntry<Object?>> entries) {
  // Live entries by priority ascending, ties in insertion order.
  final sorted = <MixEntry<Object?>>[];
  for (final e in entries) {
    if (!(e.weight >= 1e-5) || e.additive) continue;
    var i = sorted.length;
    sorted.add(e);
    while (i > 0 && sorted[i - 1].priority > e.priority) {
      sorted[i] = sorted[i - 1];
      i--;
    }
    sorted[i] = e;
  }
  if (sorted.isEmpty) return MixParts.none();
  Object? value, full;
  var hasFull = false;
  var weight = 0.0, maxW = 0.0, remA = 1.0;
  for (var start = 0, end = 0; start < sorted.length; start = end) {
    final p = sorted[start].priority;
    end = start;
    var w = 0.0, mask = 1.0;
    Object? v;
    while (end < sorted.length && sorted[end].priority == p) {
      final e = sorted[end++];
      w = math.max(w, e.weight);
      mask = math.min(mask, 1 - (1 - e.additiveMix) * e.maskWeight);
      v = e.value;
    }
    value = v;
    weight = math.min(1.0, w);
    if (weight > 0.99999) {
      full = v;
      hasFull = true;
    }
    maxW = math.max(maxW, weight);
    remA *= mask;
    if (weight > 0.99999 && remA < 1e-5) break;
  }
  return MixParts._(true, hasFull ? full : value, maxW, false, null, remA);
}
