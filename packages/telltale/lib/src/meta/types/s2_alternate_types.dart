import 'member.dart';

/// S2 classes stored at a second version beside the registry's: type →
/// version CRC → members. One shipped mesh, obj_logoMinecraftSMJapan201,
/// uses the D3DMesh and T3MeshLOD ones (see formats/telltale/visual/
/// meshes.md "D3DMesh, S2"); `adv_prisonMaze.scene` the light-baking ones:
/// four lightmap qualities, pages with flags and lightmap entries with one
/// more word (formats/s2/data-files.md "Class versions"). Each light-baking
/// list reproduces its CRC under the MSV6 rule [LOCAL], except the lightmap
/// entry's: its layout comes from the bytes, and `mUnknown` is our name.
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
  'T3LightSceneInternalData': {
    0xbebf07b5: [
      MemberDesc(
        'mEntryForQuality[0]',
        'T3LightSceneInternalData::QualityEntry',
        0x0,
      ),
      MemberDesc(
        'mEntryForQuality[1]',
        'T3LightSceneInternalData::QualityEntry',
        0x0,
      ),
      MemberDesc(
        'mEntryForQuality[2]',
        'T3LightSceneInternalData::QualityEntry',
        0x0,
      ),
      MemberDesc(
        'mEntryForQuality[3]',
        'T3LightSceneInternalData::QualityEntry',
        0x0,
      ),
      MemberDesc('mStationaryLightCount', 'uint32', 0x0),
      MemberDesc('mBakeVersion', 'uint32', 0x0),
    ],
  },
  'T3LightEnvInternalData': {
    0x576a0041: [
      MemberDesc(
        'mEntryForQuality[0]',
        'T3LightEnvInternalData::QualityEntry',
        0x0,
      ),
      MemberDesc(
        'mEntryForQuality[1]',
        'T3LightEnvInternalData::QualityEntry',
        0x0,
      ),
      MemberDesc(
        'mEntryForQuality[2]',
        'T3LightEnvInternalData::QualityEntry',
        0x0,
      ),
      MemberDesc(
        'mEntryForQuality[3]',
        'T3LightEnvInternalData::QualityEntry',
        0x0,
      ),
      MemberDesc('mStationaryLightIndex', 'int32', 0x0),
    ],
  },
  'MeshSceneLightmapData::Entry': {
    0x20cc7f9f: [
      MemberDesc('mMeshName', 'Symbol', 0x0),
      MemberDesc('mUnknown', 'uint32', 0x0),
      MemberDesc('mLightQuality', 'int32', 0x40),
      MemberDesc('mTextureScale', 'Vector2', 0x0),
      MemberDesc('mTextureOffset', 'Vector2', 0x0),
      MemberDesc('mTexturePage', 'uint32', 0x0),
    ],
  },
  'T3LightSceneInternalData::LightmapPage': {
    0x98ae366a: [
      MemberDesc('mhTextureAtlas', 'Handle<T3Texture>', 0x0),
      MemberDesc('mFlags', 'Flags', 0x0),
    ],
  },
};
