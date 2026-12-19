part of 'emitter.dart';

/// The elements of an emitter's `look` column.
const _lFadeNearStart = 0, _lFadeNearEnd = 1, _lFadeFarStart = 2;
const _lFadeFarEnd = 3, _lGlobalAlpha = 4, _lTintX = 5;
const _lGeometryRotation = 9, _lPivotX = 10, _lPivotY = 11;
const _lScaleBySpeed = 12, _lSort = 13, _lFlags = 14, _lColumns = 15;
const _lRows = 16, _lCurveRow = 17, _lCurveCount = 18, _lWorld = 19;

/// The bits of `look`'s flags.
const _fLocal = 1, _fStreak = 2, _fPivotOnCorner = 4;

/// The floats of one quad, six vertices.
const _quadFloats = 6 * ParticleQuads.stride;

/// Sets the fields of every vertex of the first [quads] quads of [out] that
/// a fill does not write to those of a fresh [ParticleQuads]: zeros with
/// the normal's z at 1.
void _initQuads(Float32List out, int quads) {
  for (var o = 0; o < quads * _quadFloats; o += ParticleQuads.stride) {
    out
      ..[o + 3] = 0
      ..[o + 4] = 0
      ..[o + 5] = 1
      ..[o + 8] = 0
      ..[o + 9] = 0
      ..[o + 14] = 0
      ..[o + 15] = 0
      ..[o + 16] = 0
      ..[o + 17] = 0;
  }
}

