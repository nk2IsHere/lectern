import 'dart:typed_data';

import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

final reg = MetaTypeRegistry.s1;

Object? rt(String type, Object? v) {
  final bytes = (MetaWriter(reg)..write(type, v)).takeBytes();
  final r = MetaReader(bytes, reg);
  final back = r.read(type);
  expect(r.pos, bytes.length);
  expect((MetaWriter(reg)..write(type, back)).takeBytes(), bytes);
  return back;
}

MetaPropertySet emptyPs() => MetaPropertySet(2, 0x100, const [], const []);

MetaObject animation({
  List<(String, List<Object?>)> values = const [],
  bool names = true,
}) {
  final flat = [for (final (_, vs) in values) ...vs];
  return MetaObject(
    'Animation',
    fields: {
      'mVersion': 4,
      'mFlags': 0,
      'mName': const MetaSymbol(0),
      'mLength': 0.0,
      'mAdditiveMask': 0.0,
      'mToolProps': null,
    },
    extra: {
      'valueCount': flat.length,
      'bufferSize': 0,
      'types': [for (final (t, vs) in values) (t, vs.length, 0)],
      'values': flat,
      'valueFlags': List.filled(flat.length, 0),
      'marker': names ? 0 : 1,
      'valueNames': names
          ? List.filled(flat.length, const MetaSymbol(0))
          : null,
    },
  );
}

MetaObject kvFloat() => MetaObject(
  'KeyframedValue<float>',
  fields: {
    'Baseclass_AnimatedValueInterface<T>': MetaObject(
      'AnimatedValueInterface<float>',
      fields: {
        'Baseclass_AnimationValueInterfaceBase': MetaObject(
          'AnimationValueInterfaceBase',
          fields: {'mName': const MetaSymbol(5), 'mFlags': 0},
        ),
      },
    ),
    'Baseclass_KeyframedValueInterface': null,
    'mMinVal': 0.0,
    'mMaxVal': 1.0,
    'mSamples': [
      MetaObject(
        'KeyframedValue<float>::Sample',
        fields: {
          'mTime': 0.0,
          'mbInterpolateToNextKey': true,
          'mTangentMode': 1,
          'mValue': 0.5,
        },
      ),
    ],
  },
);

void main() {
  test('Animation value block: empty, and one KeyframedValue<float>', () {
    expect(
      (rt('Animation', animation()) as MetaObject).extra['values'],
      isEmpty,
    );
    final a =
        rt(
              'Animation',
              animation(
                values: [
                  ('KeyframedValue<float>', [kvFloat()]),
                ],
              ),
            )
            as MetaObject;
    expect((a.extra['values'] as List).single, isA<MetaObject>());
    expect((a.extra['valueNames'] as List).single, isA<MetaSymbol>());
  });

  test(
    'Animation with a CompressedSkeletonPoseKeys value keeps the blob verbatim',
    () {
      final blob = Uint8List.fromList(List.generate(40, (i) => i * 7 & 0xff));
      final a =
          rt(
                'Animation',
                animation(
                  values: [
                    ('CompressedSkeletonPoseKeys', [blob]),
                  ],
                ),
              )
              as MetaObject;
      expect((a.extra['values'] as List).single, blob);
    },
  );

  test('ChoreResource with and without an embedded Chore; Chore tails', () {
    MetaObject res({MetaObject? embedded}) => MetaObject(
      'ChoreResource',
      fields: {
        'mVersion': 2,
        'mResName': const MetaSymbol(1),
        'mResLength': 1.0,
        'mPriority': 0,
        'mFlags': 0,
        'mResourceGroup': '',
        'mhObject': const MetaHandleBase(0, 0),
        'mControlAnimation': animation(),
        'mBlocks': <Object?>[],
        'mbNoPose': false,
        'mbEmbedded': embedded != null,
        'mbEnabled': true,
        'mbIsAgentResource': false,
        'mbViewGraphs': false,
        'mbViewEmptyGraphs': false,
        'mbViewProperties': false,
        'mbViewResourceGroups': false,
        'mResourceProperties': emptyPs(),
        'mResourceGroupInclude': MetaMap([]),
        'mAAStatus': 0,
      },
      extra: embedded == null
          ? {}
          : {
              'embeddedType': 'Chore',
              'embeddedSecond': const MetaU64(0),
              'embedded': embedded,
            },
    );
    MetaObject chore(List<MetaObject> resources) => MetaObject(
      'Chore',
      fields: {
        'mName': 'c',
        'mFlags': 0,
        'mLength': 1.0,
        'mNumResources': resources.length,
        'mNumAgents': 0,
        'mEditorProps': emptyPs(),
        'mChoreSceneFile': '',
        'mRenderDelay': 0,
        'mSynchronizedToLocalization': MetaObject(
          'LocalizeInfo',
          fields: {'mFlags': 0},
        ),
        'mDependencies': null,
        'mToolProps': null,
        'mWalkPaths': MetaMap([]),
      },
      extra: {'resources': resources, 'agents': <MetaObject>[]},
    );
    final c = rt(
      'Chore',
      chore([
        res(),
        res(embedded: chore([res()])),
      ]),
    );
    final resources = (c as MetaObject).extra['resources'] as List;
    expect(resources, hasLength(2));
    expect(
      ((resources[1] as MetaObject).extra['embedded'] as MetaObject).type,
      'Chore',
    );
  });
}
