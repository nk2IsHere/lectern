import 'dart:io';

import 'package:flutter_scene/fscene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

final slice =
    Platform.environment['MCSM_SLICE'] ??
    mcsmPath('converted/s1/slices/adv_forestTreehouse');

void main() {
  // The two banners share their geometry byte for byte and differ only in the
  // texture their GLB JSON names. flutter_scene seeds an imported document's
  // id from the binary buffer alone, and compose shares resources by
  // (document id, local id) — first wins — so both drew one texture.
  test('GLBs with the same geometry but different textures get distinct '
      'document ids, so compose keeps both textures', () {
    final a = '$slice/meshes/obj_bannerGabrielForestTreehouseA.glb';
    final b = '$slice/meshes/obj_bannerEnderconForestTreehouseA.glb';
    if (!File(a).existsSync()) {
      markTestSkipped('no slice at $slice');
      return;
    }
    final da = glbDocument(a), db = glbDocument(b);
    expect(da.documentId, isNot(db.documentId));
    String textureKey(SceneDocument d) =>
        d.resources.values.whereType<TextureResource>().single.asset!.key;
    expect(textureKey(da), endsWith('obj_bannerGabrielSoldOut.png'));
    expect(textureKey(db), endsWith('obj_bannerEndercon.png'));
    // The same file twice is the same document (content-derived).
    expect(glbDocument(a).documentId, da.documentId);
  });
}