/// The vertex fill of the [live] records from record [o0] of [t], with the
/// emitter's [look] values, the camera of [cam] (position, forward, right
/// and up) and the curves of [curves], into [out], which has room for
/// them all. Writes each quad's age, life and atlas frame into [diag] when
/// it is given. Returns the quads written: the particles sorted, faded and
/// expanded as GameApp.exe's fill does.
int _fillRecords(
  ParticlesTable t,
  CurveReader curves,
  int o0,
  int live,
  Float64List look,
  Float64List cam,
  Float32List out,
  ParticleQuads? diag,
) {
  final s = _scratch;
  s.grow(live);
  final flags = look[_lFlags].toInt();
  final localSpace = flags & _fLocal != 0, streak = flags & _fStreak != 0;
  final pivotOnCorner = flags & _fPivotOnCorner != 0;
  final curveCount = look[_lCurveCount].toInt();
  final curveRow = look[_lCurveRow].toInt();
  final fadeNearStart = look[_lFadeNearStart];
  final fadeNearEnd = look[_lFadeNearEnd];
  final fadeFarStart = look[_lFadeFarStart];
  final fadeFarEnd = look[_lFadeFarEnd];
  final sort = look[_lSort].toInt();
  final world = s.world;
  for (var i = 0; i < 16; i++) {
    world.storage[i] = look[_lWorld + i];
  }
  s.camPosition.setValues(cam[0], cam[1], cam[2]);
  s.camForward.setValues(cam[3], cam[4], cam[5]);
  s.camRight.setValues(cam[6], cam[7], cam[8]);
  s.camUp.setValues(cam[9], cam[10], cam[11]);
  final sp = t.positionData, hold = t.holdData, anim = t.animationData;
  final ages = t.ageData, lives = t.lifeData;
  final wp = s.wp, keys = s.keys, depths = s.depths, order = s.order;
  final lastRow = curveCount - 1;
  var kept = 0;
  for (var i = o0; i < o0 + live; i++) {
    if (hold[i] > 0) continue;
    final pos = s.pos..setValues(sp[i * 3], sp[i * 3 + 1], sp[i * 3 + 2]);
    if (curveCount > 0) {
      // The sample goes to the kept particle's place, which the next kept
      // particle takes over when this one is culled.
      final at = kept * 12;
      final row = anim[i];
      curves.sample(
        curveRow + (row < 0 ? 0 : (row > lastRow ? lastRow : row)),
        ages[i] / lives[i],
        s.samples,
        at,
      );
      final sm = s.samples;
      pos.add(s.t..setValues(sm[at], sm[at + 1], sm[at + 2]));
    }
    if (localSpace) world.transform3(pos);
    final d =
        (s.t
              ..setFrom(pos)
              ..sub(s.camPosition))
            .dot(s.camForward);
    // Culled at or inside the near end and at or past the far end.
    if (d <= fadeNearEnd || d >= fadeFarEnd) continue;
    wp
      ..[kept * 3] = pos.x
      ..[kept * 3 + 1] = pos.y
      ..[kept * 3 + 2] = pos.z;
    order[kept] = i;
    depths[kept] = d;
    keys[kept] = switch (sort) {
      1 => d,
      2 => -ages[i],
      3 => ages[i],
      _ => 0,
    };
    kept++;
  }
  // Sorted descending. The sort is stable, so None keeps bucket order.
  final idx = s.idx..clear();
  for (var k = 0; k < kept; k++) {
    idx.add(k);
  }
  if (sort != 0) {
    mergeSort(idx, compare: (a, b) => keys[b].compareTo(keys[a]));
  }
  final nx = look[_lColumns].toInt(), ny = look[_lRows].toInt();
  // The ints as the arithmetic below converts them, once.
  final nxD = nx.toDouble(), nyD = ny.toDouble();
  final rotWorld = world.getRotation();
  final r2 = s.round;
  const stride = ParticleQuads.stride;
  final cl = t.colorData, frameCounts = t.frameCountData;
  final rates = t.frameRateData, frameStarts = t.frameStartData;
  final rot = t.rotationData, size = t.sizeData, vel0 = t.velocityData;
  final tx = look[_lTintX], ty = look[_lTintX + 1];
  final tz = look[_lTintX + 2], tw = look[_lTintX + 3];
  final globalAlpha = look[_lGlobalAlpha];
  final geometryRotation = look[_lGeometryRotation];
  final pivotX = look[_lPivotX], pivotY = look[_lPivotY];
  final scaleBySpeed = look[_lScaleBySpeed];
  for (var k = 0; k < idx.length; k++) {
    final j = idx[k];
    final q = order[j];
    final px = wp[j * 3], py = wp[j * 3 + 1], pz = wp[j * 3 + 2];
    final d = depths[j];
    // The sample the first loop took (the same particle, age and life),
    // else the identity's.
    final sv = curveCount > 0 ? s.samples : ParticleEmitter._noCurves;
    final so = curveCount > 0 ? j * 12 : 0;
    final o0 = sv[so + 4], o1 = sv[so + 5], o2 = sv[so + 6], o3 = sv[so + 7];
    // Colour: stored × 0.5, clamped as a byte, doubled in the shader, ×
    // the colour curve. The alpha × tint, global alpha and the fades.
    final fadeNear = fadeNearStart == fadeNearEnd
        ? 1.0
        : ParticleEmitter._unit(
            (d - fadeNearEnd) / (fadeNearStart - fadeNearEnd),
          );
    final fadeFar = fadeFarEnd == fadeFarStart
        ? 1.0
        : ParticleEmitter._unit(
            (fadeFarStart - d) / (fadeFarEnd - fadeFarStart),
          );
    final r = ParticleEmitter._byte(cl[q * 4] * tx) * sv[so + 8];
    final g = ParticleEmitter._byte(cl[q * 4 + 1] * ty) * sv[so + 9];
    final b = ParticleEmitter._byte(cl[q * 4 + 2] * tz) * sv[so + 10];
    final a =
        ParticleEmitter._byte(
          cl[q * 4 + 3] * tw * globalAlpha * fadeNear * fadeFar,
        ) *
        sv[so + 11];
    // Frame: x = fmod(rate·age, count) below count − 0.01.
    final age = ages[q], frameCount = frameCounts[q];
    final fc = frameCount.toDouble();
    var x = frameCount <= 0 ? 0.0 : (rates[q] * age) % fc;
    if (x > fc - 0.01) x = fc - 0.01;
    final f = frameStarts[q] + x.floor();
    final col = f % nx, row = (f ~/ nx) % math.max(ny, 1);
    final colD = col.toDouble(), rowD = row.toDouble();
    // Axes: angle = geometry rotation (+ the particle's for sprites).
    final angle = geometryRotation + (streak ? 0 : rot[q]);
    if (!(angle == s.angle && angle.isNegative == s.angle.isNegative)) {
      s
        ..angle = angle
        ..cos = libm.cos(angle)
        ..sin = libm.sin(angle);
    }
    final c = s.cos, sn = s.sin;
    final sx = size[q * 2], sy = size[q * 2 + 1];
    final double v11, v12, v13, v14;
    if (streak) {
      v11 = c * sx;
      v12 = sn * sy;
      v13 = sn * sx;
      v14 = -c * sy;
    } else {
      v11 = c * sx;
      v12 = -sn * sy;
      v13 = sn * sx;
      v14 = c * sy;
    }
    Vector3 axisX, axisY;
    var stretch = 1.0;
    if (streak) {
      final vel = s.vel
        ..setValues(vel0[q * 3], vel0[q * 3 + 1], vel0[q * 3 + 2]);
      if (localSpace) rotWorld.transform(vel);
      final dir = vel.length2 > 0
          ? (s.dir
              ..setFrom(vel)
              ..normalize())
          : (s.dir..setFrom(s.camUp));
      final toCam = s.toCam
        ..setFrom(s.camPosition)
        ..sub(s.pos..setValues(px, py, pz))
        ..normalize();
      final side = dir.crossInto(toCam, s.side);
      axisX = dir;
      axisY = side.length2 > 0
          ? (s.axisY
              ..setFrom(side)
              ..normalize())
          : (s.axisY..setFrom(s.camRight));
      stretch = 1 + vel.length * scaleBySpeed;
    } else {
      axisX = s.camRight;
      axisY = s.camUp;
    }
    final xs = axisX.storage, ys = axisY.storage;
    final base = k * _quadFloats;
    for (var v = 0; v < 6; v++) {
      final o = base + v * stride;
      // Vertices 3 and 4 are corners 0 and 2 again.
      if (v == 3 || v == 4) {
        final from = base + (v - 3) * 2 * stride;
        for (var i = 0; i < 3; i++) {
          out[o + i] = out[from + i];
        }
        out[o + 6] = out[from + 6];
        out[o + 7] = out[from + 7];
      } else {
        var cx = ParticleEmitter._cornerX[v], cy = ParticleEmitter._cornerY[v];
        // The pivot (c31.zw): a sprite's shader moves the corner itself
        // (c + |c|·pivot, i.e. the quad shifted by pivot half-sizes in
        // its own rotated frame: vs 3455/3488/3586/3602 `mad r2,
        // |r2.xxyy|, c31.zzww, r2.xxyy` on v4), the streak's and the
        // quad's (FACING_3D, ROTATION_3D: vs 3504/3618/3682/3762) the
        // offset after the axes and the orientation sample ((X, Y) +=
        // |X, Y|·pivot). Ep106's fireflies (Pivot X 5, Rotation Speed
        // 800) drew as triangles with the second rule.
        if (pivotOnCorner) {
          cx += cx.abs() * pivotX;
          cy += cy.abs() * pivotY;
        }
        final aa = cx * v11 + cy * v13;
        final bb = cx * v12 + cy * v14;
        var xx = aa * o0 + bb * o2;
        var yy = aa * o1 + bb * o3;
        if (!pivotOnCorner) {
          xx += xx.abs() * pivotX;
          yy += yy.abs() * pivotY;
        }
        // pos + axisX·(xx·stretch) + axisY·yy, each step rounded to a
        // float32 as Vector3's scale and add round it. The z goes
        // negated, which commutes with the rounding.
        final sxx = xx * stretch;
        r2[0] = xs[0] * sxx;
        r2[1] = px + r2[0];
        r2[0] = ys[0] * yy;
        out[o] = r2[1] + r2[0];
        r2[0] = xs[1] * sxx;
        r2[1] = py + r2[0];
        r2[0] = ys[1] * yy;
        out[o + 1] = r2[1] + r2[0];
        r2[0] = xs[2] * sxx;
        r2[1] = pz + r2[0];
        r2[0] = ys[2] * yy;
        out[o + 2] = -(r2[1] + r2[0]);
        out[o + 6] = (colD + (1 + cx) / 2) / nxD;
        out[o + 7] = (rowD + (1 - cy) / 2) / nyD;
      }
      out[o + 10] = r;
      out[o + 11] = g;
      out[o + 12] = b;
      out[o + 13] = a;
    }
    if (diag != null) {
      diag._ages[k] = age;
      diag._lives[k] = lives[q];
      diag._frames[k] = f;
    }
  }
  return idx.length;
}

