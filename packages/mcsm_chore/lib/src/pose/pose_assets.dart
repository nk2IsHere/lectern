import 'dart:ffi';
import 'dart:typed_data';

import 'package:prismarine_ecs/prismarine_ecs.dart';
import 'package:vector_math/vector_math.dart';

import '../clip/clip.dart';
import '../mix/groups.dart';
import '../mix/mixer.dart' show JointValue;
import '../model/curve.dart';
import '../slice/slice_index.dart' show SkeletonData;

/// The skeletons, plans, samplers, key pools, masks and mirror constants
/// that the pose system reads, in asset tables. The sim's isolate adds a row
/// at the first use of a skeleton, a plan or a mask and does not change it
/// after. A table that is full is made again at twice its size. Then
/// [generation] moves.
final class PoseAssets {
  // alloc-cold: once per pose store
  PoseAssets({int scale = 1})
    : skeletons = PoseBook('pose skeletons', _skeletonFields, 32 * scale, {
        'rest': 2048 * scale,
        'scale': 2048 * scale,
        'adjust': 2048 * scale,
        'hasAdjust': 2048 * scale,
        'slot': 2048 * scale,
      }),
      masks = PoseBook('pose masks', _maskFields, 128 * scale, {
        'weight': 8192 * scale,
        'keep': 8192 * scale,
      }),
      plans = PoseBook('pose plans', _planFields, 512 * scale, {
        for (final f in _planFields)
          if (f.pool) f.name: 32768 * scale,
      }),
      samplers = PoseBook('pose samplers', _samplerFields, 32768 * scale, {}),
      keyPools = PoseBook('pose key pools', _keyPoolFields, 1024 * scale, {}),
      mirrors = PoseBook('pose mirrors', _mirrorFields, 512 * scale, {}),
      curves = PoseBook('chore curves', _curveFields, 1024 * scale, {
        'data': 16384 * scale,
        'tangents': 1024 * scale,
      });

  final PoseBook skeletons, masks, plans, samplers, keyPools, mirrors, curves;

  List<PoseBook> get _books => [
    skeletons,
    masks,
    plans,
    samplers,
    keyPools,
    mirrors,
    curves,
  ];

  /// Moves each time a table is made again.
  int generation = 0;

  final _skeletonRows = Expando<int>('pose skeleton row');
  final _maskRows = Expando<int>('pose mask row');
  final _meshRows = Expando<int>('pose mesh row');
  final _poolRows = Expando<int>('pose key pool row');
  final _samplerRows = Expando<int>('pose sampler row');
  final _plansOf = Expando<List<_PlanKey>>('pose plans');
  final _curveRows = Expando<int>('chore curve row');

  /// The descriptors that [PoseAssetViews.attach] takes on another isolate.
  List<AssetDescriptor> describe() => [
    skeletons.table.describe(),
    masks.table.describe(),
    plans.table.describe(),
    samplers.table.describe(),
    keyPools.table.describe(),
    mirrors.table.describe(),
    curves.table.describe(),
  ];

  /// The views of the tables on this isolate.
  PoseAssetViews views() => PoseAssetViews.attach(describe());

  /// Frees every table. No isolate reads them after.
  void close() {
    for (final b in _books) {
      b.close();
    }
  }

  /// Takes the tables that were made again since the last call. The caller
  /// closes them once no worker reads them.
  List<AssetTable> takeRetired() {
    final out = <AssetTable>[];
    for (final b in _books) {
      out.addAll(b.retired);
      b.retired.clear();
    }
    return out;
  }

  /// The row of the float curve [c], made at its first use.
  int curve(Curve<double> c) => _curveRows[c] ?? _addCurve(c);

  // alloc-cold: a curve's first bind
  int _addCurve(Curve<double> c) {
    final n = c.length, perKey = c.keyTangents;
    final row = curves.addRow({
      'data': 2 * n,
      'tangents': perKey == null ? 0 : n,
    }, this);
    final t = curves.table;
    t.u32(_cN)[row] = n;
    // A float curve's tangent modes count as bytes.
    t.i32(_cTangent)[row] = c.sharedTangent.toSigned(8);
    t.u8(_cFlags)[row] = (c.sorted ? 1 : 0) | (perKey == null ? 0 : 2);
    final d = t.f64(_cData), o = t.offsets(_cData)[row];
    d.setRange(o, o + 2 * n, c.keyData);
    if (perKey != null) {
      final tg = t.i32(_cTangents), to = t.offsets(_cTangents)[row];
      for (var i = 0; i < n; i++) {
        tg[to + i] = perKey[i].toSigned(8);
      }
    }
    return _curveRows[c] = row;
  }

