part of 'emitter.dart';

/// The vertex fill of an emitter's bucket.
extension ParticleFill on ParticleEmitter {
  /// The vertex fill for [camera]: sorted, faded and expanded quads.
  ParticleQuads fill(ParticleCamera camera, [ParticleQuads? into]) {
    final out = into ?? ParticleQuads();
    final p = params;
    if (p.geometry == ParticleGeometry.quad) {
      unsupported.add('quad geometry (rotation 3D; drawn as sprites)');
    }
    if (p.cameraAngleAlpha != 0) unsupported.add('camera angle alpha');
    if (p.animationSmooth) unsupported.add('smooth sprite animation');
    final streak = p.geometry == ParticleGeometry.streak || p.faceDirection;
    // Sprites (with or without Face Direction: PARTICLE_FACING alone) pivot
    // the corner; streaks and quads the expanded offset (see the fill below).
    final pivotOnCorner = p.geometry == ParticleGeometry.sprite;
    final curveRows = curves?.animations ?? const <CurveAnimation>[];
    final st = _store, sp = st.position;
    if (_order.length < st.length) {
      _growKept(math.max(st.length, _order.length * 2));
    }
    final wp = _wp, keys = _keys, depths = _depths, order = _order;
    final lastRow = curveRows.length - 1;
    var kept = 0;
    for (var i = 0; i < st.length; i++) {
      if (st.hold[i] > 0) continue;
      final pos = _pos..setValues(sp[i * 3], sp[i * 3 + 1], sp[i * 3 + 2]);
      if (curveRows.isNotEmpty) {
        // The sample goes to the kept particle's place, which the next kept
        // particle takes over when this one is culled.
        final at = kept * 12;
        if (_samples.length < at + 12) {
          _samples = Float32List(math.max(at + 12, _samples.length * 2))
            ..setAll(0, _samples);
        }
        final row = st.animation[i];
        curveRows[row < 0 ? 0 : (row > lastRow ? lastRow : row)].sample(
          st.age[i] / st.life[i],
          _samples,
          at,
        );
        final s = _samples;
        pos.add(_t..setValues(s[at], s[at + 1], s[at + 2]));
      }
      if (p.localSpace) _world.transform3(pos);
      final d =
          (_t
                ..setFrom(pos)
                ..sub(camera.position))
              .dot(camera.forward);
      // Culled at or inside the near end and at or past the far end.
      if (d <= p.fadeNearEnd || d >= p.fadeFarEnd) continue;
      wp
        ..[kept * 3] = pos.x
        ..[kept * 3 + 1] = pos.y
        ..[kept * 3 + 2] = pos.z;
      order[kept] = i;
      depths[kept] = d;
      keys[kept] = switch (p.sort) {
        ParticleSort.byDistance => d,
        ParticleSort.youngestFirst => -st.age[i],
        ParticleSort.oldestFirst => st.age[i],
        ParticleSort.none => 0,
      };
      kept++;
    }
    // Sorted descending; stable so None keeps bucket order.
    final idx = _idx..clear();
    for (var k = 0; k < kept; k++) {
      idx.add(k);
    }
    if (p.sort != ParticleSort.none) {
      mergeSort(idx, compare: (a, b) => keys[b].compareTo(keys[a]));
    }
    out
      .._reserve(idx.length)
      ..count = idx.length;
    final nx = sprite?.columns ?? 1, ny = sprite?.rows ?? 1;
    // The ints as the arithmetic below converts them, once.
    final nxD = nx.toDouble(), nyD = ny.toDouble();
    final rotWorld = _world.getRotation();
    final vx = out.vertices, r2 = _round;
    const stride = ParticleQuads.stride;
    for (var k = 0; k < idx.length; k++) {
      final j = idx[k];
      final q = order[j];
      final px = wp[j * 3], py = wp[j * 3 + 1], pz = wp[j * 3 + 2];
      final d = depths[j];
      // The sample the first loop took (the same particle, age and life),
      // else the identity's.
      final sv = curveRows.isNotEmpty ? _samples : ParticleEmitter._noCurves;
      final so = curveRows.isNotEmpty ? j * 12 : 0;
      final o0 = sv[so + 4], o1 = sv[so + 5], o2 = sv[so + 6], o3 = sv[so + 7];
      // Colour: stored × 0.5, clamped as a byte, doubled in the shader, ×
      // the colour curve; alpha × tint, global alpha and the fades.
      final fadeNear = p.fadeNearStart == p.fadeNearEnd
          ? 1.0
          : ParticleEmitter._unit(
              (d - p.fadeNearEnd) / (p.fadeNearStart - p.fadeNearEnd),
            );
      final fadeFar = p.fadeFarEnd == p.fadeFarStart
          ? 1.0
          : ParticleEmitter._unit(
              (p.fadeFarStart - d) / (p.fadeFarEnd - p.fadeFarStart),
            );
      final cl = st.color;
      final r = ParticleEmitter._byte(cl[q * 4] * p.tint.x) * sv[so + 8];
      final g = ParticleEmitter._byte(cl[q * 4 + 1] * p.tint.y) * sv[so + 9];
      final b = ParticleEmitter._byte(cl[q * 4 + 2] * p.tint.z) * sv[so + 10];
      final a =
          ParticleEmitter._byte(
            cl[q * 4 + 3] * p.tint.w * p.globalAlpha * fadeNear * fadeFar,
          ) *
          sv[so + 11];
      // Frame: x = fmod(rate·age, count) below count − 0.01.
      final age = st.age[q], frameCount = st.frameCount[q];
      final fc = frameCount.toDouble();
      var x = frameCount <= 0 ? 0.0 : (st.frameRate[q] * age) % fc;
      if (x > fc - 0.01) x = fc - 0.01;
      final f = st.frameStart[q] + x.floor();
      final col = f % nx, row = (f ~/ nx) % math.max(ny, 1);
      final colD = col.toDouble(), rowD = row.toDouble();
      // Axes: angle = geometry rotation (+ the particle's for sprites).
      final angle = p.geometryRotation + (streak ? 0 : st.rotation[q]);
      if (!(angle == _angle && angle.isNegative == _angle.isNegative)) {
        _angle = angle;
        _cos = libm.cos(angle);
        _sin = libm.sin(angle);
      }
      final c = _cos, s = _sin;
      final sx = st.size[q * 2], sy = st.size[q * 2 + 1];
      final double v11, v12, v13, v14;
      if (streak) {
        v11 = c * sx;
        v12 = s * sy;
        v13 = s * sx;
        v14 = -c * sy;
      } else {
        v11 = c * sx;
        v12 = -s * sy;
        v13 = s * sx;
        v14 = c * sy;
      }
      Vector3 axisX, axisY;
      var stretch = 1.0;
      if (streak) {
        final vel = _vel
          ..setValues(
            st.velocity[q * 3],
            st.velocity[q * 3 + 1],
            st.velocity[q * 3 + 2],
          );
        if (p.localSpace) rotWorld.transform(vel);
        final dir = vel.length2 > 0
            ? (_dir
                ..setFrom(vel)
                ..normalize())
            : (_dir..setFrom(camera.up));
        final toCam = _toCam
          ..setFrom(camera.position)
          ..sub(_pos..setValues(px, py, pz))
          ..normalize();
        final side = dir.crossInto(toCam, _side);
        axisX = dir;
        axisY = side.length2 > 0
            ? (_axisY
                ..setFrom(side)
                ..normalize())
            : (_axisY..setFrom(camera.right));
        stretch = 1 + vel.length * p.scaleBySpeed;
      } else {
        axisX = camera.right;
        axisY = camera.up;
      }
      final xs = axisX.storage, ys = axisY.storage;
      final base = k * 6 * stride;
      for (var v = 0; v < 6; v++) {
        final o = base + v * stride;
        // Vertices 3 and 4 are corners 0 and 2 again.
        if (v == 3 || v == 4) {
          final from = base + (v - 3) * 2 * stride;
          for (var i = 0; i < 3; i++) {
            vx[o + i] = vx[from + i];
          }
          vx[o + 6] = vx[from + 6];
          vx[o + 7] = vx[from + 7];
        } else {
          var cx = ParticleEmitter._cornerX[v],
              cy = ParticleEmitter._cornerY[v];
          // The pivot (c31.zw): a sprite's shader moves the corner itself
          // (c + |c|·pivot, i.e. the quad shifted by pivot half-sizes in
          // its own rotated frame: vs 3455/3488/3586/3602 `mad r2,
          // |r2.xxyy|, c31.zzww, r2.xxyy` on v4), the streak's and the
          // quad's (FACING_3D, ROTATION_3D: vs 3504/3618/3682/3762) the
          // offset after the axes and the orientation sample ((X, Y) +=
          // |X, Y|·pivot). Ep106's fireflies (Pivot X 5, Rotation Speed
          // 800) drew as triangles with the second rule.
          if (pivotOnCorner) {
            cx += cx.abs() * p.pivotX;
            cy += cy.abs() * p.pivotY;
          }
          final aa = cx * v11 + cy * v13;
          final bb = cx * v12 + cy * v14;
          var xx = aa * o0 + bb * o2;
          var yy = aa * o1 + bb * o3;
          if (!pivotOnCorner) {
            xx += xx.abs() * p.pivotX;
            yy += yy.abs() * p.pivotY;
          }
          // pos + axisX·(xx·stretch) + axisY·yy, each step rounded to a
          // float32 as Vector3's scale and add round it. The z goes
          // negated, which commutes with the rounding.
          final sxx = xx * stretch;
          r2[0] = xs[0] * sxx;
          r2[1] = px + r2[0];
          r2[0] = ys[0] * yy;
          vx[o] = r2[1] + r2[0];
          r2[0] = xs[1] * sxx;
          r2[1] = py + r2[0];
          r2[0] = ys[1] * yy;
          vx[o + 1] = r2[1] + r2[0];
          r2[0] = xs[2] * sxx;
          r2[1] = pz + r2[0];
          r2[0] = ys[2] * yy;
          vx[o + 2] = -(r2[1] + r2[0]);
          vx[o + 6] = (colD + (1 + cx) / 2) / nxD;
          vx[o + 7] = (rowD + (1 - cy) / 2) / nyD;
        }
        vx[o + 10] = r;
        vx[o + 11] = g;
        vx[o + 12] = b;
        vx[o + 13] = a;
      }
      out._ages[k] = age;
      out._lives[k] = st.life[q];
      out._frames[k] = f;
    }
    return out;
  }
}
