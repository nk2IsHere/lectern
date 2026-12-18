import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;
import 'package:vector_math/vector_math.dart';

import 'particle.dart';
import 'particles.g.dart';
import 'sprites.dart';
import 'store.dart';

/// The vertex layout of a bucket's draw: POSITION, TANGENT, COLOR1 (float4
/// each), COLOR0 (RGBA8), then NORMAL0 (streaks and Face Direction),
/// NORMAL1 (the 3D rotation path), TEXCOORD2 (lighting) and TEXCOORD0
/// (the corner), four vertices a particle (formats/s2/particles.md "The
/// vertex fill").
///
/// With [wideColour] the draw reads COLOR0 as four floats after TEXCOORD0,
/// with the channels above 1 that the byte clamps. Values up to 1 keep the
/// byte's steps.
class ParticleLayout {
  const ParticleLayout({
    this.facing = false,
    this.rotation3d = false,
    this.lighting = false,
    this.wideColour = false,
  });
  final bool facing, rotation3d, lighting, wideColour;

  int get stride =>
      52 +
      (facing ? 16 : 0) +
      (rotation3d ? 16 : 0) +
      (lighting ? 4 : 0) +
      8 +
      (wideColour ? 16 : 0);

  // alloc-cold: read when a bucket's keys or the range change.
  /// Each attribute's (semantic, index) → (DXGI format, byte offset).
  Map<(String, int), (String, int)> get attributes {
    var o = 52;
    final out = <(String, int), (String, int)>{
      ('POSITION', 0): ('R32G32B32A32_FLOAT', 0),
      ('TANGENT', 0): ('R32G32B32A32_FLOAT', 16),
      ('COLOR', 1): ('R32G32B32A32_FLOAT', 32),
      ('COLOR', 0): ('R8G8B8A8_UNORM', 48),
    };
    if (facing) {
      out[('NORMAL', 0)] = ('R32G32B32A32_FLOAT', o);
      o += 16;
    }
    if (rotation3d) {
      out[('NORMAL', 1)] = ('R32G32B32A32_FLOAT', o);
      o += 16;
    }
    if (lighting) {
      out[('TEXCOORD', 2)] = ('R32_FLOAT', o);
      o += 4;
    }
    out[('TEXCOORD', 0)] = ('R32G32_FLOAT', o);
    if (wideColour) out[('COLOR', 0)] = ('R32G32B32A32_FLOAT', o + 8);
    return out;
  }
}

/// Native memory that a fill writes its vertices into, which the block store
/// of the plan writer then takes without a copy.
abstract interface class VertexBlocks {
  /// A block of [length] bytes, the caller's until the store takes it.
  Uint8List reserve(int length);

  /// The address of the reserved [block].
  int addressOf(Uint8List block);

  /// The first [length] bytes of the reserved [block], reserved in its
  /// place.
  Uint8List trim(Uint8List block, int length);

  /// Frees [block] unless the store took it.
  void unreserve(Uint8List block);
}

/// The blocks of the plan writer's store on this isolate, null when its
/// plans carry their bytes. The fills of each frame reserve their vertices
/// from it.
VertexBlocks? vertexBlocks;

/// The view a fill is for: the camera's place and its forward axis (the
/// direction it looks along), in the bucket's space.
class FillView {
  const FillView(this.position, this.forward);
  final Vector3 position, forward;
}

/// The fill of one bucket for one view: the particles sorted by the
/// emitter's Sort Mode, those inside the near and far fade ends written as
/// four vertices each, the colour faded and packed as the exe's fill does.
/// [sprite] is the bucket's row of its store's sprite runs. The emitters'
/// values come from their `look` columns ([ParticleStore.writeLooks]). The
/// fill keeps each particle's last rotation with its cosine and sine in its
/// record. A layout's wide colour is multiplied by [gain]. Returns the
/// vertex bytes and the particle count. With [blocks] the bytes are a block
/// reserved from it. Else with [into] they are a view of one of its
/// buffers, which the third fill into it after this one writes over. Each
/// step rounds where the vectors' float32 storage rounded it.
(Uint8List, int) fillBucket(
  Bucket bucket,
  ParticleLayout layout,
  FillView view, {
  required int sprite,
  double gain = 1,
  FillBuffer? into,
  VertexBlocks? blocks,
}) {
  final st = bucket.store, t = st.tables, id = bucket.id;
  final v = _view, vp = view.position.storage, vf = view.forward.storage;
  for (var c = 0; c < 3; c++) {
    v[c] = vp[c];
    v[3 + c] = vf[c];
  }
  final n = st.count(id);
  final m = _cull(t, st.fAt(id), st.dAt(id), n, v);
  final stride = layout.stride;
  final size = m * 4 * stride;
  final Uint8List bytes;
  final Float32List floats;
  if (blocks != null && size > 0) {
    bytes = blocks.reserve(size);
    // alloc: the buffer of each reserved block
    final buffer = bytes.buffer;
    // alloc: a float view of each reserved block
    floats = buffer.asFloat32List(bytes.offsetInBytes, size >> 2);
  } else if (into == null) {
    bytes = Uint8List(size);
    floats = bytes.buffer.asFloat32List();
  } else {
    into._reserve(size);
    bytes = into._bytes;
    floats = into._floats;
  }
  _write(bytes, floats, m, layout, t, st.sprites.runs, sprite, gain, v);
  _keep(t, st.dAt(id), n);
  // alloc: the result of a fill into its own bytes
  if (into == null || (blocks != null && size > 0)) return (bytes, m);
  // alloc: a view of a kept buffer per bucket a frame
  return (Uint8List.sublistView(bytes, 0, size), m);
}

