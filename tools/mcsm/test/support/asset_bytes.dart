import 'dart:typed_data';

import 'package:fmod_bank/fmod_bank.dart';

import 'package:telltale/telltale.dart';

final _reg = MetaTypeRegistry.s1;

/// MSV5 file bytes for [root] (+ optional async section).
Uint8List metaBytes(MetaObject root, {Uint8List? async}) =>
    metaBytesOf(root.type, root, async: async);

/// MSV5 file bytes for a root [value] of class [type] (e.g. a `PropertySet`).
Uint8List metaBytesOf(String type, Object? value, {Uint8List? async}) {
  final body = (MetaWriter(_reg)..write(type, value)).takeBytes();
  final a = async ?? Uint8List(0);
  return (MetaWriter(_reg)
        ..bytes(Uint8List.fromList('5VSM'.codeUnits))
        ..u32(body.length)
        ..u32(0)
        ..u32(a.length)
        ..u32(1)
        ..u64(crc64OfName(type))
        ..u32(_reg.versionOf(type)!)
        ..bytes(body)
        ..bytes(a))
      .takeBytes();
}

/// A 4x4 BC1 texture (one solid red block).
Uint8List bc1TextureBytes(String name) {
  final block = Uint8List.fromList([0x00, 0xF8, 0x00, 0xF8, 0, 0, 0, 0]);
  return metaBytes(
    MetaObject(
      'T3Texture',
      fields: {
        'mVersion': 5,
        'mSamplerState': MetaObject(
          'T3SamplerStateBlock',
          fields: {'mData': 0x11},
        ),
        'mPlatform': MetaObject(
          'EnumPlatformType',
          fields: {'mVal': 2, 'Baseclass_EnumBase': null},
        ),
        'mName': name,
        'mImportName': '',
        'mImportScale': 1.0,
        'mImportSpecularPower': 0.0,
        'mToolProps': null,
        'mNumMipLevels': 1,
        'mWidth': 4,
        'mHeight': 4,
        'mSurfaceFormat': 0x40,
        'mTextureLayout': 0,
        'mSurfaceGamma': 1,
        'mResourceUsage': 0,
        'mType': 15,
        'mNormalMapFormat': 0,
        'mSpecularGlossExponent': 0.0,
        'mHDRLightmapScale': 1.0,
        'mToonGradientCutoff': 0.0,
        'mAlphaMode': 0,
        'mColorMode': 0,
        'mUVOffset': [0.0, 0.0],
        'mUVScale': [1.0, 1.0],
        'mToonRegions': <Object?>[],
      },
      extra: {
        'auxCount': 0,
        'totalDataSize': 8,
        'regions': [
          [0, 0, 1, 8, 8],
        ],
      },
    ),
    async: block,
  );
}

List<double> _v3() => [0.0, 0.0, 0.0];
List<double> _c() => [1.0, 1.0, 1.0, 1.0];
MetaObject _bbox() =>
    MetaObject('BoundingBox', fields: {'mMin': _v3(), 'mMax': _v3()});
MetaObject _sphere() =>
    MetaObject('Sphere', fields: {'mCenter': _v3(), 'mRadius': 1.0});
MetaObject _comp(int offset, int count, int type) => MetaObject(
  'T3VertexComponent',
  fields: {'mOffset': offset, 'mCount': count, 'mType': type},
);

