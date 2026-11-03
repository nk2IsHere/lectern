import 'dart:typed_data';

import '../errors.dart';
import '../meta/meta_file.dart';
import '../meta/value.dart';
import 'cspk_s1.dart';
import 'cspk_s2.dart';

/// Keys of a `KeyframedValue<Transform>` (root, single bone or mover).
class TransformKeys {
  TransformKeys(
    this.times,
    this.interpolate,
    this.translations,
    this.rotations,
  );
  final Float32List times;
  final List<bool> interpolate;

  /// n × 3.
  final Float32List translations;

  /// n × 4 (x, y, z, w).
  final Float32List rotations;
}

/// Value kind: the top byte of the value's flags (docs/formats/visual.md).
enum AnimValueKind { skeleton, root, bone, mover, property, other }

class AnimValueS1 {
  AnimValueS1({
    required this.type,
    required this.flags,
    required this.name,
    this.raw,
    this.skeletal,
    this.tracks,
    this.transformKeys,
  });
  final String type;
  final int flags;

  /// The value-name symbol (`valueNames[i]`, else the value's own `mName`).
  final int name;

  /// The value as read (MetaObject / Uint8List); null when built directly.
  final Object? raw;

  /// Non-null for `SkeletonPoseValue` and `CompressedSkeletonPoseKeys`.
  final SkeletalSamples? skeletal;

  /// Non-null for S2's `CompressedSkeletonPoseKeys2` (a channel per bone and
  /// transform part, each with its own times).
  final SkeletalTracks? tracks;

  /// Non-null for `KeyframedValue<Transform>`.
  final TransformKeys? transformKeys;

  AnimValueKind get kind => switch (flags >> 24 & 0xff) {
    8 => AnimValueKind.skeleton,
    9 => AnimValueKind.root,
    3 => AnimValueKind.bone,
    4 => AnimValueKind.mover,
    5 => AnimValueKind.property,
    _ => AnimValueKind.other,
  };
  bool get additive => flags & 0x10000 != 0;
  bool get homogeneous => flags & 0x200 != 0;
}

/// Animation (S1 v4, S2 v5) — formats/telltale/visual/animation.md
/// "Animation".
class AnimationS1 {
  AnimationS1({
    required this.name,
    required this.length,
    required this.additiveMask,
    required this.flags,
    required this.values,
  });

  factory AnimationS1.fromMeta(MetaFile f) {
    final o = f.root as MetaObject;
    if (o.type != 'Animation') {
      throw TelltaleFormatError('not an Animation (${o.type})');
    }
    final types = (o.extra['types'] as List).cast<(String, int, int)>();
    final raws = o.extra['values'] as List;
    final flags = (o.extra['valueFlags'] as List).cast<int>();
    final names = (o.extra['valueNames'] as List?)?.cast<MetaSymbol>();
    final values = <AnimValueS1>[];
    var i = 0;
    for (final (type, count, _) in types) {
      for (var c = 0; c < count; c++, i++) {
        final raw = raws[i];
        values.add(
          AnimValueS1(
            type: type,
            flags: flags[i],
            name: names?[i].crc ?? _ownName(raw),
            raw: raw,
            skeletal: switch (type) {
              'SkeletonPoseValue' => _spv(raw as MetaObject, type),
              'CompressedSkeletonPoseKeys' => decodeCspkS1(
                raw as Uint8List,
                flags: flags[i],
              ),
              _ => null,
            },
            tracks: type == 'CompressedSkeletonPoseKeys2'
                ? decodeCspkS2(raw as Uint8List, flags: flags[i])
                : null,
            transformKeys: type == 'KeyframedValue<Transform>'
                ? _keys(raw as MetaObject)
                : null,
          ),
        );
      }
    }
    return AnimationS1(
      name: (o['mName'] as MetaSymbol).crc,
      length: _f(o['mLength'], 'mLength'),
      additiveMask: _f(o['mAdditiveMask'], 'mAdditiveMask'),
      flags: o['mFlags'] as int,
      values: values,
    );
  }

  final int name;
  final double length, additiveMask;
  final int flags;
  final List<AnimValueS1> values;
}

double _f(Object? v, String what) => switch (v) {
  num n => n.toDouble(),
  MetaF32Bits _ => throw TelltaleFormatError('animation: NaN in $what'),
  _ => throw TelltaleFormatError('animation: $what is ${v.runtimeType}'),
};

int _ownName(Object? raw) {
  MetaObject? o = raw is MetaObject ? raw : null;
  while (o != null) {
    final n = o.fields['mName'];
    if (n is MetaSymbol) return n.crc;
    o =
        (o.fields['Baseclass_AnimationValueInterfaceBase'] ??
                o.fields['Baseclass_AnimatedValueInterface<T>'])
            as MetaObject?;
  }
  return 0;
}

void _transform(Object? tr, Float32List t, Float32List q, int i, String what) {
  final o = tr as MetaObject;
  final rot = o['mRot'] as List, trans = o['mTrans'] as List;
  for (var k = 0; k < 3; k++) {
    t[i * 3 + k] = _f(trans[k], what);
  }
  for (var k = 0; k < 4; k++) {
    q[i * 4 + k] = _f(rot[k], what);
  }
}

SkeletalSamples _spv(MetaObject o, String type) {
  final entries = (o['mBones'] as List).cast<MetaObject>();
  final samples = (o['mSamples'] as List).cast<MetaObject>();
  final b = entries.length, s = samples.length;
  final times = Float32List(s);
  final t = Float32List(s * b * 3), q = Float32List(s * b * 4);
  for (var i = 0; i < s; i++) {
    times[i] = _f(samples[i]['mTime'], '$type mTime');
    final vals = samples[i]['mValues'] as List;
    if (vals.length != b) {
      throw TelltaleFormatError(
        '$type: sample $i has ${vals.length} transforms for $b bones',
      );
    }
    for (var j = 0; j < b; j++) {
      _transform(vals[j], t, q, i * b + j, '$type sample $i bone $j');
    }
  }
  return SkeletalSamples(
    [for (final e in entries) (e['mName'] as MetaSymbol).crc],
    [for (final e in entries) e['mFlags'] as int],
    times,
    t,
    q,
  );
}

TransformKeys _keys(MetaObject o) {
  final samples = (o['mSamples'] as List).cast<MetaObject>();
  final n = samples.length;
  final times = Float32List(n);
  final t = Float32List(n * 3), q = Float32List(n * 4);
  for (var i = 0; i < n; i++) {
    times[i] = _f(samples[i]['mTime'], 'KeyframedValue<Transform> mTime');
    _transform(
      samples[i]['mValue'],
      t,
      q,
      i,
      'KeyframedValue<Transform> key $i',
    );
  }
  return TransformKeys(
    times,
    [for (final s in samples) s['mbInterpolateToNextKey'] as bool],
    t,
    q,
  );
}
