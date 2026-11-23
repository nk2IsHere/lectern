import 'dart:typed_data';

import 'package:mcsm_game/src/enlighten/enlighten_probes.dart';
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:test/test.dart';

/// The probe-lit agents' lookups go into S2 snapshots (formats/s2/
/// enlighten.md "Probe consumers"): a restored session's lookup walks from
/// the tetrahedron the original's had reached, and keeps the file SH its
/// 1e-6 rule holds, so its next frames are the original's.
void main() {
  test('a probe lookup comes back from a snapshot as it was', () {
    final lit = EnlightenProbeLit()
      ..located = true
      ..frame = 41;
    lit.last.setAll(0, [1.5, -2.25, 30.125]);
    final state = Uint8List(lit.lookup.state.length);
    ByteData.sublistView(state)
      ..setInt32(0, 7, Endian.little)
      ..setFloat32(4, 0.25, Endian.little)
      ..setUint32(20, 12, Endian.little)
      ..setUint32(36, 4, Endian.little);
    lit.lookup.state = state;
    for (var i = 0; i < 24; i++) {
      lit.sh[i] = i / 7;
    }
    final w = SnapWriter(SnapRegistry());
    snapWriteProbes(w, {'Jesse': lit});
    final back = snapReadProbes(SnapReader(SnapRegistry(), w.takeBytes()));
    final got = back['Jesse']!;
    expect(got.located, isTrue);
    expect(got.last, lit.last);
    expect(got.lookup.state, state);
    expect(got.lookup.tetrahedron, 7);
    expect(got.sh, lit.sh);
    // Taken again on its next draw, whatever frame the session is at.
    expect(got.frame, -1);
    lit.dispose();
    got.dispose();
  });
}