  /// The row of [sk], made at its first use.
  int skeleton(SkeletonData sk) => _skeletonRows[sk] ?? _addSkeleton(sk);

  // alloc-cold: a skeleton's first pose
  int _addSkeleton(SkeletonData sk) {
    final b = skeletons;
    final n = sk.joints.length;
    final slots = <String, int>{};
    final slot = Uint32List(n);
    for (var j = 0; j < n; j++) {
      slot[j] = slots.putIfAbsent(sk.joints[j].name, () => slots.length);
    }
    final row = b.addRow({
      'rest': n,
      'scale': n,
      'adjust': n,
      'hasAdjust': n,
      'slot': n,
    }, this);
    final t = b.table;
    t.u32(_sN)[row] = n;
    t.u32(_sNames)[row] = slots.length;
    t.u8(_sUnique)[row] = sk.uniqueNames ? 1 : 0;
    final rest = t.f32(_sRest), scale = t.f64(_sScale);
    final adjust = t.f32(_sAdjust), has = t.u8(_sHasAdjust);
    final slotOut = t.u32(_sSlot);
    final r0 = t.offsets(_sRest)[row], s0 = t.offsets(_sScale)[row];
    final a0 = t.offsets(_sAdjust)[row], h0 = t.offsets(_sHasAdjust)[row];
    final l0 = t.offsets(_sSlot)[row];
    for (var j = 0; j < n; j++) {
      _put7(rest, r0 + j * 7, sk.joints[j].rest);
      final ops = sk.jointOps[j];
      scale[s0 + j] = ops.scale;
      final q = ops.adjust;
      has[h0 + j] = q == null ? 0 : 1;
      if (q != null) adjust.setRange(a0 + j * 4, a0 + j * 4 + 4, q.storage);
      slotOut[l0 + j] = slot[j];
    }
    return _skeletonRows[sk] = row;
  }

  /// The row of a group mask's [weights], made at its first use.
  int mask(List<double> weights) => _maskRows[weights] ?? _addMask(weights);

  // alloc-cold: a mask's first use
  int _addMask(List<double> weights) {
    final row = masks.addRow({'weight': weights.length}, this);
    final t = masks.table;
    final o = t.offsets(_mWeight)[row];
    t.f64(_mWeight).setRange(o, o + weights.length, weights);
    return _maskRows[weights] = row;
  }

  /// The row of the mesh joints [keep] of a run-time skeleton.
  int mesh(List<bool> keep) => _meshRows[keep] ?? _addMesh(keep);

  // alloc-cold: a run-time skeleton's first pose
  int _addMesh(List<bool> keep) {
    final row = masks.addRow({'keep': keep.length}, this);
    final t = masks.table;
    final o = t.offsets(_mKeep)[row], k = t.u8(_mKeep);
    for (var j = 0; j < keep.length; j++) {
      k[o + j] = keep[j] ? 1 : 0;
    }
    return _meshRows[keep] = row;
  }

  /// The joints of a plan.
  int planJoints(int row) => plans.table.u32(_pCount)[row];

  /// The row of the plan of [clip] over [sk] under [gm] and [mirror], made at
  /// its first use. Its joints are the clip's bound pose joints and then its
  /// additive ones. Each has its mask weight and the skeleton joint that it
  /// writes, -1 for none.
  int plan(Clip clip, SkeletonData sk, GroupMask gm, List<int>? mirror) {
    final keys = _plansOf[clip];
    if (keys != null) {
      for (var i = 0; i < keys.length; i++) {
        final k = keys[i];
        if (identical(k.skeleton, sk) &&
            identical(k.mask, gm) &&
            identical(k.mirror, mirror)) {
          return k.row;
        }
      }
    }
    return _addPlan(clip, sk, gm, mirror);
  }

