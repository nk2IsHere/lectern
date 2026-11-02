// Mixer entries and how each value type blends.
part of 'mixer.dart';

/// One input of a value mixer: a resource's value under its controller
/// (research/2026-10-10/sp3/REPORT-chores.md §5–6).
class MixEntry<T> {
  MixEntry(
    this.value, {
    this.priority = 0,
    this.weight = 1,
    this.additiveMix = 1,
    this.additive = false,
    double? maskWeight,
  }) : maskWeight = maskWeight ?? weight;
  T value;
  int priority;

  /// The controller's effective contribution.
  double weight;

  /// The weight its mask applies with: the entry's own (mask · contribution
  /// · parent), which for a nested mixer's main is its bone mask, not the
  /// covered weight (REPORT-transform-values: `1 + (r.additiveMix ·
  /// ctrl.additiveMix − 1) · w`).
  double maskWeight;

  /// The controller's 1 − `additive(t)`: an entry masks lower additive layers
  /// by 1 − (1 − additiveMix)·weight.
  double additiveMix;

  /// The value is a delta (value flag 0x10000), applied after the pose.
  bool additive;
}

/// How a value type blends. Additive deltas are scaled, accumulated, then
/// applied once to the mixed value (SklNode::Update takes pose and additive
/// pose separately, 0x68c960).
abstract class MixOps<T> {
  const MixOps();

  /// Σ wᵢ·vᵢ for weights that sum to 1.
  T weightedSum(List<(T, double)> items);

  /// `weightedSum([(v, w)])`; an override must give the same result (perf:
  /// without the list).
  T weighted1(T v, double w) => weightedSum([(v, w)]);

  /// `weightedSum([(a, wa), (b, wb)])`, likewise.
  T weighted2(T a, double wa, T b, double wb) =>
      weightedSum([(a, wa), (b, wb)]);

  /// `weighted1(weighted1(v, w1), w2)`; an override must give the same
  /// result (perf: without the intermediate value).
  T weighted1Twice(T v, double w1, double w2) =>
      weighted1(weighted1(v, w1), w2);
  T lerp(T a, T b, double t);
  T get additiveIdentity;
  T scaleAdditive(T delta, double w);
  T combineAdditive(T acc, T delta);
  T applyAdditive(T base, T acc);

  /// Non-numeric values don't blend: the top entry wins.
  bool get stepped => false;
}

class FloatOps extends MixOps<double> {
  const FloatOps();
  @override
  double weightedSum(List<(double, double)> items) =>
      items.fold(0.0, (s, i) => s + i.$1 * i.$2);
  @override
  double weighted1(double v, double w) => 0.0 + v * w;
  @override
  double weighted2(double a, double wa, double b, double wb) =>
      0.0 + a * wa + b * wb;
  @override
  double lerp(double a, double b, double t) => a + (b - a) * t;
  @override
  double get additiveIdentity => 0;
  @override
  double scaleAdditive(double delta, double w) => delta * w;
  @override
  double combineAdditive(double acc, double delta) => acc + delta;
  @override
  double applyAdditive(double base, double acc) => base + acc;
}

/// Strings, bools, symbols, handles: values that don't blend. [topGroup]
/// picks the mixer: false is the String/bool one (the half rule,
/// [_stepParts]); true the `Handle<T>` one, where the highest live priority
/// group wins at any weight.
class StepOps<T> extends MixOps<T> {
  const StepOps({this.topGroup = false});

  /// `AnimationMixer<Handle<T>>::ComputeValue` (the template family at
  /// 0x8f0cb0–0x90ca51, e.g. 0x8f16b0): per priority group the last live
  /// entry (weight > 1e-5) at the group's largest weight, a group above
  /// 0.99999 ends the walk, and the result is the highest group's value
  /// (0x8f1c43–0x8f1d05 overwrites from the lowest group up), with no
  /// weight test; the output weight is the largest group weight. [EXE;
  /// ORACLE 2026-11-01, Wine oracle: Ep106 clues `cs_outroInvestigation_1`'s
  /// master, the nested `cs_portraits_1_toEMBED` (priority 1000) brings
  /// its "Lens - Current Lens" lens_100mm over the outer chore's lens_70mm
  /// (priority 10, weight 1) at master 6.90127, weight 0.1, three
  /// hundredths of a millisecond into its contribution ramp.]
  final bool topGroup;

  @override
  bool get stepped => true;
  @override
  T weightedSum(List<(T, double)> items) => items.first.$1;
  @override
  T lerp(T a, T b, double t) => t < 0.5 ? a : b;
  @override
  T get additiveIdentity => throw UnsupportedError('stepped values');
  @override
  T scaleAdditive(T delta, double w) => delta;
  @override
  T combineAdditive(T acc, T delta) => delta;
  @override
  T applyAdditive(T base, T acc) => base;
}