/// One triangle, slot-0 texture [texture] (file name), static.
Uint8List triangleMeshBytes(String texture, {int primitives = 1}) {
  final pos = ByteData(36);
  for (final (i, v) in [0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0].indexed) {
    pos.setFloat32(i * 4, v, Endian.little);
  }
  final set = MetaObject(
    'D3DMesh::TriangleSet',
    fields: {
      'mFlags': 0,
      'mBonePaletteIndex': -1,
      'mLocalTransformPaletteIndex': -1,
      'mLocalTransformIndex': -1,
      'mMinVertIndex': 0,
      'mMaxVertIndex': 2,
      'mStartIndex': 0,
      'mNumPrimitives': primitives,
      'mBoundingBox': _bbox(),
      'mBoundingSphere': _sphere(),
      'mTxIndex': [0, ...List.filled(13, -1)],
      'mTriStrips': <Object?>[],
      'mNumTotalIndices': 3 * primitives,
      'mfBumpHeight': 0.0,
      'mfDetailBumpHeight': 0.0,
      'mSpecularPower': 0.0,
      'mSpecularColor': _c(),
      'mAmbientColor': _c(),
      'mToonOutlineColor': _c(),
      'mToonOutlineInvertColor': _c(),
      'mToonOutlineSize': 0.0,
      'mToonMaxZConstOutlineSize': 0.0,
      'mToonMinZConstOutlineSize': 0.0,
      'mGlowIntensity': 0.0,
      'mReceiveShadowIntensity': 0.0,
      'mAlphaMode': 0,
      'mfReflectivity': 0.0,
      'mToonShades': 0,
      'mUVGenMode': 0,
      'mUVScreenSpaceScaling': 0.0,
      'mSpecularOnAlpha': 0.0,
      'mSubsurfaceScateringRadius': 0.0,
      'mDiffuseColor': _c(),
    },
  );
  final tex = MetaObject(
    'D3DMesh::Texture',
    fields: {
      'mName': MetaHandle(crc64OfName(texture)),
      'mFlags': 0,
      'mNameSymbol': MetaSymbol(crc64OfName(texture.replaceAll('.d3dtx', ''))),
      'mBoundingBox': _bbox(),
      'mBoundingSphere': _sphere(),
      'mMaxObjAreaPerUVArea': 0.0,
      'mAverageObjAreaPerUVArea': 0.0,
    },
  );
  return metaBytes(
    MetaObject(
      'D3DMesh',
      fields: {
        'mName': 'tri.d3dmesh',
        'mVersion': 18,
        'mFlags': 1,
        'mBoundingBox': _bbox(),
        'mBoundingSphere': _sphere(),
        'mTriangleSets': [set],
        'mVertexAnimations': <Object?>[],
        'mBonePalettes': <Object?>[],
        'mSkinningData': <Object?>[],
        'mBoneData': <Object?>[],
        'mLocalTransformPalettes': <Object?>[],
        'mTriangleStripState': 1,
        'mAnimatedVertexCount': 0,
        'mTextures': [
          [tex],
          for (var i = 1; i < 14; i++) <Object?>[],
        ],
        'mDiffuseScale': [1.0, 1.0],
        'mLightMapScale': [1.0, 1.0],
        'mShadowMapScale': [1.0, 1.0],
        'mDetailScale': [1.0, 1.0],
        'mScaledUVScale': [1.0, 1.0],
        'mToolAnimatedVertexEntries': <Object?>[],
        'mToolAnimatedVertexGroupEntries': MetaMap([]),
        'mToolProps': null,
      },
      extra: {
        'indexBuffer': MetaObject(
          'T3IndexBuffer',
          fields: {'mFormat': 101, 'mNumIndicies': 3, 'mFlags': 0, 'mUsage': 0},
        ),
        'indexData': Uint8List.fromList([0, 0, 1, 0, 2, 0]),
        'vertexBuffers': [
          (
            MetaObject(
              'T3VertexBuffer',
              fields: {
                'mNumVerts': 3,
                'mVertSize': 12,
                'mFlags': 0,
                'mUsage': 0,
                'mVertexComponents': [
                  _comp(0, 3, 1),
                  for (var s = 1; s < 13; s++) _comp(0, 0, 0),
                ],
              },
            ),
            pos.buffer.asUint8List(),
          ),
          (
            MetaObject(
              'T3VertexBuffer',
              fields: {
                'mNumVerts': 3,
                'mVertSize': 8,
                'mFlags': 0,
                'mUsage': 0,
                'mVertexComponents': [
                  for (var s = 0; s < 13; s++)
                    s == 1 ? _comp(0, 2, 1) : _comp(0, 0, 0),
                ],
              },
            ),
            Uint8List(24),
          ),
        ],
      },
    ),
  );
}

