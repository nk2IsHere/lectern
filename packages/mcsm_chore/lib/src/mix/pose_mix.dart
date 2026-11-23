// Whole-pose mixing and axis-angle rotations.
part of 'mixer.dart';

/// One skeleton pose input: a value per joint (null where the entry has none)
/// and an optional per-bone weight mask (resource groups, §7).
class PoseEntry {
  PoseEntry(
    this.pose, {
    this.priority = 0,
    this.weight = 1,
    this.additiveMix = 1,
    this.additive = false,
    this.boneMask,
  });
  final List<JointValue?> pose;
  final int priority;
  final double weight, additiveMix;
  final bool additive;
  final List<double>? boneMask;
}

/// Mixes a pose joint by joint with weight × mask[j] (INFERRED to follow the
/// float mixer, §6).
List<JointValue> mixPose(List<PoseEntry> entries, List<JointValue> rest) => [
  for (var j = 0; j < rest.length; j++)
    mixValues(
      [
        for (final e in entries)
          if (j < e.pose.length && e.pose[j] != null)
            MixEntry(
              e.pose[j]!,
              priority: e.priority,
              weight: e.weight * (e.boneMask?[j] ?? 1),
              additiveMix: e.additiveMix,
              additive: e.additive,
            ),
      ],
      rest[j],
      const JointOps(),
    ),
];

/// vector_math's `Quaternion.axisAngle`, with sin and cos from prismarine_math (the
/// same bits on every platform).
Quaternion quatAxisAngle(Vector3 axis, double radians) =>
    _axisAngleInto(Quaternion(0, 0, 0, 0), axis, radians);

Quaternion _axisAngleInto(Quaternion out, Vector3 axis, double radians) {
  final len = axis.length;
  if (len == 0.0) return out..setValues(0, 0, 0, 0);
  final halfSin = libm.sin(radians * 0.5) / len;
  return out..setValues(
    axis.x * halfSin,
    axis.y * halfSin,
    axis.z * halfSin,
    libm.cos(radians * 0.5),
  );
}