/// [fillBucket]'s fill of the [n] records at [fAt] and [dAt] of [t] into
/// [bytes] and [floats], which have room for all of them, for the view
/// [view] (place, then forward). Returns the particles written.
int fillRecords(
  S2particlesTables t,
  RunTable runs,
  int fAt,
  int dAt,
  int n,
  ParticleLayout layout,
  Float64List view,
  int sprite,
  double gain,
  Uint8List bytes,
  Float32List floats,
) {
  final m = _cull(t, fAt, dAt, n, view);
  _write(bytes, floats, m, layout, t, runs, sprite, gain, view);
  _keep(t, dAt, n);
  return m;
}

/// The place and forward axis of the fill under way.
final _view = Float64List(6);

/// Reads the [n] records at [fAt] and [dAt] into the fill's copy, then
/// sorts by the emitter's Sort Mode those inside the near and far fade
/// ends that show into [_idx] over [_order]. Returns their count.
int _cull(S2particlesTables t, int fAt, int dAt, int n, Float64List view) {
  _stamp++;
  _lookCount = 0;
  if (_depths.length < n) _grow(n);
  // The fill reads and writes the bucket's records in a copy of its own
  // lists. Reads of the store's lists here boxed their doubles.
  final fs = _records, ds = _recordDoubles, em = t.emitter;
  fs.setRange(0, n * fWords, t.particles.fData, fAt);
  ds.setRange(0, n * dWords, t.particles.dData, dAt);
  final depths = _depths, keys = _keys, order = _order;
  var m = 0;
  for (var i = 0; i < n; i++) {
    final fo = i * fWords, dof = i * dWords;
    final l = _lookOf(em, ds[dof + dEmitter].toInt()), look = _looks;
    // The place less view.position, then its dot with forward.
    final rx = ucrt.r32(fs[fo] - view[0]);
    final ry = ucrt.r32(fs[fo + 1] - view[1]);
    final rz = ucrt.r32(fs[fo + 2] - view[2]);
    final radius = math.max(ds[dof + dSizeX], ds[dof + dSizeY]);
    final d = radius + (rx * view[3] + ry * view[4] + rz * view[5]);
    depths[i] = d;
    if (look[l + lVisible] == 0) continue;
    if (!(look[l + lFadeNearEnd] < d && d < look[l + lFadeFarEnd])) continue;
    var wa = 0.0, wd = 0.0;
    switch (look[l + lSort].toInt()) {
      case 2:
        wd = 1.0;
      case 3:
        wa = -1.0;
      case 4:
        wa = 1.0;
    }
    keys[m] = wa * ds[dof + dAge] + wd * d;
    order[m++] = i;
  }
  final sortMode = n == 0
      ? 1
      : _looks[_lookOf(em, ds[dEmitter].toInt()) + lSort].toInt();
  final idx = _idx;
  for (var i = 0; i < m; i++) {
    idx[i] = i;
  }
  // Descending by the key: by distance draws far first.
  if (sortMode != 1) _sortDescending(idx, _merge, keys, 0, m);
  return m;
}