/// A Skeleton with (name, parentIndex) joints, each 1 unit up its parent
/// and its own mirror bone (a centre bone).
Uint8List skeletonBytes(List<(String, int)> joints) => metaBytes(
  MetaObject(
    'Skeleton',
    fields: {
      'mEntries': [
        for (final (i, (name, parent)) in joints.indexed)
          MetaObject(
            'Skeleton::Entry',
            fields: {
              'mJointName': MetaSymbol(crc64OfName(name)),
              'mParentName': MetaSymbol(
                parent < 0 ? 0 : crc64OfName(joints[parent].$1),
              ),
              'mParentIndex': parent,
              'mMirrorBoneName': MetaSymbol(crc64OfName(name)),
              'mMirrorBoneIndex': i,
              'mLocalPos': [0.0, 1.0, 0.0],
              'mLocalQuat': [0.0, 0.0, 0.0, 1.0],
              'mRestXform': MetaObject(
                'Transform',
                fields: {
                  'mRot': [0.0, 0.0, 0.0, 1.0],
                  'mTrans': _v3(),
                },
              ),
              'mGlobalTranslationScale': [1.0, 1.0, 1.0],
              'mLocalTranslationScale': [1.0, 1.0, 1.0],
              'mAnimTranslationScale': [1.0, 1.0, 1.0],
              'mResourceGroupMembership': MetaMap([]),
              'mConstraints': MetaObject(
                'BoneContraints',
                fields: {
                  'mBoneType': 1,
                  'mHingeAxis': _v3(),
                  'mAxisRange': [
                    for (var i = 0; i < 3; i++)
                      MetaObject(
                        'TRange<float>',
                        fields: {'min': 0.0, 'max': 0.0},
                      ),
                  ],
                },
              ),
              'mFlags': 0,
            },
          ),
      ],
    },
  ),
);

/// An Animation with one SkeletonPoseValue on bone `root`, two samples.
Uint8List animationBytes() {
  MetaObject transform(double y) => MetaObject(
    'Transform',
    fields: {
      'mRot': [0.0, 0.0, 0.0, 1.0],
      'mTrans': [0.0, y, 0.0],
    },
  );
  final pose = MetaObject(
    'SkeletonPoseValue',
    fields: {
      'Baseclass_AnimationValueInterfaceBase': MetaObject(
        'AnimationValueInterfaceBase',
        fields: {'mName': const MetaSymbol(0), 'mFlags': 0},
      ),
      'mBones': [
        MetaObject(
          'SkeletonPoseValue::BoneEntry',
          fields: {'mName': MetaSymbol(crc64OfName('root')), 'mFlags': 0x200},
        ),
      ],
      'mSamples': [
        for (final (i, y) in [1.0, 1.1].indexed)
          MetaObject(
            'SkeletonPoseValue::Sample',
            fields: {
              'mTime': i / 30,
              'mRecipTimeToNextSample': 30.0,
              'mValues': [transform(y)],
              'mTangents': [0],
            },
          ),
      ],
    },
  );
  return metaBytes(
    MetaObject(
      'Animation',
      fields: {
        'mVersion': 4,
        'mFlags': 0,
        'mName': MetaSymbol(crc64OfName('wave')),
        'mLength': 1 / 30,
        'mAdditiveMask': 0.0,
        'mToolProps': null,
      },
      extra: {
        'valueCount': 1,
        'bufferSize': 0,
        'types': [('SkeletonPoseValue', 1, 0)],
        'values': [pose],
        'valueFlags': [0x08000200],
        'marker': 0,
        'valueNames': [const MetaSymbol(0)],
      },
    ),
  );
}

/// A `.prop`: parent props and (key, value type, value) entries.
Uint8List propBytes(
  List<String> parents,
  List<(String, String, Object?)> keys,
) => metaBytesOf('PropertySet', propertySet(parents, keys));

