import 'dart:math';

import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

import '../support/cspk_encoder.dart';
import 'assets_test.dart' show metaFileOf;

const half20 = 524288,
    half22 = 2097152; // raw values that dequantise to ≈ 0 rotation xyz
AbsRaw abs(int tx, int ty, int tz) =>
    (tx: tx, ty: ty, tz: tz, qx: half20, qy: half22, qz: half22);
const DeltaRaw zeroDelta = (tx: 0, ty: 0, tz: 0, qx: 0, qy: 0, qz: 0);

void main() {
  final bones = [11, 12, 13, 14];

  test(
    'CSPK: absolute then delta; T adds, Q composes (Hamilton, prev ⊗ delta)',
    () {
      final blob = encodeCspkS1(
        bones: bones,
        times: [0, 1 / 30],
        absolutes: [
          [abs(5, 7, 9), abs(0, 0, 0), abs(0, 0, 0), abs(0, 0, 0)],
        ],
        deltas: [
          [
            (tx: 1, ty: 2, tz: 3, qx: 0, qy: 0, qz: 2047),
            zeroDelta,
            zeroDelta,
            zeroDelta,
          ],
        ],
        runs: [0, 1],
        rngDQ: [
          1,
          1,
          0.5,
          0,
        ], // delta q.z = 2047 * 0.5 / 2047 = 0.5 → 60° about Z
      );
      final s = decodeCspkS1(blob, flags: 0x08000200);
      expect(s.bones, bones);
      expect(s.boneFlags, List.filled(4, 0x08000200));
      expect(s.sampleCount, 2);
      expect(s.translations.sublist(0, 3), [5, 7, 9]);
      expect(s.translations.sublist(12, 15), [6, 9, 12]);
      final q1 = s.rotations.sublist(16, 20); // sample 1, bone 0
      expect(q1[0], closeTo(0, 1e-5));
      expect(q1[1], closeTo(0, 1e-5));
      expect(q1[2], closeTo(0.5, 1e-5));
      expect(q1[3], closeTo(sqrt(0.75), 1e-5));
    },
  );

  test('CSPK: deltas before the first absolute start from identity', () {
    final blob = encodeCspkS1(
      bones: bones,
      times: [0, 1 / 30],
      absolutes: [
        [abs(5, 7, 9), abs(0, 0, 0), abs(0, 0, 0), abs(0, 0, 0)],
      ],
      deltas: [
        [
          (tx: 1, ty: 2, tz: 3, qx: 0, qy: 0, qz: 0),
          zeroDelta,
          zeroDelta,
          zeroDelta,
        ],
      ],
      runs: [1],
    );
    final s = decodeCspkS1(blob);
    expect(s.translations.sublist(0, 3), [1, 2, 3]); // identity + delta
    expect(s.rotations.sublist(0, 4), [0, 0, 0, 1]);
    expect(s.translations.sublist(12, 15), [
      5,
      7,
      9,
    ]); // then the absolute sample
  });

  test('CSPK: size mismatch throws', () {
    final blob = encodeCspkS1(
      bones: bones,
      times: [0],
      absolutes: [
        [abs(0, 0, 0), abs(0, 0, 0), abs(0, 0, 0), abs(0, 0, 0)],
      ],
      deltas: [],
      runs: [0],
      extraBytes: 4,
    );
    expect(() => decodeCspkS1(blob), throwsA(isA<TelltaleFormatError>()));
  });

  test('CSPK: runs + V != S throws', () {
    final blob = encodeCspkS1(
      bones: bones,
      times: [0, 1],
      absolutes: [
        [abs(0, 0, 0), abs(0, 0, 0), abs(0, 0, 0), abs(0, 0, 0)],
      ],
      deltas: [
        [zeroDelta, zeroDelta, zeroDelta, zeroDelta],
      ],
      runs: [0],
    );
    expect(() => decodeCspkS1(blob), throwsA(isA<TelltaleFormatError>()));
  });

  test(
    'AnimationS1 exposes kinds and decodes SPV and KeyframedValue<Transform>',
    () {
      final a = AnimationS1.fromMeta(
        animFile(
          values: [
            (
              'SkeletonPoseValue',
              [
                spv(
                  bones: [21, 22],
                  frames: [
                    [
                      ([0, 0, 0, 1], [0, 1, 0]),
                      ([0, 0, 0, 1], [1, 0, 0]),
                    ],
                    [
                      ([0, 0, 0.6, 0.8], [0, 1, 0]),
                      ([0, 0, 0, 1], [2, 0, 0]),
                    ],
                  ],
                ),
              ],
              0x08000200,
            ),
            (
              'KeyframedValue<Transform>',
              [
                kvTransform(
                  keys: [
                    (0.0, true, [0, 0, 0, 1], [0, 0.98, 0]),
                    (0.5, false, [0, 0, 0, 1], [0, 1, 0]),
                  ],
                ),
              ],
              0x09080200,
            ),
          ],
        ),
      );
      expect(a.values.map((v) => v.kind), [
        AnimValueKind.skeleton,
        AnimValueKind.root,
      ]);
      expect(a.values.first.homogeneous, isTrue);
      final s = a.values.first.skeletal!;
      expect(s.bones, [21, 22]);
      expect(s.boneFlags, [0x200, 0x200]); // from BoneEntry.mFlags
      expect(s.times[0], 0);
      expect(s.times[1], closeTo(1 / 30, 1e-7)); // stored as f32
      expect(s.translations.sublist(9, 12), [2, 0, 0]);
      expect(s.rotations.sublist(8, 12), [
        0,
        0,
        closeTo(0.6, 1e-6),
        closeTo(0.8, 1e-6),
      ]);
      final k = a.values.last.transformKeys!;
      expect(k.times, [0, 0.5]);
      expect(k.interpolate, [true, false]);
      expect(k.translations[1], closeTo(0.98, 1e-6));
      expect(a.values.last.skeletal, isNull);
    },
  );
}