  // alloc-cold: once per clip, skeleton, mask and mirror
  int _addPlan(Clip clip, SkeletonData sk, GroupMask gm, List<int>? mirror) {
    clip.nativePools();
    final (pose, add) = clip.bind(sk, sk.indexOfFn);
    final joints = [...pose, ...add];
    final n = joints.length;
    final weights = gm.weights;
    final count = sk.joints.length;
    final animated = List<bool>.filled(count, false);
    for (final cj in joints) {
      if (cj.joint >= 0 && cj.joint < count) animated[cj.joint] = true;
    }
    final maskJoints = <int>[];
    for (var j = 0; j < count; j++) {
      if (animated[j]) continue;
      final mw = weights?[j] ?? 1.0;
      if (mw > 0) maskJoints.add(j);
    }
    final m = maskJoints.length;
    final row = plans.addRow({
      for (final f in _planFields)
        if (f.pool) f.name: f.name.startsWith('mask') ? m : n,
    }, this);
    final t = plans.table;
    t.u32(_pCount)[row] = n;
    t.u32(_pPoseCount)[row] = pose.length;
    final target = t.i32(_pTarget), weight = t.f64(_pWeight);
    final rot = t.i32(_pRot), trans = t.i32(_pTrans), rest = t.f32(_pRest);
    final mir = t.i32(_pMirror);
    final o = t.offsets(_pTarget)[row], restAt = t.offsets(_pRest)[row];
    for (var i = 0; i < n; i++) {
      final cj = joints[i];
      final additive = i >= pose.length;
      var j = cj.joint;
      var mirrorRow = -1;
      if (mirror != null && cj.mirrors) {
        j = mirror[j];
        final to = j >= 0 && j < count
            ? clip.jointIndex(sk.joints[j].name)
            : null;
        if (j < 0 || j >= count || (!additive && to == null)) {
          j = -1;
        } else {
          mirrorRow = _addMirror(clip, cj, to, additive);
        }
      }
      final mw = j < 0 ? 0.0 : weights?[j] ?? 1.0;
      target[o + i] = j < 0 || mw <= 0 ? -1 : j;
      weight[o + i] = mw;
      final r = clip.rotationOf(cj), tr = clip.translationOf(cj);
      rot[o + i] = r == null ? -1 : _sampler(r);
      trans[o + i] = tr == null ? -1 : _sampler(tr);
      _put7(rest, restAt + i * 7, clip.rest[cj.node]);
      mir[o + i] = mirrorRow;
    }
    final mo = t.offsets(_pMaskJoint)[row];
    final mj = t.i32(_pMaskJoint), mwOut = t.f64(_pMaskWeight);
    for (var k = 0; k < m; k++) {
      mj[mo + k] = maskJoints[k];
      mwOut[mo + k] = weights?[maskJoints[k]] ?? 1.0;
    }
    (_plansOf[clip] ??= []).add(_PlanKey(sk, gm, mirror, row));
    return row;
  }

  /// The row of [s], made at its first plan.
  int _sampler(KeySampler s) => _samplerRows[s] ??= _addSampler(s);

  // alloc-cold: a sampler's first plan
  int _addSampler(KeySampler s) {
    final row = samplers.addRow(const {}, this);
    final t = samplers.table;
    t.u32(_xPool)[row] = _keyPool(s.data);
    t.u32(_xT0)[row] = s.t0;
    t.u32(_xN)[row] = s.n;
    t.u32(_xV0)[row] = s.v0;
    t.u8(_xWidth)[row] = s.width;
    t.u8(_xFlags)[row] = (s.step ? 1 : 0) | (s.sorted ? 2 : 0);
    if (s.n == 1) {
      final one = s.oneValue;
      t.f32(_xOne).setRange(row * 4, row * 4 + one.length, one);
    }
    return row;
  }

  int _keyPool(Float32List data) => _poolRows[data] ?? _addKeyPool(data);

  // alloc-cold: a key pool's first plan
  int _addKeyPool(Float32List data) {
    final address = keyPoolAddress(data);
    if (address == null && data.isNotEmpty) {
      throw StateError(
        'A key pool of a clip is on the heap. Call nativePools on the clip '
        'before its plan.',
      );
    }
    final row = keyPools.addRow(const {}, this);
    final t = keyPools.table;
    t.f64(_kAddress)[row] = (address ?? 0).toDouble();
    t.u32(_kLength)[row] = data.length;
    return _poolRows[data] = row;
  }

