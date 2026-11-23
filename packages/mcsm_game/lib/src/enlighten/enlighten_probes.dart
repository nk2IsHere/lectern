// The probe-lit agents' probe SH (formats/s2/enlighten.md "Probe
// consumers"): Minecraft2.exe's draw of a probe-lit mesh locates one point of
// the object in the scene's probe mesh, after the frame's Enlighten update,
// and adds to the object's own ambient block the probe file's own SH for the
// light quality level, then the interpolated Enlighten probe solve of that
// frame; the renderer does the adding.
import 'dart:typed_data';

import 'package:mcsm_enlighten/mcsm_enlighten.dart';
import 'package:mcsm_math/ucrt.dart' as ucrt;
import 'package:prismarine_snap/prismarine_snap.dart';

import '../look/drawn_agents.dart';

/// One probe-lit agent's lookup as its draws keep it from frame to frame.
final class EnlightenProbeLit {
  final lookup = EnlightenProbeLookup();

  /// The point it was last located at (in the probe mesh's frame).
  final last = Float32List(3);
  bool located = false;

  /// The frame [sh] was taken in, and [sh]: the probe file's SH (twelve
  /// floats: R, G, B × the four L1 coefficients, as BufferLightAmbient lays
  /// them out), then the Enlighten probes' (zeros while Enlighten is off).
  int frame = -1;
  final sh = Float32List(24);

  void dispose() => lookup.dispose();
}

final _point = Float64List(3);

/// [lits] into a snapshot: per agent, in name order, the point it was last
/// located at, the lookup (its tetrahedron, the walk's next start, and the
/// weights) and the SH kept, whose file part moves only past 1e-6; a
/// restored session's lookups then walk from where the original's were.
void snapWriteProbes(SnapWriter w, Map<String, EnlightenProbeLit> lits) {
  final names = lits.keys.toList()..sort();
  w.int_(names.length);
  for (final n in names) {
    final l = lits[n]!;
    w
      ..str(n)
      ..boolean(l.located)
      ..doubles(l.last)
      ..bytes(l.lookup.state)
      ..doubles(l.sh);
  }
}

/// The lookups [snapWriteProbes] wrote, each taken again on its next draw.
Map<String, EnlightenProbeLit> snapReadProbes(SnapReader r) {
  final out = <String, EnlightenProbeLit>{};
  for (var n = r.int_(); n > 0; n--) {
    final l = out[r.str()] = EnlightenProbeLit()..located = r.boolean();
    l.last.setAll(0, r.doubles());
    l.lookup.state = r.bytes();
    l.sh.setAll(0, r.doubles());
  }
  return out;
}

// alloc-cold: once per probe-lit agent of a scene
EnlightenProbeLit _newLit(Map<String, EnlightenProbeLit> lits, String agent) =>
    lits[agent] = EnlightenProbeLit();

/// A scene's probe file SH set for the light quality level (V × 12 i16) and
/// its tetrahedron count, for [probeShOf].
typedef ProbeFileSet = ({Int16List sh, int tetrahedra});

/// [agent]'s probe SH for frame [frame] ([EnlightenProbeLit.sh]): its
/// draw's sample point ([DrawnAgents.probePoint]) in the probe mesh's
/// frame, located again when it moved by more than 0.001 (squared) since
/// the last lookup or on the first; then [file]'s SH at the lookup
/// ([_fileSH]) and, with [enlighten], probe set 0's interpolated SH of the
/// frame's solve (the set an envTileName of 0 names: every shipped one).
/// Null when the point is unknown (formats/s2/enlighten.md "Probe
/// consumers").
Float32List? probeShOf(
  EnlightenScene solver,
  Map<String, EnlightenProbeLit> lits,
  DrawnAgents drawn,
  String agent,
  int frame, {
  ProbeFileSet? file,
  bool enlighten = true,
}) {
  final lit = lits[agent] ?? _newLit(lits, agent);
  if (lit.frame == frame) return lit.sh;
  if (!drawn.probePoint(agent, _point)) return null;
  // The probe mesh's frame is taken as the world's: the probe file's owner
  // stands at the origin in every scene seen. [INF]
  final x = ucrt.r32(_point[0]),
      y = ucrt.r32(_point[1]),
      z = ucrt.r32(_point[2]);
  final l = lit.last;
  final dx = ucrt.r32(l[0] - x), dy = ucrt.r32(l[1] - y);
  final dz = ucrt.r32(l[2] - z);
  final d2 = ucrt.r32(
    ucrt.r32(ucrt.r32(dy * dy) + ucrt.r32(dx * dx)) + ucrt.r32(dz * dz),
  );
  if (!lit.located || d2 > ucrt.r32(0.001)) {
    solver.probeLocate(lit.lookup, x, y, z);
    l
      ..[0] = x
      ..[1] = y
      ..[2] = z;
    lit.located = true;
  }
  if (file != null) _fileSH(lit, file);
  if (enlighten) {
    lit.sh.setAll(12, solver.probeSH(0, lit.lookup));
  } else {
    for (var i = 12; i < 24; i++) {
      lit.sh[i] = 0;
    }
  }
  lit.frame = frame;
  return lit.sh;
}

/// The probe file's SH at [lit]'s lookup into its first twelve floats: per
/// corner of the tetrahedron its probe's twelve i16 × 4/32767, squared with
/// their sign, × max(weight, 0), summed in corner order in float32 (zeros
/// outside the mesh's tetrahedra); a value moves only when it differs by
/// more than 1e-6 from the one kept (formats/s2/lighting.md "Light
/// probes").
void _fileSH(EnlightenProbeLit lit, ProbeFileSet file) {
  final acc = _acc;
  for (var c = 0; c < 12; c++) {
    acc[c] = 0;
  }
  final l = lit.lookup, set = file.sh;
  final t = l.tetrahedron;
  if (t >= 0 && t < file.tetrahedra) {
    for (var k = 0; k < l.count; k++) {
      final wk = l.weight(k);
      final w = wk >= 0 ? wk : 0.0;
      final at = 12 * l.corner(k);
      if (at + 12 > set.length) continue;
      for (var c = 0; c < 12; c++) {
        final v = ucrt.r32(set[at + c] * _shScale);
        final sq = ucrt.r32(v * v);
        acc[c] = ucrt.r32(acc[c] + ucrt.r32((v >= 0 ? sq : -sq) * w));
      }
    }
  }
  final keep = lit.sh;
  for (var c = 0; c < 12; c++) {
    final o = keep[c], n = acc[c];
    if (n < ucrt.r32(o - _eps) || n > ucrt.r32(o + _eps)) keep[c] = n;
  }
}

final _acc = Float32List(12);

/// 4/32767 and 1e-6 as the exe's float constants (bits 0x39000100,
/// 0x358637bd).
final double _shScale = _bits(0x39000100), _eps = _bits(0x358637bd);

double _bits(int b) => (Uint32List(1)..[0] = b).buffer.asFloat32List()[0];