/// Writes the [m] particles that [_cull] kept as four vertices each.
void _write(
  Uint8List bytes,
  Float32List floats,
  int m,
  ParticleLayout layout,
  S2particlesTables t,
  RunTable runs,
  int sprite,
  double gain,
  Float64List view,
) {
  final stride = layout.stride, em = t.emitter;
  final fs = _records, ds = _recordDoubles, order = _order, idx = _idx;
  bytes.fillRange(0, m * 4 * stride, 0);
  var at = 0;
  for (var j = 0; j < m; j++) {
    final pi = order[idx[j]];
    final fo = pi * fWords, dof = pi * dWords;
    _vertex(
      bytes,
      floats,
      at,
      stride,
      layout,
      fs,
      fo,
      ds,
      dof,
      _looks,
      _lookOf(em, ds[dof + dEmitter].toInt()),
      _depths[pi],
      view,
      runs.run(sprite, ds[dof + dFrameIndex].toInt()),
      gain,
    );
    at += 4 * stride;
  }
}

/// Writes back the rotations, cosines and sines that the vertices kept in
/// the fill's copy of the [n] records at [dAt].
void _keep(S2particlesTables t, int dAt, int n) =>
    t.particles.dData.setRange(dAt, dAt + n * dWords, _recordDoubles);

/// The vertices of a bucket's fills in three buffers that take turns, kept
/// from frame to frame and grown as a fill needs more. A plan that holds the
/// vertices of a fill keeps them while two more fills go into the others.
final class FillBuffer {
  // alloc: once per bucket
  final _all = List<Uint8List>.filled(3, _empty);
  // alloc: once per bucket
  final _allFloats = List<Float32List>.filled(3, _noFloats);
  int _at = 0;
  Uint8List _bytes = _empty;
  Float32List _floats = _noFloats;

  static final _empty = Uint8List(0);
  static final _noFloats = Float32List(0);

  void _reserve(int n) {
    _at = (_at + 1) % 3;
    if (_all[_at].length < n) _grow(n);
    _bytes = _all[_at];
    _floats = _allFloats[_at];
  }

  // alloc-cold: a bucket with more particles than in any fill before.
  void _grow(int n) {
    final b = _all[_at] = Uint8List(n + (n >> 1) + 15 & ~15);
    _allFloats[_at] = b.buffer.asFloat32List();
  }
}

/// Sorts [idx] from [lo] to [hi] by [keys] at each index, largest first,
/// keeping the order of equal keys, with [tmp] as scratch.
void _sortDescending(
  Int32List idx,
  Int32List tmp,
  Float64List keys,
  int lo,
  int hi,
) {
  if (hi - lo < 2) return;
  final mid = (lo + hi) >> 1;
  _sortDescending(idx, tmp, keys, lo, mid);
  _sortDescending(idx, tmp, keys, mid, hi);
  var i = lo, j = mid, k = lo;
  while (i < mid && j < hi) {
    tmp[k++] = _below(keys[idx[i]], keys[idx[j]]) ? idx[j++] : idx[i++];
  }
  while (i < mid) {
    tmp[k++] = idx[i++];
  }
  while (j < hi) {
    tmp[k++] = idx[j++];
  }
  for (var x = lo; x < hi; x++) {
    idx[x] = tmp[x];
  }
}

/// Whether `a.compareTo(b) < 0`, without the boxes of the call: -0.0 is
/// below 0.0 and NaN above every other double.
@pragma('vm:prefer-inline')
bool _below(double a, double b) {
  if (a < b) return true;
  if (a > b) return false;
  if (a == b) return a == 0 && a.isNegative && !b.isNegative;
  return !a.isNaN;
}

var _depths = Float64List(0), _keys = Float64List(0);
var _order = Int32List(0), _idx = Int32List(0), _merge = Int32List(0);
var _records = Float32List(0), _recordDoubles = Float64List(0);

// alloc-cold: a bucket with more particles than any before.
void _grow(int n) {
  _records = Float32List(n * 2 * fWords);
  _recordDoubles = Float64List(n * 2 * dWords);
  _depths = Float64List(n * 2);
  _keys = Float64List(n * 2);
  _order = Int32List(n * 2);
  _idx = Int32List(n * 2);
  _merge = Int32List(n * 2);
}

/// The rotation of the last particle written and its cosine and sine, in a
/// typed list. A top-level double boxes each value written to it.
final _last = Float64List(3)..[0] = double.nan;

const _cornerX = [-1.0, 1.0, 1.0, -1.0], _cornerY = [-1.0, -1.0, 1.0, 1.0];

/// A colour channel as the fill packs it.
@pragma('vm:prefer-inline')
int _byte(double v) => (_unit(ucrt.r32(v)) * 255).truncate();

/// [v]`.clamp(0.0, 1.0)` without the call, which boxes its receiver and
/// its result. As in that call, -0.0 gives 0.0 and NaN gives 1.0.
@pragma('vm:prefer-inline')
double _unit(double v) => v < 0 || (v == 0 && v.isNegative)
    ? 0.0
    : v > 1 || v.isNaN
    ? 1.0
    : v;

