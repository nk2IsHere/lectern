@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// Minecraft2.exe's position query in single precision
/// (EngineRules.walkBoxesSingle, formats/s2/bindings.md "Pathing and
/// movers"): Beacon Town's book store use position goes onto a long edge
/// of tri 80 a few micrometres inside it, as the exe answers, so the path's
/// end is in the tri and Jesse walks to it; the double form put it on the
/// edge, outside the tri's test, and the path ended half a metre short
/// [ORACLE2 ep201 Beacon Town - Freewalk: evidence/ep201b/oracle/wb].
void main() {
  final slice =
      Platform.environment['MCSM_S2_EP201_SLICE'] ??
      convertedSlice('ep201', season: 's2');
  final f = File(sliceFile(slice, 'json/wbox/adv_beaconTown.wbox.json'));
  final skip = f.existsSync() ? false : 'no Beacon Town walk box at ${f.path}';

  WalkBoxes load({required bool single}) => WalkBoxes.load(
    (jsonDecode(f.readAsStringSync()) as Map)['root'] as Map,
    single: single,
  )!;

  // PathAgentGetUsePosition(Jesse, obj_logicalBookStore), as the exe gives it.
  const use = Vec(-65.1662521, 0, 4.71626186);

  test('the book store use position lands where the exe puts it', () {
    final p = load(single: true).position(use, 0)!;
    expect(p.x, -67.51876831054688);
    expect(p.y, closeTo(-1.74728484e-07, 1e-14));
    expect(p.z, 0.18056035041809082);
  }, skip: skip);

  test('the path ends on the use position, inside tri 80', () {
    final wb = load(single: true);
    final p = wb.position(use, 0)!;
    expect(wb.findTri(p), 80);
    final path = wb.path(const Vec(13.405382, 0.003266, 8.538563), p, r: 0.5)!;
    expect(path.end, p);
  }, skip: skip);

  test('in double precision the point falls outside tri 80', () {
    final wb = load(single: false);
    final p = wb.position(use, 0)!;
    final rounded = Vec(_f32(p.x), _f32(p.y), _f32(p.z));
    expect(wb.findTri(rounded), -1);
  }, skip: skip);
}

double _f32(double v) => (Float32List(1)..[0] = v)[0];
