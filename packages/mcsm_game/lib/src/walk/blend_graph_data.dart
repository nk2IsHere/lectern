// S2's locomotion data: a BlendGraphManager (`.bgm`: the idle clip, the
// free walk's start, loop and stop graphs, steering and lean limits, walk and
// run speed scales) and its BlendGraphs (`.bgh`: entries keyed by one
// parameter, each a clip or chore with correspondence points). Read from the
// slice's typed records (`json/bgm`, `json/bgh`); see formats/s2/
// walk-animator.md "The blend graphs".
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_lua/mcsm_lua.dart' show f32;
import 'package:mcsm_paths/mcsm_paths.dart';

/// One correspondence point: a time in its entry's clip and what happens
/// there (window flags by letter bit: A = 1, B = 2, … G = 64).
final class CorrPoint {
  const CorrPoint({
    required this.flags,
    required this.easeOutStart,
    required this.easeOutEnd,
    required this.easeInStart,
    required this.easeInEnd,
    required this.steering,
    required this.transition,
    required this.time,
  });

  /// mFlags; 8 is a hold point.
  final int flags;
  final int easeOutStart, easeOutEnd, easeInStart, easeInEnd;

  /// 1: steering on ("STICK CONTROL ON"), 2: off.
  final int steering;
  final int transition;
  final double time;

  CorrPoint withTime(double t) => CorrPoint(
    flags: flags,
    easeOutStart: easeOutStart,
    easeOutEnd: easeOutEnd,
    easeInStart: easeInStart,
    easeInEnd: easeInEnd,
    steering: steering,
    transition: transition,
    time: t,
  );
}

/// A graph entry: an animation or a chore, its length and its points.
final class BlendEntry {
  BlendEntry(this.anm, this.chore, this.length, this.points);
  final String? anm, chore;
  final double length;

  /// Sorted by time; of points with one time only the last in the file's
  /// list stays (the engine builds them through a map keyed by time).
  final List<CorrPoint> points;
}

final class BlendGraph {
  BlendGraph({
    required this.name,
    required this.parameter,
    required this.looping,
    required this.dampen,
    required this.timeScale,
    required this.damping,
    required this.entries,
    required this.keys,
  });

  final String name;

  /// The parameter's Symbol (a float key read on the agent).
  final int? parameter;

  /// mBlendGraphType 0 (eBlendgraph_Looping).
  final bool looping;
  final bool dampen;
  final double timeScale;
  final List<double> damping;
  final List<BlendEntry> entries;

  /// The trailing `KeyframedValue<int>`: parameter value → entry index.
  final List<(double, int)> keys;

  static BlendGraph parse(String name, Map root) {
    double d(Object? v) => f32((v as num).toDouble());
    int i(Object? v) => (v as num).toInt();
    final params = (root['mParameters'] as List?) ?? const [];
    final entries = <BlendEntry>[];
    for (final e in (root['mEntries'] as List).cast<Map>()) {
      final aoc = e['mAnimOrChore'] as Map;
      String? file(String k) => (aoc[k] as Map?)?['file'] as String?;
      final byTime = <double, CorrPoint>{};
      for (final c in (e['mCorrespondencePoints'] as List).cast<Map>()) {
        final t = d(c['mfTime']);
        byTime[t] = CorrPoint(
          flags: i(c['mFlags']),
          easeOutStart: i(c['mEaseOutStartFlags']),
          easeOutEnd: i(c['mEaseOutEndFlags']),
          easeInStart: i(c['mEaseInStartFlags']),
          easeInEnd: i(c['mEaseInEndFlags']),
          steering: i(c['mSteeringFlags']),
          transition: i(c['mTransitionFlags']),
          time: t,
        );
      }
      final pts = byTime.values.toList()
        ..sort((a, b) => a.time.compareTo(b.time));
      entries.add(
        BlendEntry(
          file('mhAnim'),
          file('mhChore'),
          d(e['mfAnimOrChoreLength']),
          pts,
        ),
      );
    }
    final keys = <(double, int)>[];
    final kv = ((root[r'$extra'] as Map?)?['keys'] as Map?)?['mSamples'];
    for (final k in (kv as List? ?? const []).cast<Map>()) {
      keys.add((d(k['mTime']), i(k['mValue'])));
    }
    final type = root['mBlendGraphType'];
    return BlendGraph(
      name: name,
      parameter: params.isEmpty
          ? null
          : BigInt.parse(
              (params.first as Map)[r'$sym'] as String,
              radix: 16,
            ).toSigned(64).toInt(),
      looping: (type is Map ? type['mVal'] : type) == 0,
      dampen: root['mDampen'] == true,
      timeScale: d(root['mfTimeScale'] ?? 1),
      damping: [for (final v in root['mDampeningConstants'] as List) d(v)],
      entries: entries,
      keys: keys,
    );
  }
}

final class BlendGraphManager {
  BlendGraphManager({
    required this.transitionTime,
    required this.idleAnm,
    required this.start,
    required this.loop,
    required this.stop,
    required this.headTurn,
    required this.maxSteer,
    required this.minSteer,
    required this.maxLean,
    required this.minLean,
    required this.walkScale,
    required this.runScale,
  });

  final double transitionTime;
  final String? idleAnm;
  final BlendGraph? start, loop, stop;
  final bool headTurn;

  /// mfMax/MinManualSteeringVelocityInDegrees, degrees a second.
  final double maxSteer, minSteer;

  /// mfMax/MinLeanInPercentVelocity, lean percent a second.
  final double maxLean, minLean;
  final double walkScale, runScale;

  /// Loads `json/bgm/<name>.json` and its graphs from [root] (a slice
  /// directory); null when the slice lacks it.
  static BlendGraphManager? load(String root, String name) {
    Map? rec(String kind, String file) {
      final f = File(sliceFile(root, 'json/$kind/$file.json'));
      if (!f.existsSync()) return null;
      return (jsonDecode(f.readAsStringSync()) as Map)['root'] as Map;
    }

    final m = rec('bgm', name);
    if (m == null) return null;
    double d(String k) => f32((m[k] as num).toDouble());
    BlendGraph? graph(String k) {
      final file = (m[k] as Map?)?['file'] as String?;
      if (file == null) return null;
      final g = rec('bgh', file);
      return g == null ? null : BlendGraph.parse(file, g);
    }

    final idle = m['mIdleAnimOrChore'] as Map?;
    return BlendGraphManager(
      transitionTime: d('mfTransitionTime'),
      idleAnm: (idle?['mhAnim'] as Map?)?['file'] as String?,
      start: graph('mhFreewalkStartGraph'),
      loop: graph('mhFreewalkLoopGraph'),
      stop: graph('mhFreewalkStopGraph'),
      headTurn: m['mbUseAlgorithmicHeadTurn'] == true,
      maxSteer: d('mfMaxManualSteeringVelocityInDegrees'),
      minSteer: d('mfMinManualSteeringVelocityInDegrees'),
      maxLean: d('mfMaxLeanInPercentVelocity'),
      minLean: d('mfMinLeanInPercentVelocity'),
      walkScale: d('mfWalkSpeedScale'),
      runScale: d('mfRunSpeedScale'),
    );
  }
}