/// A colour channel of a wide colour. Up to 1 it is the byte's value and
/// above 1 the channel itself.
double _wide(double v, int byte) {
  final r = ucrt.r32(v);
  return r > 1 ? r : byte / 255;
}

/// Writes the particle of the records at [fo] of [fs] and [dof] of [ds] as
/// four vertices at byte [at] of [bytes], whose floats [floats] views. The
/// vertices differ only in their corner.
@pragma('vm:prefer-inline')
void _vertex(
  Uint8List bytes,
  Float32List floats,
  int at,
  int stride,
  ParticleLayout layout,
  Float32List fs,
  int fo,
  Float64List ds,
  int dof,
  Float64List look,
  int l,
  double d,
  Float64List view,
  int run,
  double gain,
) {
  var px = fs[fo], py = fs[fo + 1], pz = fs[fo + 2];
  final cameraBias = look[l + lCameraBias];
  if (cameraBias != 0) {
    // v = view.position - pos, v scaled by 1/|v| × bias, added to pos, each
    // step stored in float32 as the vectors did.
    var vx = ucrt.r32(view[0] - px),
        vy = ucrt.r32(view[1] - py),
        vz = ucrt.r32(view[2] - pz);
    final l2 = vx * vx + vy * vy + vz * vz;
    final len = l2 - 1e-20 >= 0 ? math.sqrt(l2) : 1.0;
    final sc = 1 / len * cameraBias;
    vx = ucrt.r32(vx * sc);
    vy = ucrt.r32(vy * sc);
    vz = ucrt.r32(vz * sc);
    px = ucrt.r32(px + vx);
    py = ucrt.r32(py + vy);
    pz = ucrt.r32(pz + vz);
  }
  final s = look[l + lGeometryScale];
  final sx = s * ds[dof + dSizeX], sy = s * ds[dof + dSizeY];
  final rotation = ds[dof + dRotation];
  var r =
      (look[l + lRotationPP] != 0 ? rotation : 0.0) +
      look[l + lGeometryRotation];
  if (!layout.facing) r += rotation;
  // A particle keeps its rotation from frame to frame unless it spins. The
  // particles of a bucket often share their rotation too. Its own or the
  // last particle's sine and cosine are taken again for the same double.
  final double c, sn;
  final had = ds[dof + dFillRotation];
  if (r == had && r.isNegative == had.isNegative) {
    c = ds[dof + dFillCos];
    sn = ds[dof + dFillSin];
  } else {
    final last = _last;
    final lastR = last[0];
    if (!(r == lastR && r.isNegative == lastR.isNegative)) {
      last[0] = r;
      last[1] = ucrt.cosf(r);
      last[2] = ucrt.sinf(r);
    }
    c = last[1];
    sn = last[2];
    ds
      ..[dof + dFillRotation] = r
      ..[dof + dFillCos] = c
      ..[dof + dFillSin] = sn;
  }
  // The sprite frame: Type Random's fixed frame, else the run's.
  final frameIndex = ds[dof + dFrameIndex].toInt();
  final fixed = frameIndex < 0;
  final start = fixed ? ~frameIndex : run >> 16;
  final count = fixed ? 1 : run & 0xffff;
  // The sum converts in place, where the release compile made
  // count.toDouble() a call that allocates a double.
  final countD = count + 0.0;
  final age = ds[dof + dAge];
  final t = ucrt.fmodf(age * ds[dof + dFrameRate], countD);
  final f = t - (count - 0.01) >= 0 ? count - 0.01 : t;
  final z = f + start;
  final w = ucrt.fmodf(f.floorToDouble() + 1, countD) + start;
  final fade = _fade(look, l, d);
  final gi = look[l + lGlobalIntensity];
  final tx = look[l + lTintX], ty = look[l + lTintX + 1];
  final tz = look[l + lTintX + 2], tw = look[l + lTintX + 3];
  final qr = ds[dof + dR], qg = ds[dof + dG], qb = ds[dof + dB];
  final c0 = _byte(qr * (gi * tx)), c1 = _byte(qg * (gi * ty));
  final c2 = _byte(qb * (gi * tz)), c3 = _byte((fade * ds[dof + dA]) * tw);
  final o = at >> 2;
  floats
    ..[o] = px
    ..[o + 1] = py
    ..[o + 2] = pz
    ..[o + 3] = look[l + lColorCorrection]
    ..[o + 4] = sx * c
    ..[o + 5] = -(sy * sn)
    ..[o + 6] = sx * sn
    ..[o + 7] = sy * c
    ..[o + 8] = age / ds[dof + dLife]
    ..[o + 9] = ds[dof + dAnimRow]
    ..[o + 10] = z
    ..[o + 11] = w;
  bytes
    ..[at + 48] = c0
    ..[at + 49] = c1
    ..[at + 50] = c2
    ..[at + 51] = c3;
  var p = o + 13;
  if (layout.facing) {
    floats
      ..[p] = fs[fo + vX]
      ..[p + 1] = fs[fo + vY]
      ..[p + 2] = fs[fo + vZ]
      ..[p + 3] = 0;
    p += 4;
  }
  if (layout.rotation3d) {
    floats
      ..[p] = fs[fo + qX]
      ..[p + 1] = fs[fo + qY]
      ..[p + 2] = fs[fo + qZ]
      ..[p + 3] = fs[fo + qW];
    p += 4;
  }
  if (layout.lighting) floats[p++] = look[l + lLighting];
  final corner = p - o;
  floats
    ..[p] = _cornerX[0]
    ..[p + 1] = _cornerY[0];
  if (layout.wideColour) {
    floats
      ..[p + 2] = _wide(qr * (gi * tx), c0) * gain
      ..[p + 3] = _wide(qg * (gi * ty), c1) * gain
      ..[p + 4] = _wide(qb * (gi * tz), c2) * gain
      ..[p + 5] = c3 / 255;
  }
  for (var v = 1; v < 4; v++) {
    final b = at + v * stride;
    bytes.setRange(b, b + stride, bytes, at);
    final fc = (b >> 2) + corner;
    floats
      ..[fc] = _cornerX[v]
      ..[fc + 1] = _cornerY[v];
  }
}