MetaPropertySet propertySet(
  List<String> parents,
  List<(String, String, Object?)> keys,
) => MetaPropertySet(
  2,
  0x100,
  [for (final p in parents) crc64OfName(p)],
  [
    for (final (k, t, v) in keys) MetaPropGroup(t, [(crc64OfName(k), v)]),
  ],
);

/// A `.scene` with (agent name, agent PropertySet) agents.
Uint8List sceneBytes(String name, List<(String, MetaPropertySet)> agents) =>
    metaBytes(
      MetaObject(
        'Scene',
        fields: {
          'mbHidden': false,
          'mName': name,
          'mReferencedScenes': <Object?>[],
        },
        extra: {
          'agents': [
            for (final (n, ps) in agents)
              MetaObject(
                'Scene::AgentInfo',
                fields: {'mAgentName': n, 'mAgentSceneProps': ps},
              ),
          ],
        },
      ),
    );

/// One MPEG-1 Layer III frame (64 kbps, 44.1 kHz, mono): 208 bytes.
Uint8List mpegFrame(int seed) => Uint8List.fromList([
  0xFF,
  0xFB,
  0x50,
  0xC4,
  for (var i = 4; i < 208; i++) (i * 7 + seed) & 0xff | 1,
]);

/// A voice `.wav`: single-sample FSB5 v1, codec 11 (MPEG), holding [stream].
Uint8List voiceWavBytes(Uint8List stream, {int numSamples = 2304}) {
  final mode =
      8 << 1 | 0 << 5 | 0 << 7 | numSamples << 34; // 44100 Hz, mono, offset 0
  final h = ByteData(0x3C + 8)
    ..setUint32(0, 0x35425346, Endian.little) // 'FSB5'
    ..setUint32(4, 1, Endian.little)
    ..setUint32(8, 1, Endian.little)
    ..setUint32(12, 8, Endian.little)
    ..setUint32(16, 0, Endian.little)
    ..setUint32(20, stream.length, Endian.little)
    ..setUint32(24, 11, Endian.little)
    ..setUint64(0x3C, mode, Endian.little);
  return Uint8List.fromList([...h.buffer.asUint8List(), ...stream]);
}

/// A single-sample FSB5 v1 with [codec] (11 MPEG, 15 Vorbis) and an optional Vorbis setup CRC.
Uint8List fsb5Bytes(
  Uint8List stream, {
  int codec = 11,
  int numSamples = 2304,
  int? setupCrc,
}) {
  final chunk = setupCrc == null
      ? Uint8List(0)
      : (BytesBuilder()
              ..add(_u32(11 << 25 | 8 << 1))
              ..add(_u32(setupCrc))
              ..add(_u32(0)))
            .takeBytes();
  final mode = (setupCrc == null ? 0 : 1) | 8 << 1 | numSamples << 34;
  final h = ByteData(0x3C + 8)
    ..setUint32(0, 0x35425346, Endian.little) // 'FSB5'
    ..setUint32(4, 1, Endian.little)
    ..setUint32(8, 1, Endian.little)
    ..setUint32(12, 8 + chunk.length, Endian.little)
    ..setUint32(20, stream.length, Endian.little)
    ..setUint32(24, codec, Endian.little)
    ..setUint64(0x3C, mode, Endian.little);
  return Uint8List.fromList([...h.buffer.asUint8List(), ...chunk, ...stream]);
}

Uint8List _u32(int v) =>
    Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little);
List<int> _chunk(String id, List<int> body) => [
  ...id.codeUnits,
  ..._u32(body.length),
  ...body,
  if (body.length.isOdd) 0,
];

/// GUID bytes (Windows layout) for text 'dddddddd-dddd-dddd-dddd-dddddddddddd'.
Uint8List guidOf(String g) {
  final h = g.replaceAll('-', '');
  int b(int i) => int.parse(h.substring(2 * i, 2 * i + 2), radix: 16);
  return Uint8List.fromList([
    b(3),
    b(2),
    b(1),
    b(0),
    b(5),
    b(4),
    b(7),
    b(6),
    for (var i = 8; i < 16; i++) b(i),
  ]);
}

