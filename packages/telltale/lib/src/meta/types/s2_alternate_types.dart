import 'member.dart';

/// S2 classes stored at a second version beside the registry's: type →
/// version CRC → members. One shipped mesh, obj_logoMinecraftSMJapan201,
/// uses both (see formats/telltale/visual/meshes.md "D3DMesh, S2").
const s2AlternateTypes = <String, Map<int, List<MemberDesc>>>{
  // D3DMesh mVersion 46. [SRC TelltaleToolKit global.vdb.json]
  'D3DMesh': {
    0x9de722c0: [
      MemberDesc('mName', 'String', 0x0),
      MemberDesc('mVersion', 'int32', 0x0),
      MemberDesc('mMeshData', 'T3MeshData', 0x1),
      MemberDesc('mInternalResources', 'DCArray<HandleBase>', 0x1),
      MemberDesc('mToolProps', 'ToolProps', 0x20),
      MemberDesc('mLightmapGlobalScale', 'float', 0x0),
      MemberDesc('mLightmapTexCoordVersion', 'int32', 0x0),
      MemberDesc('mLODParamCRC', 'uint64', 0x0),
    ],
  },
  // The member list whose version CRC is c73ac2d7, out of TelltaleToolKit's
  // two neighbouring T3MeshLOD versions (7db8ec92 and 6e8c8850): the first
  // plus mFlags and the texture atlas size. [LOCAL vcrc solve]
  'T3MeshLOD': {
    0xc73ac2d7: [
      MemberDesc('mBatches[0]', 'DCArray<T3MeshBatch>', 0x0),
      MemberDesc('mBatches[1]', 'DCArray<T3MeshBatch>', 0x0),
      MemberDesc('mVertexStreams', 'BitSetBase<1>', 0x0),
      MemberDesc('mBoundingBox', 'BoundingBox', 0x0),
      MemberDesc('mBoundingSphere', 'Sphere', 0x0),
      MemberDesc('mFlags', 'Flags', 0x0),
      MemberDesc('mVertexStateIndex', 'uint32', 0x0),
      MemberDesc('mNumPrimitives', 'uint32', 0x0),
      MemberDesc('mNumBatches', 'uint32', 0x0),
      MemberDesc('mTextureAtlasWidth', 'uint32', 0x0),
      MemberDesc('mTextureAtlasHeight', 'uint32', 0x0),
      MemberDesc('mPixelSize', 'float', 0x0),
      MemberDesc('mBones', 'DCArray<Symbol>', 0x0),
    ],
  },
};
