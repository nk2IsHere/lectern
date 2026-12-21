import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:mcsm_look_scene/src/render/mesh_heads.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_jobs/prismarine_jobs.dart' show JobPool;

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

/// A glb of a mesh with no batches, its JSON padded with [pad] spaces.
Uint8List _glb([int pad = 0]) {
  final text = utf8.encode(
    jsonEncode({
      'materials': [
        {'name': 'a {[ "x', 'v': List.filled(pad, 1)},
      ],
      'meshes': [
        {
          'name': 'e.d3dmesh streams',
          'primitives': <Object?>[],
          'extras': {'name': 'e.d3dmesh', 'materials': <Object?>[]},
        },
      ],
    }),
  );
  final padded = [...text, ...List.filled(-text.length & 3, 0x20)];
  final out = Uint8List(20 + padded.length);
  ByteData.sublistView(out)
    ..setUint32(0, 0x46546c67, Endian.little)
    ..setUint32(4, 2, Endian.little)
    ..setUint32(8, out.length, Endian.little)
    ..setUint32(12, padded.length, Endian.little)
    ..setUint32(16, 0x4e4f534a, Endian.little);
  out.setAll(20, padded);
  return out;
}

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

  test('a worker decodes a mesh header as this isolate does', () async {
    final pool = JobPool(workers: 1);
    addTearDown(pool.close);
    final glb = _glb(1000);
    expect(
      jsonEncode(await meshHeaderOn(pool, glb)),
      jsonEncode(MeshStreams.headerOf(glb)),
    );
    expect(() => meshHeaderOn(pool, Uint8List(64)), throwsFormatException);
  });

  test('a mesh read ahead waits for its header on a worker', () async {
    final dir = Directory.systemTemp.createTempSync('read_ahead').path;
    addTearDown(() => Directory(dir).deleteSync(recursive: true));
    File('$dir/meshes/a.glb')
      ..createSync(recursive: true)
      ..writeAsBytesSync(_glb());
    // The read ahead does not wait for the header of a file that is no glb.
    File('$dir/meshes/b.glb').writeAsBytesSync(Uint8List(64));
    final pool = JobPool(workers: 1);
    addTearDown(pool.close);
    final assets = Assets(
      dir,
      ShaderIndex.empty(FolderSource(dir)),
      heads: pool,
    );
    final draws = [_draw('a'), _draw('b')];
    var ready = assets.readAhead(draws);
    for (var i = 0; i < 300 && ready < draws.length; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      ready = assets.readAhead(draws);
    }
    expect(ready, draws.length);
    expect(pool.queued + pool.running, 0);
  });
}
