// The Location Info mixer.
part of 'mixer.dart';

/// `Scene: Location Info` values (`AnimationMixer<LocationInfo>`) [ORACLE
/// ep108 adv_snowyVillage obj_bookOpenable].
class LocationOps extends StepOps<Object?> {
  const LocationOps();
}

/// The Location Info mixer: live entries grouped by priority from the
/// lowest up (the walk order is [INF] from the oracle's results); a group's
/// value is its last entry's at the group's largest weight, and its masks
/// end the walk once a full group leaves under 1e-5 of the additive. The
/// result is the last full group walked, else the last group walked, so a
/// chore fading in takes the attachment only at full weight, and a
/// lower-priority entry keyed `additive` 1 (mask 0) keeps it against every
/// chore above. The other groups' world-placement blend is not modelled
/// (S1's props under two such controllers have a mover that sets the node's
/// local transform anyway). See formats/telltale/chore-mixing.md,
/// "Location Info" [ORACLE ep108 adv_snowyVillage use_Slab].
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
  if (sorted.isEmpty) {
    return _madeParts<Object?>(false, null, 0, false, null, 1);
  }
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
  return _madeParts<Object?>(
    true,
    hasFull ? full : value,
    maxW,
    false,
    null,
    remA,
  );
}
