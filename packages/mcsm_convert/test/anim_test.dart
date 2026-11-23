import 'dart:math';
import 'dart:typed_data';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

import 'support/meta_fixtures.dart';

final root = crc64OfName('root'), arm = crc64OfName('arm');
final eye = crc64OfName('eye');

SkeletonInfo skel({List<double> armScale = const [1, 1, 1]}) =>
    SkeletonInfo.fromMeta(
      skeletonFile(
        [('root', -1), ('arm', 0), ('eye', 0)],
        localPos: [
          [0, 0.77, 0],
          [0, 2, 0],
          [0, 0, 0],
        ],
        animScale: [
          [1, 1, 1],
          armScale,
          [1, 1, 1],
        ],
      ),
    );

AnimValue pose(
  List<int> bones,
  List<double> times,
  List<List<(List<double>, List<double>)>> frames, {
  int flags = 0x08000200,
}) => AnimValue(
  type: 'SkeletonPoseValue',
  flags: flags,
  name: 0,
  skeletal: SkeletalSamples(
    bones,
    List.filled(bones.length, flags & 0x200),
    Float32List.fromList(times),
    Float32List.fromList([
      for (final f in frames)
        for (final (_, t) in f) ...t,
    ]),
    Float32List.fromList([
      for (final f in frames)
        for (final (q, _) in f) ...q,
    ]),
  ),
);

AnimationData anim(List<AnimValue> values) => AnimationData(
  name: 0,
  length: 1,
  additiveMask: 0,
  flags: 0,
  values: values,
);

/// Output floats of channel (node, path) in glTF animation [animName].
List<double> channel(
  ({Map<String, Object?> json, Uint8List bin}) p,
  String animName,
  int node,
  String path,
) {
  final a = (p.json['animations'] as List).cast<Map>().firstWhere(
    (a) => a['name'] == animName,
  );
  final ch = (a['channels'] as List).cast<Map>().firstWhere(
    (c) =>
        (c['target'] as Map)['node'] == node &&
        (c['target'] as Map)['path'] == path,
  );
  final sampler = (a['samplers'] as List)[ch['sampler'] as int] as Map;
  final acc = (p.json['accessors'] as List)[sampler['output'] as int] as Map;
  final view = (p.json['bufferViews'] as List)[acc['bufferView'] as int] as Map;
  final off = (view['byteOffset'] as int?) ?? 0;
  final n = (acc['count'] as int) * (acc['type'] == 'VEC3' ? 3 : 4);
  return Float32List.sublistView(p.bin, off, off + 4 * n).toList();
}