MetaObject _transform(List<double> q, List<double> t) =>
    MetaObject('Transform', fields: {'mRot': q, 'mTrans': t});

MetaObject _base(String t) => MetaObject(
  'AnimationValueInterfaceBase',
  fields: {'mName': const MetaSymbol(0), 'mFlags': 0},
);

/// An Animation v4 file holding (type, values, value flags) groups.
MetaFile animFile({required List<(String, List<Object?>, int)> values}) {
  final flat = [for (final (_, vs, _) in values) ...vs];
  return metaFileOf(
    MetaObject(
      'Animation',
      fields: {
        'mVersion': 4,
        'mFlags': 0,
        'mName': const MetaSymbol(0),
        'mLength': 1.0,
        'mAdditiveMask': 0.0,
        'mToolProps': null,
      },
      extra: {
        'valueCount': flat.length,
        'bufferSize': 0,
        'types': [for (final (t, vs, _) in values) (t, vs.length, 0)],
        'values': flat,
        'valueFlags': [
          for (final (_, vs, f) in values) ...List.filled(vs.length, f),
        ],
        'marker': 0,
        'valueNames': List.filled(flat.length, const MetaSymbol(0)),
      },
    ),
  );
}

/// SkeletonPoseValue: frames[sample][bone] = (q, t), samples at i/30 s.
MetaObject spv({
  required List<int> bones,
  required List<List<(List<double>, List<double>)>> frames,
}) => MetaObject(
  'SkeletonPoseValue',
  fields: {
    'Baseclass_AnimationValueInterfaceBase': _base('SkeletonPoseValue'),
    'mBones': [
      for (final b in bones)
        MetaObject(
          'SkeletonPoseValue::BoneEntry',
          fields: {'mName': MetaSymbol(b), 'mFlags': 0x200},
        ),
    ],
    'mSamples': [
      for (final (i, f) in frames.indexed)
        MetaObject(
          'SkeletonPoseValue::Sample',
          fields: {
            'mTime': i / 30,
            'mRecipTimeToNextSample': 30.0,
            'mValues': [for (final (q, t) in f) _transform(q, t)],
            'mTangents': List.filled(bones.length, 0),
          },
        ),
    ],
  },
);

/// `KeyframedValue<Transform>` with keys (time, interpolate, q, t).
MetaObject kvTransform({
  required List<(double, bool, List<double>, List<double>)> keys,
}) => MetaObject(
  'KeyframedValue<Transform>',
  fields: {
    'Baseclass_AnimatedValueInterface<T>': MetaObject(
      'AnimatedValueInterface<Transform>',
      fields: {
        'Baseclass_AnimationValueInterfaceBase': _base('KeyframedValue'),
      },
    ),
    'Baseclass_KeyframedValueInterface': null,
    'mMinVal': _transform([0, 0, 0, 1], [0, 0, 0]),
    'mMaxVal': _transform([0, 0, 0, 1], [0, 0, 0]),
    'mSamples': [
      for (final (t, interp, q, tr) in keys)
        MetaObject(
          'KeyframedValue<Transform>::Sample',
          fields: {
            'mTime': t,
            'mbInterpolateToNextKey': interp,
            'mTangentMode': 0,
            'mValue': _transform(q, tr),
          },
        ),
    ],
  },
);