  /// The constants of [Clip.sampleMirrored] for [cj] into clip node [to].
  // alloc-cold: a plan's first use
  int _addMirror(Clip clip, ClipJoint cj, int? to, bool additive) {
    final row = mirrors.addRow(const {}, this);
    final c = mirrors.table.f64(_rC);
    final o = row * mirrorWords;
    c[o] = additive ? 1 : 2;
    if (additive) return row;
    final i = cj.node, k = to!;
    final ai = clip.animScaleOf(cj.name, i);
    if (ai != null) {
      c[o + 1] = 1;
      c[o + 2] = ai.x;
      c[o + 3] = ai.y;
      c[o + 4] = ai.z;
    } else {
      final ops = clip.jointOps(i);
      c[o + 5] = ops.scale;
      final r = ops.adjust;
      if (r != null) {
        final conj = Quaternion.copy(r)..conjugate();
        c[o + 6] = 1;
        c[o + 7] = conj.x;
        c[o + 8] = conj.y;
        c[o + 9] = conj.z;
        c[o + 10] = conj.w;
      }
    }
    final ak = clip.animScaleOf(clip.joints[k], k);
    if (ak != null) {
      c[o + 11] = 1;
      c[o + 12] = ak.x;
      c[o + 13] = ak.y;
      c[o + 14] = ak.z;
    } else {
      final ops = clip.jointOps(k);
      c[o + 15] = ops.scale;
      final r = ops.adjust;
      if (r != null) {
        c[o + 16] = 1;
        c[o + 17] = r.x;
        c[o + 18] = r.y;
        c[o + 19] = r.z;
        c[o + 20] = r.w;
      }
    }
    return row;
  }

  static void _put7(Float32List out, int o, JointValue v) {
    final q = v.rotation, t = v.translation;
    out
      ..[o] = q.x
      ..[o + 1] = q.y
      ..[o + 2] = q.z
      ..[o + 3] = q.w
      ..[o + 4] = t.x
      ..[o + 5] = t.y
      ..[o + 6] = t.z;
  }
}

/// The words of one mirror's constants.
const mirrorWords = 24;

final class _PlanKey {
  _PlanKey(this.skeleton, this.mask, this.mirror, this.row);
  final SkeletonData skeleton;
  final GroupMask mask;
  final List<int>? mirror;
  final int row;
}

/// One asset table that is made again larger when it is full.
final class PoseBook {
  // alloc-cold: once per pose store
  PoseBook(this.name, this.fields, this.capacity, Map<String, int> pools)
    : pools = Map.of(pools),
      used = {for (final k in pools.keys) k: 0},
      table = AssetTable.create(
        name,
        rows: capacity,
        fields: fields,
        pools: pools,
      );

  final String name;
  final List<FieldDef> fields;
  int capacity;
  final Map<String, int> pools;
  final Map<String, int> used;
  AssetTable table;
  int rows = 0;

  /// The tables that this book made again, which workers may still read.
  final retired = <AssetTable>[];

  /// Adds a row with [records] in each pool field. Returns the row.
  // alloc-cold: a row of a new skeleton, plan or mask
  int addRow(Map<String, int> records, PoseAssets owner) {
    var grow = rows >= capacity;
    for (final e in records.entries) {
      if (used[e.key]! + e.value > pools[e.key]!) grow = true;
    }
    if (grow) _grow(records, owner);
    final row = rows++;
    for (var f = 0; f < fields.length; f++) {
      if (!fields[f].pool) continue;
      final n = records[fields[f].name] ?? 0;
      table.place(f, row, n);
      used[fields[f].name] = used[fields[f].name]! + n;
    }
    return row;
  }

  // alloc-cold: a full table
  void _grow(Map<String, int> records, PoseAssets owner) {
    if (rows >= capacity) capacity *= 2;
    for (final e in records.entries) {
      while (used[e.key]! + e.value > pools[e.key]!) {
        pools[e.key] = pools[e.key]! * 2;
      }
    }
    final old = table;
    final next = AssetTable.create(
      name,
      rows: capacity,
      fields: fields,
      pools: pools,
    );
    for (var f = 0; f < fields.length; f++) {
      final d = fields[f];
      if (d.pool) {
        final lengths = old.lengths(f);
        for (var r = 0; r < rows; r++) {
          next.place(f, r, lengths[r]);
        }
      }
      final n = d.pool ? used[d.name]! * d.count : rows * d.count;
      final (from, to) = (_view(old, f), _view(next, f));
      if (d.type == FieldType.bit) {
        (to as Uint32List).setRange(0, (n + 31) >> 5, from as Uint32List);
      } else {
        _copy(from, to, n);
      }
    }
    retired.add(old);
    table = next;
    owner.generation++;
  }

  static TypedData _view(AssetTable t, int f) => switch (t.fields[f].type) {
    FieldType.f32 => t.f32(f),
    FieldType.f64 => t.f64(f),
    FieldType.i32 => t.i32(f),
    FieldType.u32 => t.u32(f),
    FieldType.u16 => t.u16(f),
    FieldType.u8 => t.u8(f),
    FieldType.bit => t.bits(f),
  };