void main() {
  const id = [0.0, 0.0, 0.0, 1.0];

  test(
    'BoneAdjust: S = |P| (1 for zero length); R identity for uniform scale',
    () {
      final s = skel();
      expect(BoneAdjust.of(s.joints[1]).scale, closeTo(2, 1e-6));
      expect(BoneAdjust.of(s.joints[2]).scale, 1);
      expect(BoneAdjust.of(s.joints[1]).rotation, id);
    },
  );

  test('BoneAdjust: non-uniform anim scale rotates m onto n', () {
    final j = SkeletonInfo.fromMeta(
      skeletonFile(
        [('root', -1), ('b', 0)],
        localPos: [
          [0, 1, 0],
          [1, 1, 0],
        ],
        animScale: [
          [1, 1, 1],
          [2, 1, 1],
        ],
      ),
    ).joints[1];
    final adj = BoneAdjust.of(j);
    final n = [1 / sqrt2, 1 / sqrt2, 0.0];
    final m = [0.5 / sqrt(1.25), 1 / sqrt(1.25), 0.0]; // normalize(n / A)
    final r = quatRotate(adj.rotation, m[0], m[1], m[2]);
    for (var k = 0; k < 3; k++) {
      expect(r[k], closeTo(n[k], 1e-6));
    }
    // A stored unit vector along m lands on the real offset P.
    final t = adj.apply(m[0], m[1], m[2]);
    expect(t[0], closeTo(1, 1e-6));
    expect(t[1], closeTo(1, 1e-6));
  });

  test(
    'zero-length bone keeps stored translation; others scale by |P|; Q replaces rest',
    () {
      final p = readGlb(
        convertAnimation(
          anim([
            pose([arm, eye], [0, 1 / 30], [
              [
                ([0, 0, 0.6, 0.8], [0, 1, 0]),
                (id, [0.075, 0, 0]),
              ],
              [
                ([0, 0, 0.6, 0.8], [0, 1, 0]),
                (id, [-0.075, 0, 0]),
              ],
            ]),
          ]),
          skeleton: skel(),
          name: 'clip',
        ).glb,
      );
      expect(validateGltf(p.json, p.bin), isEmpty);
      expect(channel(p, 'clip', 1, 'translation').sublist(0, 3), [0, 2, 0]);
      expect(channel(p, 'clip', 2, 'translation'), [
        closeTo(0.075, 1e-7),
        0,
        0,
        closeTo(-0.075, 1e-7),
        0,
        0,
      ]);
      expect(channel(p, 'clip', 1, 'rotation').sublist(0, 4), [
        0,
        0,
        closeTo(0.6, 1e-7),
        closeTo(0.8, 1e-7),
      ]);
    },
  );

  test(
    'additive values stay in stored space in <name>#additive; S and R travel in extras',
    () {
      final p = readGlb(
        convertAnimation(
          anim([
            pose([arm], [0, 0.5], [
              [
                (id, [0, 0.01, 0]),
              ],
              [
                (id, [0, 0.02, 0]),
              ],
            ], flags: 0x08010200),
          ]),
          skeleton: skel(),
          name: 'clip',
        ).glb,
      );
      expect(validateGltf(p.json, p.bin), isEmpty);
      final a = (p.json['animations'] as List).cast<Map>().single;
      expect(a['name'], 'clip#additive');
      expect(a['extras'], containsPair('space', 'stored'));
      expect(channel(p, 'clip#additive', 1, 'translation'), [
        0,
        closeTo(0.01, 1e-7),
        0,
        0,
        closeTo(0.02, 1e-7),
        0,
      ]);
      final ex = p.json['extras'] as Map;
      expect((ex['boneScale'] as List)[1], closeTo(2, 1e-6));
      expect((ex['boneRotationAdjust'] as List)[1], id);
    },
  );

  test('root values (kind 9) drive joint 0 in <name>#root, bone-adjusted', () {
    final keys = TransformKeys(
      Float32List.fromList([0, 1]),
      [true, true],
      Float32List.fromList([0, 1, 0, 0, 1, 0]),
      Float32List.fromList([...id, ...id]),
    );
    final p = readGlb(
      convertAnimation(
        anim([
          AnimValue(
            type: 'KeyframedValue<Transform>',
            flags: 0x09080200,
            name: root,
            transformKeys: keys,
          ),
        ]),
        skeleton: skel(),
        name: 'clip',
      ).glb,
    );
    expect(validateGltf(p.json, p.bin), isEmpty);
    expect(channel(p, 'clip#root', 0, 'translation').sublist(0, 3), [
      0,
      closeTo(0.77, 1e-6),
      0,
    ]);
  });

  test('duplicate times collapse to the last key', () {
    final p = readGlb(
      convertAnimation(
        anim([
          pose([arm], [0, 0.5, 0.5, 1], [
            [
              (id, [0, 1, 0]),
            ],
            [
              (id, [1, 0, 0]),
            ],
            [
              (id, [0, 0, 1]),
            ],
            [
              (id, [0, 1, 0]),
            ],
          ]),
        ]),
        skeleton: skel(),
        name: 'clip',
      ).glb,
    );
    expect(validateGltf(p.json, p.bin), isEmpty);
    expect(channel(p, 'clip', 1, 'translation'), [0, 2, 0, 0, 0, 2, 0, 2, 0]);
  });

  test('rotation keys are hemisphere-continuous', () {
    final p = readGlb(
      convertAnimation(
        anim([
          pose([arm], [0, 1], [
            [
              (id, [0, 1, 0]),
            ],
            [
              ([0, 0, 0, -1], [0, 1, 0]),
            ],
          ]),
        ]),
        skeleton: skel(),
        name: 'clip',
      ).glb,
    );
    expect(channel(p, 'clip', 1, 'rotation'), [0, 0, 0, 1, 0, 0, 0, 1]);
  });

  test(
    'unbound bones are listed, others animate; mover values go to the sidecar',
    () {
      final stray = crc64OfName('stray');
      final c = convertAnimation(
        anim([
          pose([arm, stray], [0], [
            [
              (id, [0, 1, 0]),
              (id, [1, 0, 0]),
            ],
          ]),
          AnimValue(
            type: 'KeyframedValue<Transform>',
            flags: 0x04080000,
            name: 7,
            transformKeys: TransformKeys(
              Float32List.fromList([0]),
              [true],
              Float32List.fromList([1, 2, 3]),
              Float32List.fromList(id),
            ),
          ),
        ]),
        skeleton: skel(),
        name: 'clip',
      );
      final p = readGlb(c.glb);
      expect(validateGltf(p.json, p.bin), isEmpty);
      expect((p.json['extras'] as Map)['unboundBones'], [hex64(stray)]);
      expect(channel(p, 'clip', 1, 'translation'), [0, 2, 0]);
      expect(
        (c.sidecar['values'] as List).single,
        containsPair('kind', 'mover'),
      );
    },
  );

  test(
    'CSPK padding lanes (bone symbol 0) are ignored, not reported unbound',
    () {
      final p = readGlb(
        convertAnimation(
          anim([
            pose([arm, 0, 0, 0], [0], [
              [
                (id, [0, 1, 0]),
                (id, [3, 3, 3]),
                (id, [3, 3, 3]),
                (id, [3, 3, 3]),
              ],
            ]),
          ]),
          skeleton: skel(),
          name: 'clip',
        ).glb,
      );
      expect(validateGltf(p.json, p.bin), isEmpty);
      expect((p.json['extras'] as Map).containsKey('unboundBones'), isFalse);
      expect(channel(p, 'clip', 1, 'translation'), [0, 2, 0]);
    },
  );

  test(
    'non-homogeneous bones are flagged in every layer; A travels in extras',
    () {
      AnimValue bone(int flags) => AnimValue(
        type: 'KeyframedValue<Transform>',
        flags: flags,
        name: arm,
        transformKeys: TransformKeys(
          Float32List.fromList([0]),
          [true],
          Float32List.fromList([0, 1, 0]),
          Float32List.fromList(id),
        ),
      );
      final p = readGlb(
        convertAnimation(
          anim([bone(0x03000000), bone(0x03010000)]),
          skeleton: skel(armScale: [1, 1.17, 1]),
          name: 'clip',
        ).glb,
      );
      expect(validateGltf(p.json, p.bin), isEmpty);
      Map ex(String name) =>
          ((p.json['animations'] as List).cast<Map>().firstWhere(
                (a) => a['name'] == name,
              ))['extras']
              as Map;
      expect(ex('clip')['nonHomogeneous'], [hex64(arm)]);
      expect(ex('clip#additive')['nonHomogeneous'], [hex64(arm)]);
      // Kind-3 single-bone values are named: mirroring leaves them be.
      expect(ex('clip')['boneValues'], [hex64(arm)]);
      expect(ex('clip#additive')['boneValues'], [hex64(arm)]);
      // Non-homogeneous, absolute: T = A ⊙ Ts.
      expect(channel(p, 'clip', 1, 'translation'), [0, closeTo(1.17, 1e-6), 0]);
      expect(((p.json['extras'] as Map)['boneAnimScale'] as List)[1], [
        1,
        closeTo(1.17, 1e-6),
        1,
      ]);
    },
  );

  test('a value that loses a conflict does not mark the joint', () {
    final keys = TransformKeys(
      Float32List.fromList([0]),
      [true],
      Float32List.fromList([0, 1, 0]),
      Float32List.fromList(id),
    );
    final p = readGlb(
      convertAnimation(
        anim([
          pose([arm], [0], [
            [
              (id, [0, 1, 0]),
            ],
          ]),
          AnimValue(
            type: 'KeyframedValue<Transform>',
            flags: 0x03000000,
            name: arm,
            transformKeys: keys,
          ),
        ]),
        skeleton: skel(),
        name: 'clip',
      ).glb,
    );
    final ex =
        ((p.json['animations'] as List).cast<Map>().single)['extras'] as Map;
    expect(ex['conflicts'], [hex64(arm)]);
    expect(ex.containsKey('nonHomogeneous'), isFalse);
    expect(ex.containsKey('boneValues'), isFalse);
  });

  test('prop clips (skeleton-less agents): the sidecar alone, the same values '
      'convertAnimation writes', () {
    final prop = AnimValue(
      type: 'KeyframedValue<bool>',
      flags: 0x05000000,
      name: crc64OfName('Runtime: Visible'),
      raw: MetaObject('KeyframedValue<bool>', fields: {'mSamples': []}),
    );
    final mover = AnimValue(
      type: 'KeyframedValue<Transform>',
      flags: 0x04000000,
      name: crc64OfName('absoluteNode'),
      raw: MetaObject('KeyframedValue<Transform>', fields: {'mSamples': []}),
    );
    final a = anim([
      pose([arm], [0], [
        [
          (id, [0, 0, 0]),
        ],
      ]),
      prop,
      mover,
    ]);
    final full = convertAnimation(a, skeleton: skel(), name: 'clip').sidecar;
    final side = convertPropAnimation(a, name: 'clip');
    expect(side, full);
    expect(
      [for (final v in side['values'] as List) (v as Map)['kind']],
      ['property', 'mover'],
    );
  });

  test('S2 tracks: a sampler per channel with its own times, and the exe\'s '
      'extrapolated value at the clip end when the last segment moves', () {
    final tracks = SkeletalTracks(
      [arm],
      0x08000200,
      [
        ChannelKeys(
          Float32List.fromList([0, 0.5]),
          Float32List.fromList([0, 1, 0, 0, 1.5, 0]),
        ),
      ],
      [
        ChannelKeys(
          Float32List.fromList([0, 0.25, 1]),
          Float32List.fromList([0, 0, 0, 1, 0, 0, 0.6, 0.8, 0, 0, 0.6, 0.8]),
        ),
      ],
    );
    final p = readGlb(
      convertAnimation(
        anim([
          AnimValue(
            type: 'CompressedSkeletonPoseKeys2',
            flags: 0x08000200,
            name: 0,
            tracks: tracks,
          ),
        ]),
        skeleton: skel(),
        name: 'clip',
      ).glb,
    );
    expect(validateGltf(p.json, p.bin), isEmpty);
    final a = (p.json['animations'] as List).single as Map;
    final samplers = (a['samplers'] as List).cast<Map>();
    expect(samplers[0]['input'], isNot(samplers[1]['input']));
    // Stored 1 → 1.5 by 1, past the last key to 2 at the clip's end (1 s),
    // each times |P| = 2.
    expect(channel(p, 'clip', 1, 'translation'), [0, 2, 0, 0, 3, 0, 0, 4, 0]);
    expect(channel(p, 'clip', 1, 'rotation').length, 12);
  });
}
