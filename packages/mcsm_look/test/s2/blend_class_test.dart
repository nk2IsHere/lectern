// A material instance takes its passes of one blend class, from its blend
// mode as Minecraft2.exe maps it, and an instance forced to alpha draws the
// mode's alpha form [formats/s2/materials.md "Blend classes"].
import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

void main() {
  test('blend modes −1 to 14 map to the exe’s classes', () {
    expect(
      [for (var m = -1; m <= 14; m++) s2BlendClass(m)],
      [0, 0, 2, 3, 1, 1, 0, 0, 0, 2, 2, 3, 1, 1, 1, 1],
    );
  });

  test('forced alpha turns normal, alpha test, inverse alpha test and add '
      'into their alpha forms', () {
    expect(
      [for (var m = -1; m <= 14; m++) s2AlphaBlendMode(m)],
      [1, 1, 1, 2, 2, 10, 8, 6, 7, 8, 9, 10, 11, 12, 13, 14],
    );
  });
}