  static void _copy(TypedData from, TypedData to, int n) => switch (to) {
    final Float32List l => l.setRange(0, n, from as Float32List),
    final Float64List l => l.setRange(0, n, from as Float64List),
    final Int32List l => l.setRange(0, n, from as Int32List),
    final Uint32List l => l.setRange(0, n, from as Uint32List),
    final Uint16List l => l.setRange(0, n, from as Uint16List),
    final Uint8List l => l.setRange(0, n, from as Uint8List),
    _ => throw StateError('The field type of a pose table is not copied.'),
  };

  void close() {
    table.close();
    for (final t in retired) {
      t.close();
    }
    retired.clear();
  }
}

const _skeletonFields = [
  FieldDef('n', FieldType.u32),
  FieldDef('names', FieldType.u32),
  FieldDef('unique', FieldType.u8),
  FieldDef('rest', FieldType.f32, count: 7, pool: true),
  FieldDef('scale', FieldType.f64, pool: true),
  FieldDef('adjust', FieldType.f32, count: 4, pool: true),
  FieldDef('hasAdjust', FieldType.u8, pool: true),
  FieldDef('slot', FieldType.u32, pool: true),
];
const _sN = 0, _sNames = 1, _sUnique = 2, _sRest = 3, _sScale = 4;
const _sAdjust = 5, _sHasAdjust = 6, _sSlot = 7;

const _maskFields = [
  FieldDef('weight', FieldType.f64, pool: true),
  FieldDef('keep', FieldType.u8, pool: true),
];
const _mWeight = 0, _mKeep = 1;

const _planFields = [
  FieldDef('count', FieldType.u32),
  FieldDef('poseCount', FieldType.u32),
  FieldDef('target', FieldType.i32, pool: true),
  FieldDef('weight', FieldType.f64, pool: true),
  FieldDef('rot', FieldType.i32, pool: true),
  FieldDef('trans', FieldType.i32, pool: true),
  FieldDef('rest', FieldType.f32, count: 7, pool: true),
  FieldDef('mirror', FieldType.i32, pool: true),
  FieldDef('maskJoint', FieldType.i32, pool: true),
  FieldDef('maskWeight', FieldType.f64, pool: true),
];
const _pCount = 0, _pPoseCount = 1, _pTarget = 2, _pWeight = 3, _pRot = 4;
const _pTrans = 5, _pRest = 6, _pMirror = 7, _pMaskJoint = 8;
const _pMaskWeight = 9;

const _samplerFields = [
  FieldDef('pool', FieldType.u32),
  FieldDef('t0', FieldType.u32),
  FieldDef('n', FieldType.u32),
  FieldDef('v0', FieldType.u32),
  FieldDef('width', FieldType.u8),
  FieldDef('flags', FieldType.u8),
  FieldDef('one', FieldType.f32, count: 4),
];
const _xPool = 0, _xT0 = 1, _xN = 2, _xV0 = 3, _xWidth = 4, _xFlags = 5;
const _xOne = 6;

const _keyPoolFields = [
  FieldDef('address', FieldType.f64),
  FieldDef('length', FieldType.u32),
];
const _kAddress = 0, _kLength = 1;

const _mirrorFields = [FieldDef('c', FieldType.f64, count: mirrorWords)];
const _rC = 0;

const _curveFields = [
  FieldDef('n', FieldType.u32),
  FieldDef('tangent', FieldType.i32),
  FieldDef('flags', FieldType.u8),
  FieldDef('data', FieldType.f64, pool: true),
  FieldDef('tangents', FieldType.i32, pool: true),
];
const _cN = 0, _cTangent = 1, _cFlags = 2, _cData = 3, _cTangents = 4;