/// The fill's scratch on this isolate, reused from call to call. Every
/// in-place step is the operator it stands for (vector_math's `a + b` is
/// clone()..add(b), `a * s` clone()..scale(s)), and the values are the same
/// float32s.
final class _FillScratch {
  /// Per kept particle its position (3 floats, as the Vector3 that made it
  /// stored them), its depth, sort key, index and curve sample (12 floats).
  Float32List wp = Float32List(0), samples = Float32List(0);
  Float64List keys = Float64List(0), depths = Float64List(0);
  Int32List order = Int32List(0);
  // alloc: once per isolate
  final idx = <int>[];
  final pos = Vector3.zero(), t = Vector3.zero(), vel = Vector3.zero();
  final dir = Vector3.zero(), toCam = Vector3.zero();
  final side = Vector3.zero(), axisY = Vector3.zero();
  final camPosition = Vector3.zero(), camForward = Vector3.zero();
  final camRight = Vector3.zero(), camUp = Vector3.zero();
  final world = Matrix4.zero();

  /// The float32 rounding of the corner sums.
  final round = Float32List(2);

  /// The angle of the last quad and its cosine and sine.
  double angle = double.nan, cos = 1, sin = 0;

  void grow(int n) {
    if (order.length < n) _grow(math.max(n, order.length * 2));
  }

