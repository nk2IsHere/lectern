import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

void main() {
  test('the scene rows keep whole slots', () {
    for (final l in [objectRow, instanceRow]) {
      expect(l.stride % 16, 0, reason: l.name);
    }
    // The rows' leading members keep BufferObject's and BufferInstance's
    // std140 offsets, which std430 shares here.
    expect(objectRow['sObjectDiffuseColor'], 128);
    expect(objectRow['sObjectRimBumpDepth'], 140);
    expect(objectRow['pad0'], 220);
    expect(objectRow['sStencilRef'], 224);
    expect(instanceRow['sLightmapPageIndex'], 124);
  });
}
