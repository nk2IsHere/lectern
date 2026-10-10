import 'dart:convert';

/// Text of a slice file. The slice writer encodes UTF-8 (tools/mcsm slice_job).
String sliceText(List<int> bytes) => utf8.decode(bytes);

/// Clips are converted per skeleton (docs/memory/status-sp2c.md), and skeletons
/// share joint names, so a wrong character still binds some channels. The
/// manifest settles it: the clip's `skeleton` must be the agent's.
/// [clip] is the clip GLB's path relative to the slice. Returns an error message,
/// or null when the pair matches.
String? poseSkeletonError(
  Map<String, Object?> manifest,
  String agent,
  String clip,
) {
  final agents = ((manifest['agents'] as List?) ?? const []).cast<Map>();
  final a = agents.where((x) => x['name'] == agent).firstOrNull;
  if (a == null) return 'no agent "$agent" in the slice manifest';
  final want = a['skeleton'] as String?;
  if (want == null) return 'agent "$agent" has no skeleton to pose';
  final assets = ((manifest['assets'] as List?) ?? const []).cast<Map>();
  final asset = assets
      .where(
        (x) =>
            x['kind'] == 'animation' &&
            ((x['outputs'] as List?) ?? const []).contains(clip),
      )
      .firstOrNull;
  if (asset == null) {
    return 'clip $clip is not an animation in the slice manifest';
  }
  final got = asset['skeleton'];
  if (got != want) {
    return 'clip $clip was converted for $got, but agent "$agent" has $want';
  }
  return null;
}