/// The columns of the pose tables on one isolate for the hot loops. The key
/// pools in native memory are views made at their first read.
final class PoseAssetViews {
  // alloc-cold: once per isolate and generation of the tables
  PoseAssetViews._(List<AssetTable> t)
    : skN = t[0].u32(_sN),
      skNames = t[0].u32(_sNames),
      skUnique = t[0].u8(_sUnique),
      skRestAt = t[0].offsets(_sRest),
      skRest = t[0].f32(_sRest),
      skScaleAt = t[0].offsets(_sScale),
      skScale = t[0].f64(_sScale),
      skAdjustAt = t[0].offsets(_sAdjust),
      skAdjust = t[0].f32(_sAdjust),
      skHasAdjustAt = t[0].offsets(_sHasAdjust),
      skHasAdjust = t[0].u8(_sHasAdjust),
      skSlotAt = t[0].offsets(_sSlot),
      skSlot = t[0].u32(_sSlot),
      maskWeightAt = t[1].offsets(_mWeight),
      maskWeight = t[1].f64(_mWeight),
      maskKeepAt = t[1].offsets(_mKeep),
      maskKeep = t[1].u8(_mKeep),
      planCount = t[2].u32(_pCount),
      planPoseCount = t[2].u32(_pPoseCount),
      planAt = t[2].offsets(_pTarget),
      planTarget = t[2].i32(_pTarget),
      planWeight = t[2].f64(_pWeight),
      planRot = t[2].i32(_pRot),
      planTrans = t[2].i32(_pTrans),
      planRest = t[2].f32(_pRest),
      planMirror = t[2].i32(_pMirror),
      planMaskAt = t[2].offsets(_pMaskJoint),
      planMaskCount = t[2].lengths(_pMaskJoint),
      planMaskJoint = t[2].i32(_pMaskJoint),
      planMaskWeight = t[2].f64(_pMaskWeight),
      xPool = t[3].u32(_xPool),
      xT0 = t[3].u32(_xT0),
      xN = t[3].u32(_xN),
      xV0 = t[3].u32(_xV0),
      xWidth = t[3].u8(_xWidth),
      xFlags = t[3].u8(_xFlags),
      xOne = t[3].f32(_xOne),
      _poolAddress = t[4].f64(_kAddress),
      _poolLength = t[4].u32(_kLength),
      mirror = t[5].f64(_rC),
      curveN = t[6].u32(_cN),
      curveTangent = t[6].i32(_cTangent),
      curveFlags = t[6].u8(_cFlags),
      curveAt = t[6].offsets(_cData),
      curveData = t[6].f64(_cData),
      curveTangentsAt = t[6].offsets(_cTangents),
      curveTangents = t[6].i32(_cTangents);

  // alloc-cold: once per isolate and generation of the tables
  /// The views over the tables of [d], which [PoseAssets.describe] gave.
  factory PoseAssetViews.attach(List<AssetDescriptor> d) =>
      PoseAssetViews._([for (final x in d) AssetTable.attach(x)]);

  final Uint32List skN, skNames;
  final Uint8List skUnique;
  final Uint32List skRestAt, skScaleAt, skAdjustAt, skHasAdjustAt, skSlotAt;
  final Float32List skRest, skAdjust;
  final Float64List skScale;
  final Uint8List skHasAdjust;
  final Uint32List skSlot;
  final Uint32List maskWeightAt, maskKeepAt;
  final Float64List maskWeight;
  final Uint8List maskKeep;
  final Uint32List planCount, planPoseCount, planAt, planMaskAt;
  final Uint32List planMaskCount;
  final Int32List planTarget, planRot, planTrans, planMirror, planMaskJoint;
  final Float64List planWeight, planMaskWeight;
  final Float32List planRest;
  final Uint32List xPool, xT0, xN, xV0;
  final Uint8List xWidth, xFlags;
  final Float32List xOne;
  final Float64List _poolAddress;
  final Uint32List _poolLength;
  final Float64List mirror;

  /// Per curve the key count, the shared tangent mode, the flags (1 sorted,
  /// 2 a tangent per key), the times followed by the values and the tangent
  /// of each key.
  final Uint32List curveN;
  final Int32List curveTangent;
  final Uint8List curveFlags;
  final Uint32List curveAt, curveTangentsAt;
  final Float64List curveData;
  final Int32List curveTangents;

  final _pools = <Float32List?>[];

  /// The keys of key pool [row] as a view of native memory, made at its
  /// first read on this isolate.
  @pragma('vm:prefer-inline')
  Float32List keys(int row) {
    final p = _pools;
    if (row < p.length) {
      final v = p[row];
      if (v != null) return v;
    }
    return _keysOf(row);
  }

  // alloc-cold: a key pool's first read on this isolate
  Float32List _keysOf(int row) {
    while (_pools.length <= row) {
      _pools.add(null);
    }
    final n = _poolLength[row];
    final v = n == 0
        ? Float32List(0)
        : Pointer<Float>.fromAddress(_poolAddress[row].toInt()).asTypedList(n);
    _pools[row] = v;
    return v;
  }
}