/// A FEV bank: optional strings (`LIST(PROJ)/STDT` with one path per GUID, each a root
/// leaf) and optional FSB5 sounds located by `SNDH`.
Uint8List fevBytes({Map<String, String> strings = const {}, Uint8List? fsb}) {
  List<int> stdt() {
    final pool = BytesBuilder();
    final keys = <int>[];
    for (final path in strings.values) {
      keys.add(path.codeUnitAt(0) << 24 | pool.length);
      pool
        ..add(path.codeUnits)
        ..addByte(0);
    }
    final n = strings.length, p = pool.takeBytes();
    List<int> u16(int v) => [v & 0xff, v >> 8];
    List<int> u24(int v) => [v & 0xff, v >> 8 & 0xff, v >> 16 & 0xff];
    return [
      ..._u32(1),
      ...u16((n + 1) << 1 | 1), ...u16(8),
      ..._u32(0xFFFFFF), ..._u32(n << 24 | 1), // root → nodes 1..n
      for (var i = 0; i < n; i++) ...[..._u32(keys[i]), ..._u32(i)], // leaves
      ...u16(n << 1 | 1), ...u16(16),
      for (final g in strings.keys) ...guidOf(g),
      ...u16(p.length), ...p,
      ...u16(n), for (var i = 0; i < n; i++) ...u24(i + 1),
      ...u16(n + 1), ...u24(0xFFFFFF), for (var i = 0; i < n; i++) ...u24(0),
    ];
  }

  List<int> build(int fsbOffset) {
    final body = [
      ...'FEV '.codeUnits,
      ..._chunk('FMT ', [..._u32(63), ..._u32(59)]),
      ..._chunk('LIST', [
        ...'PROJ'.codeUnits,
        // No sounds: an empty SNDH, as in the real Master Bank.
        ..._chunk('SNDH', [
          if (fsb != null) ...[
            ..._u32(0x00080003),
            ..._u32(fsbOffset),
            ..._u32(fsb.length),
          ],
        ]),
        if (strings.isNotEmpty) ..._chunk('STDT', stdt()),
      ]),
      if (fsb != null) ..._chunk('SND ', fsb),
    ];
    return [...'RIFF'.codeUnits, ..._u32(body.length), ...body];
  }

  final probe = build(0);
  if (fsb == null) return Uint8List.fromList(probe);
  final at = String.fromCharCodes(probe).indexOf('SND ') + 8;
  return Uint8List.fromList(build(at));
}