  // alloc-cold: a fill of more particles than any before
  void _grow(int n) {
    wp = Float32List(n * 3);
    samples = Float32List(n * 12);
    keys = Float64List(n);
    depths = Float64List(n);
    order = Int32List(n);
  }
}

// alloc: once per isolate
final _scratch = _FillScratch();

/// [ParticleEmitter.fill]'s copies of its emitter's look and fill columns.
// alloc: once per isolate
final _fillLook = Float64List(ParticlesTable.lookStride);
// alloc: once per isolate
final _fillCam = Float64List(ParticlesTable.fillStride);

/// The fills of the emitters that want one ([EmitterStore.wantFill]), each
/// into the native block at its address with room for all its records. An
/// emitter's drawn is the quads that its fill wrote.
final class _FillStep extends ChunkSystem {
  // alloc-cold: once per store or pool
  _FillStep(this.t, this.curves)
    : super(
        'S1 particle fill',
        Query(t.particles.store, all: [t.particles]),
        writes: [t.particles],
        parallelRows: 2,
      );

  final S1particlesTables t;
  CurveReader curves;
  final _look = Float64List(ParticlesTable.lookStride);
  final _cam = Float64List(ParticlesTable.fillStride);

  @override
  void runChunk(int chunk, int from, int to, int since) {
    final p = t.particles..view(chunk);
    final look = _look, cam = _cam;
    for (var r = from; r < to; r++) {
      if (p.wantAt(r) == 0) continue;
      for (var k = 0; k < ParticlesTable.lookStride; k++) {
        look[k] = p.lookAt(r, k);
      }
      for (var k = 0; k < ParticlesTable.fillStride; k++) {
        cam[k] = p.fillAt(r, k);
      }
      final live = p.countAt(r);
      final address = cam[12].toInt();
      // alloc: a float view of each emitter's block
      final out = Pointer<Float>.fromAddress(
        address,
      ).asTypedList(live * _quadFloats);
      final n = _fillRecords(
        p,
        curves,
        p.lifeOffsetAt(r),
        live,
        look,
        cam,
        out,
        null,
      );
      _initQuads(out, n);
      p
        ..setDrawnAt(r, n)
        ..setWantAt(r, 0);
    }
  }
}
