// S1's meshes for the runner (the renderer merge's M2): each glTF primitive
// packed as the look's import packs it, as streams the runner reads.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_look_scene/src/render/look_meshes.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

final _slice =
    '${Platform.environment['MCSM_DATA'] ?? '../../data'}'
    '/converted/s1/slices/adv_forestTreehouse';

void main() {
  test(
    "the treehouse's first mesh: a stream per primitive, its counts the glTF's",
    () {
      final file = File(
        sliceFile(_slice, 'meshes/adv_forestTreehouse_meshesA.glb'),
      );
      final glb = file.readAsBytesSync();
      final n = ByteData.sublistView(glb).getUint32(12, Endian.little);
      final json =
          jsonDecode(utf8.decode(glb.sublist(20, 20 + n)))
              as Map<String, Object?>;
      final accessors = (json['accessors']! as List).cast<Map>();
      final prims = [
        for (final m in (json['meshes']! as List).cast<Map>())
          ...(m['primitives'] as List).cast<Map>(),
      ];
      final streams = ttMeshStreams('adv_forestTreehouse_meshesA', glb);
      expect(streams, hasLength(prims.length));
      for (final (k, p) in prims.indexed) {
        final s = streams[k]!;
        expect(s.name, 'adv_forestTreehouse_meshesA#$k');
        final indices = accessors[p['indices'] as int]['count'] as int;
        expect(s.batches.single.numIndices, indices);
        expect(s.indexBuffer(0).length, 2 * indices);
        final (stride, bytes) = s.vertexBuffer(0);
        expect(stride, 72);
        expect(bytes.length, 72 * s.vertexCount);
        expect(s.attribute('TEXCOORD', 1)?.offset, 32);
        expect(s.attribute('COLOR', 0)?.format, 'f32x4');
      }
    },
    skip:
        File(
          sliceFile(_slice, 'meshes/adv_forestTreehouse_meshesA.glb'),
        ).existsSync()
        ? false
        : 'no S1 treehouse slice',
  );
}