/// A FEV bank (0x3F) with one event: its timeline plays a timelocked single → WAV →
/// subsound 0 of [fsb] (no [fsb]: an empty SNDH and no SND). [junk] adds an unknown
/// chunk to `LIST(PROJ)`; [selfPlaylist] also places a multi whose playlist lists
/// itself.
Uint8List eventFevBytes({
  Uint8List? fsb,
  bool junk = false,
  bool selfPlaylist = false,
}) {
  const v = 0x3F, zero = '00000000-0000-0000-0000-000000000000';
  String g(int n) =>
      '00000000-0000-0000-0000-${n.toRadixString(16).padLeft(12, '0')}';
  List<int> rec(String id, [Map<String, Object?> f = const {}]) {
    final layout = chunkLayout(id, v)!;
    return _chunk(
      id,
      RecordWriter(v, id).write(layout, {...defaultRecord(layout, v), ...f}),
    );
  }

  List<int> lst(String type, List<List<int>> kids) =>
      _chunk('LIST', [...type.codeUnits, for (final k in kids) ...k]);
  List<int> coll(String type, List<List<int>> items) => lst(type, [
    if (items.isNotEmpty) rec('LCNT', {'count': items.length}),
    ...items,
  ]);
  List<int> build(int fsbOffset) {
    final body = [
      ...'FEV '.codeUnits,
      ...rec('FMT ', {'fileVersion': v, 'compatVersion': 0x3B}),
      ...lst('PROJ', [
        rec('BNKI', {'guid': g(9)}),
        coll('IBSS', [
          lst('IBUS', [
            rec('IBSB', {
              'guid': g(1),
              'routable': {
                'output': zero,
                'channelLayout': 0,
                'channelMask': 0,
              },
            }),
            rec('BUS '),
            coll('PRPS', []),
          ]),
        ]),
        coll('MBSS', [
          lst('MBUS', [
            rec('MBSB', {'guid': g(2)}),
            rec('BUS '),
            coll('PRPS', []),
          ]),
        ]),
        coll('EVTS', [
          lst('EVNT', [
            rec('EVTB', {
              'guid': g(0xA),
              'timeline': g(0xA1),
              'inputBus': g(1),
              'masterTrack': g(2),
            }),
            coll('PRPS', []),
          ]),
        ]),
        coll('TLNS', [
          lst('TMLN', [
            rec('TLNB', {
              'guid': g(0xA1),
              'legacyParent': g(0xA),
              'timelockedTriggerBoxes': [
                {'instrument': g(0xA2), 'start': 0, 'length': 2304},
              ],
              if (selfPlaylist)
                'triggerBoxes': [
                  {'instrument': g(0xB2), 'start': 0, 'length': 100},
                ],
            }),
            coll('TRNS', []),
            rec('CTRO'),
          ]),
        ]),
        coll('WAIS', [
          lst('WAIT', [
            rec('WAIB', {'guid': g(0xA2), 'waveform': g(0xF0)}),
            rec('INST', {
              'timeline': g(0xA1),
              'routable': {
                'output': g(2),
                'channelLayout': 2,
                'channelMask': 1,
              },
            }),
            coll('PRPS', []),
          ]),
        ]),
        if (selfPlaylist)
          coll('MUIS', [
            lst('MUIT', [
              rec('MUIB', {'guid': g(0xB2)}),
              rec('PLST', {
                'entries': [
                  {'instrument': g(0xB2), 'weight': 1.0},
                ],
              }),
              rec('INST', {
                'timeline': g(0xA1),
                'routable': {
                  'output': g(2),
                  'channelLayout': 2,
                  'channelMask': 1,
                },
              }),
              coll('PRPS', []),
            ]),
          ]),
        coll('WAVS', [
          rec('WAV ', {'guid': g(0xF0)}),
        ]),
        if (fsb == null)
          _chunk('SNDH', [])
        else
          rec('SNDH', {
            'sounds': [
              {'offset': fsbOffset, 'size': fsb.length},
            ],
          }),
        if (junk) _chunk('ABCD', [1, 2]),
      ]),
      if (fsb != null) ..._chunk('SND ', fsb),
    ];
    return [...'RIFF'.codeUnits, ..._u32(body.length), ...body];
  }

  final probe = build(0);
  final at = String.fromCharCodes(probe).indexOf('SND ') + 8;
  return Uint8List.fromList(build(at));
}

/// A synthetic `.probe` (LightProbeData) in the layout of
/// formats/telltale/visual/shading.md "LightProbeData" (same as telltale's
/// test support).
Uint8List probeBytes({int t = 1, int p = 4}) {
  final blob = 72 * t + 80 * p;
  final data = 8 + 12 + blob;
  final b = ByteData(20 + 12 + data);
  for (final (i, c) in '5VSM'.codeUnits.indexed) {
    b.setUint8(i, c);
  }
  b.setUint32(4, data, Endian.little);
  b.setUint32(16, 1, Endian.little);
  var o = 32;
  b.setUint32(o, 8, Endian.little);
  o += 8;
  b.setInt32(o, 1, Endian.little);
  b.setInt32(o + 4, t, Endian.little);
  b.setInt32(o + 8, p, Endian.little);
  return b.buffer.asUint8List();
}
