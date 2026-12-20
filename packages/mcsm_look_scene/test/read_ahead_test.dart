import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

DrawPlan _draw(String mesh, {String? texture}) => DrawPlan(
  vertex: 'mesh/surface.vert',
  pixel: 'mesh/surface.frag',
  geometry: DrawMeshGeometry(mesh, 0, 0, 6),
  state: const DrawState(),
  viewport: const [0, 0, 1, 1],
  vertexResources: StageResources(),
  pixelResources: StageResources(
    textures: {if (texture != null) 'Sampler0': FileTexture(texture)},
  ),
);

void main() {
  test('a draw counts as read once its files are read ahead', () async {
    final dir = Directory.systemTemp.createTempSync('read_ahead').path;
    addTearDown(() => Directory(dir).deleteSync(recursive: true));
    for (final rel in ['meshes/a.glb', 'meshes/b.glb', 'textures/t.ktx2']) {
      File('$dir/$rel')
        ..createSync(recursive: true)
        ..writeAsBytesSync(Uint8List(64));
    }
    final assets = Assets(dir, ShaderIndex.empty(FolderSource(dir)));
    final draws = [
      _draw('a', texture: 't'),
      // A file the slice lacks and an S1 primitive wait for no read.
      _draw('missing'),
      _draw('a#0'),
      _draw('b'),
    ];
    expect(assets.readAhead(draws), 0);
    var ready = 0;
    for (var i = 0; i < 200 && ready < draws.length; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      ready = assets.readAhead(draws);
    }
    expect(ready, draws.length);
    assets.forgetAhead();
    expect(assets.readAhead(draws.skip(1)), 2);
  });
}
