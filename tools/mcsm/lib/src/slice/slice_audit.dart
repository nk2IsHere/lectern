import 'package:mcsm_convert/mcsm_convert.dart';

/// The slice's clip census (`audit.json`): every (animation, skeleton) the
/// game can play — as far as the slice's data says: chores' agents, the
/// Lua-named chores (prop callbacks bind their `default`), what agents'
/// props name (base layers with their Idle Agent Remap, AnimOrChore keys,
/// look-at axes), lipsync — that the slice has no clip for:
///
/// - **agent runtime-only / not in its scene**: [gaps], plays whose agent
///   the walk could not find (Lua picks it at run time), so no skeleton;
/// - **conversion failed**: a bound clip whose conversion threw;
/// - **output missing**: a converted clip whose file isn't there.
///
/// Gaps group by (animation, agent or skeleton, reason), their vias listed.
Map<String, Object?> sliceClipAudit({
  required List<ClipGap> gaps,
  required List<Map<String, Object?>> assets,
  required bool Function(String rel) exists,
}) {
  final out = <String, Map<String, Object?>>{};
  void add(
    String anm,
    String? agent,
    String? skeleton,
    String reason,
    Iterable<String> via,
  ) {
    final k =
        '${anm.toLowerCase()}|${agent?.toLowerCase()}|'
        '${skeleton?.toLowerCase()}|$reason';
    final g = out.putIfAbsent(
      k,
      () => {
        'animation': anm,
        'agent': agent,
        'skeleton': skeleton,
        'reason': reason,
        'via': <String>[],
      },
    );
    (g['via'] as List<String>).addAll(via);
  }

  for (final g in gaps) {
    add(g.animation, g.agent, null, g.reason, [g.via]);
  }
  for (final a in assets) {
    if (a['kind'] != 'animation') continue;
    final via = [...(a['via'] as List? ?? const []).cast<String>()];
    final skl = a['skeleton'] as String?;
    final src = a['source'] as String;
    if (a['status'] != 'converted') {
      add(src, null, skl, 'conversion failed: ${a['error']}', via);
    } else if ((a['outputs'] as List? ?? const []).cast<String>().any(
      (o) => !exists(o),
    )) {
      add(src, null, skl, 'output missing', via);
    }
  }
  final list = out.values.toList()
    ..sort(
      (a, b) => '${a['animation']}|${a['agent'] ?? a['skeleton']}'
          .toLowerCase()
          .compareTo(
            '${b['animation']}|${b['agent'] ?? b['skeleton']}'.toLowerCase(),
          ),
    );
  final byReason = <String, int>{};
  for (final g in list) {
    final r = g['reason'] as String;
    final c = r.contains('runtime-only')
        ? 'agent runtime-only'
        : r.startsWith('not in scene')
        ? 'agent not in its scene'
        : r.startsWith('conversion failed')
        ? 'conversion failed'
        : r;
    byReason[c] = (byReason[c] ?? 0) + 1;
  }
  return {'count': list.length, 'byReason': byReason, 'gaps': list};
}