/// The fill's fade at depth [d]: near and far ramps, Global Alpha and the
/// camera-angle alpha (only when Global Camera Angle Alpha is set; the
/// port leaves it at 1, as no Ep201 emitter sets it).
double _fade(Float64List look, int l, double d) {
  final nearStart = look[l + lFadeNearStart], nearEnd = look[l + lFadeNearEnd];
  final farStart = look[l + lFadeFarStart], farEnd = look[l + lFadeFarEnd];
  final near = _unit(
    (d - nearEnd) * (1 / math.max(nearStart - nearEnd, 0.001)),
  );
  final far = _unit((farStart - d) * (1 / math.max(farEnd - farStart, 0.001)));
  return far * near * look[l + lGlobalAlpha];
}

/// The `look` values of the emitters that the fill under way has read, a
/// run of [EmitterTable.lookStride] each in [_looks] from the offset in
/// [_lookAt], read once per fill ([_stamp]) from the store's columns.
var _looks = Float64List(0), _lookAt = Int32List(0), _lookStamps = Int32List(0);
int _stamp = 0, _lookCount = 0;

/// The offset in [_looks] of emitter [id]'s values in this fill.
@pragma('vm:prefer-inline')
int _lookOf(EmitterTable em, int id) {
  if (id < _lookStamps.length && _lookStamps[id] == _stamp) return _lookAt[id];
  return _readLook(em, id);
}

int _readLook(EmitterTable em, int id) {
  if (id >= _lookStamps.length) _growStamps(id + 1);
  final at = _lookCount * EmitterTable.lookStride;
  if (at + EmitterTable.lookStride > _looks.length) {
    // alloc: more emitters in one fill than in any before
    _looks = Float64List(2 * (at + EmitterTable.lookStride))
      ..setRange(0, at, _looks);
  }
  final looks = _looks;
  for (var k = 0; k < EmitterTable.lookStride; k++) {
    looks[at + k] = em.look(id, k);
  }
  _lookCount++;
  _lookStamps[id] = _stamp;
  _lookAt[id] = at;
  return at;
}

// alloc-cold: an emitter entity past those of any fill before
void _growStamps(int n) {
  _lookStamps = Int32List(2 * n)..setRange(0, _lookStamps.length, _lookStamps);
  _lookAt = Int32List(2 * n)..setRange(0, _lookAt.length, _lookAt);
}

/// Six u16 indices a quad for [count] particles (q: 4q, 4q+1, 4q+2, 4q+2,
/// 4q+3, 4q), as the exe's shared quad index buffer.
Uint8List quadIndices(int count) {
  final b = ByteData(count * 12);
  for (var q = 0; q < count; q++) {
    for (final (i, v) in const [0, 1, 2, 2, 3, 0].indexed) {
      b.setUint16((q * 6 + i) * 2, q * 4 + v, Endian.little);
    }
  }
  return b.buffer.asUint8List();
}
