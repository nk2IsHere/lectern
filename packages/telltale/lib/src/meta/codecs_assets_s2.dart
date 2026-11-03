// S2 render assets: T3Texture v9's region table, D3DMesh v45's internal
// resources and T3MeshData with its vertex states, and the bit sets and
// texture-index lists inside them (see formats/telltale/visual/meshes.md
// "D3DMesh, S2" and textures.md "T3Texture, S2").
part of 'codecs.dart';

/// S2's D3DMesh versions (mVersion) with the T3MeshData layout below.
const _meshS2Versions = {45, 46};

bool _isMeshS2(MetaObject o) => _meshS2Versions.contains(o['mVersion']);

void _registerAssetsS2Codecs() {
  // BitSetBase<N>: N u32 words (blocked as a member; LOD vertex streams,
  // material requirements).
  for (var n = 1; n <= 9; n++) {
    customCodecs['BitSetBase<$n>'] = CustomCodec(
      (r, _) => [for (var i = 0; i < n; i++) r.u32()],
      (w, _, v) {
        for (final x in (v as List).cast<int>()) {
          w.u32(x);
        }
      },
    );
  }
  // T3MeshTextureIndices: (texture type, index) u32 pairs until a word with
  // bit 31 set, which is kept so the list writes back as read.
  customCodecs['T3MeshTextureIndices'] = CustomCodec(
    (r, _) {
      final out = <int>[];
      for (var i = r.u32(); ; i = r.u32()) {
        out.add(i);
        if (i & 0x80000000 != 0) break;
        if (out.length > 64) r.fail('T3MeshTextureIndices: no terminator');
        out.add(r.u32());
      }
      return out;
    },
    (w, _, v) {
      for (final x in (v as List).cast<int>()) {
        w.u32(x);
      }
    },
  );
  postCodecs['T3MeshData'] = PostCodec(_readMeshDataTail, _writeMeshDataTail);
}

/// T3Texture v9's stream header: like S1's with a sixth region field, the
/// slice pitch.
void _readTextureS2(MetaReader r, MetaObject o) {
  final n = r.i32();
  o.extra['auxCount'] = r.i32();
  o.extra['totalDataSize'] = r.i32();
  if (n < 0 || n > 4096) r.fail('T3Texture: bad region count $n');
  o.extra['regions'] = [
    for (var i = 0; i < n; i++) [for (var j = 0; j < 6; j++) r.i32()],
  ];
}

void _writeTextureS2(MetaWriter w, MetaObject o) {
  final regions = (o.extra['regions'] as List).cast<List>();
  w
    ..i32(regions.length)
    ..i32(o.extra['auxCount'] as int)
    ..i32(o.extra['totalDataSize'] as int);
  for (final reg in regions) {
    for (final x in reg.cast<int>()) {
      w.i32(x);
    }
  }
}

/// D3DMesh v45's custom part after its members: the embedded resources
/// (materials as PropertySets), the tool-data flag and the blocked T3MeshData.
void _readMeshS2(MetaReader r, MetaObject o) {
  final n = r.u32();
  if (n > 4096) r.fail('D3DMesh: bad internal resource count $n');
  o.extra['internalResources'] = [
    for (var i = 0; i < n; i++)
      () {
        final name = r.u64();
        final typeCrc = r.u64();
        final type =
            r.reg.typeNameOf(typeCrc) ??
            r.fail('D3DMesh: unknown internal resource type ${_hex(typeCrc)}');
        return (MetaSymbol(name), type, r.block(() => r.read(type), type));
      }(),
  ];
  final toolData = r.u32();
  if (toolData != 0) r.fail('D3DMesh: tool data present ($toolData)');
  o.extra['meshData'] = r.block(
    () => r.readClass('T3MeshData'),
    'D3DMesh.mMeshData',
  );
}

void _writeMeshS2(MetaWriter w, MetaObject o) {
  final res = (o.extra['internalResources'] as List)
      .cast<(MetaSymbol, String, Object?)>();
  w.u32(res.length);
  for (final (name, type, value) in res) {
    w
      ..u64(name.crc)
      ..u64(w.reg.crcOfType(type))
      ..block(() => w.write(type, value));
  }
  w
    ..u32(0)
    ..block(() => w.writeClass(o.extra['meshData'] as MetaObject));
}

/// T3MeshData's unblocked tail: the UV transforms and the vertex states
/// (attributes, then index and vertex buffer descriptions; the payloads are
/// in the file's async section).
void _readMeshDataTail(MetaReader r, MetaObject o) {
  if ((o['mFlags'] as int) & 0x10 != 0) {
    r.fail('T3MeshData: CPU skinning data (flag 0x10) not supported');
  }
  final nt = r.u32();
  if (nt > 64) r.fail('T3MeshData: bad UV transform count $nt');
  o.extra['texCoordTransforms'] = [
    for (var i = 0; i < nt; i++)
      (r.u32(), r.readClass('T3MeshTexCoordTransform')),
  ];
  final ns = r.u32();
  if (ns > 64) r.fail('T3MeshData: bad vertex state count $ns');
  o.extra['vertexStates'] = [
    for (var i = 0; i < ns; i++)
      () {
        final vs = r.readClass('T3GFXVertexState');
        final na = vs['mAttributeCount'] as int;
        final ni = vs['mIndexBufferCount'] as int;
        final nv = vs['mVertexBufferCount'] as int;
        if (na > 32 || ni > 8 || nv > 16) {
          r.fail('T3MeshData: vertex state $i has $na/$ni/$nv entries');
        }
        vs.extra['attributes'] = [
          for (var a = 0; a < na; a++) [for (var k = 0; k < 5; k++) r.i32()],
        ];
        vs.extra['indexBuffers'] = [
          for (var b = 0; b < ni; b++) r.readClass('T3GFXBuffer'),
        ];
        vs.extra['vertexBuffers'] = [
          for (var b = 0; b < nv; b++) r.readClass('T3GFXBuffer'),
        ];
        return vs;
      }(),
  ];
}

void _writeMeshDataTail(MetaWriter w, MetaObject o) {
  final tc = (o.extra['texCoordTransforms'] as List).cast<(int, MetaObject)>();
  w.u32(tc.length);
  for (final (set, t) in tc) {
    w
      ..u32(set)
      ..writeClass(t);
  }
  final states = (o.extra['vertexStates'] as List).cast<MetaObject>();
  w.u32(states.length);
  for (final vs in states) {
    w.writeClass(vs);
    for (final a in (vs.extra['attributes'] as List).cast<List>()) {
      for (final x in a.cast<int>()) {
        w.i32(x);
      }
    }
    for (final b in [
      ...(vs.extra['indexBuffers'] as List).cast<MetaObject>(),
      ...(vs.extra['vertexBuffers'] as List).cast<MetaObject>(),
    ]) {
      w.writeClass(b);
    }
  }
}
