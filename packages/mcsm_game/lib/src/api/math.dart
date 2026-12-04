// Vector and quaternion bindings (see formats/telltale/engine-api/agents.md,
// "Transforms and math").
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_math/ucrt.dart' as ucrt;
import 'package:prismarine_math/libm.dart' as libm;

import '../lua/objects.dart';
import '../scenes/season.dart' show GameExe;
import '../session/session.dart';
import '../util/math3d.dart';

/// `LuaToVector3`: a Vector3 userdata; a string or
/// number parsed as "x,y,z"; a table's x, y, z (missing → 0); anything else
/// null (callers use the origin). Minecraft2.exe makes a number n the
/// vector (n, n, n) (formats/s2/bindings.md "Numbers as vectors").
Vec? luaToVec(LuaObjects o, Object? v) {
  final u = o.vectors.of(v);
  if (u != null) return Vec(u[0], u[1], u[2]);
  if (v is double && o.numbersAsVectors) {
    final n = f32(v);
    // alloc: the answer, as for a string or a table
    return Vec(n, n, n);
  }
  final text = v is double ? numberToString(v, o.vm.profile) : v;
  if (text is String) {
    final p = text.split(',');
    double c(int i) => i < p.length ? f32(cAtof(p[i])) : 0.0;
    return Vec(c(0), c(1), c(2));
  }
  if (v is LuaTable) {
    final t = v;
    double g(String k) => f32(_tonumber(t.get(k)));
    return Vec(g('x'), g('y'), g('z'));
  }
  return null;
}

/// `LuaToQuaternion`: a table's x, y, z, w (missing → 0, not
/// normalised), a string "x,y,z,w"; else null (callers use the identity).
Quat? luaToQuat(LuaObjects o, Object? v) {
  if (v is String) {
    final p = v.split(',');
    double c(int i) => i < p.length ? f32(cAtof(p[i])) : 0.0;
    return Quat(c(0), c(1), c(2), c(3));
  }
  if (v is LuaTable && o.cache.objectOf(v) == null) {
    final t = v;
    double g(String k) => f32(_tonumber(t.get(k)));
    return Quat(g('x'), g('y'), g('z'), g('w'));
  }
  return null;
}

LuaUserdata pushVec(LuaObjects o, Vec v) => o.vectors.push(v.x, v.y, v.z);

LuaTable quatTable(Quat q) => LuaTable()
  ..set('x', q.x)
  ..set('y', q.y)
  ..set('z', q.z)
  ..set('w', q.w);

/// `Vector`, `Vector*`, `Quaternion`, `Quaternion*`, `MathRotateAroundAxis`.
/// [bind] defaults to setting globals (an EngineApi passes its binder).
/// [numbersAsVectors] is the exe's rule (`EngineRules.numbersAsVectors`).
// alloc-setup: binds once; its closures are what the scripts call.
void bindMathApi(
  LuaVm vm,
  LuaObjects o, {
  void Function(String name, LuaCFunction fn)? bind,
  bool numbersAsVectors = false,
}) {
  final b =
      bind ?? (String n, LuaCFunction f) => vm.globals.set(n, LuaNative(f, n));
  Vec vec(LuaThread L, int i) => luaToVec(o, L.arg(i)) ?? Vec.zero;
  // Minecraft2.exe's Vector3 `+` and `-` take a number, a string or a table
  // as LuaToVector3 reads it (formats/s2/bindings.md "Numbers as vectors").
  o.numbersAsVectors = numbersAsVectors;
  if (numbersAsVectors) {
    // alloc: the binding, made once when the bindings are
    o.vectors.coerce = (v) {
      final x = luaToVec(o, v);
      if (x == null) return null;
      // alloc: the operand, only when a script adds a non-vector
      return Float32List(3)
        ..[0] = x.x
        ..[1] = x.y
        ..[2] = x.z;
    };
  }
  double num(LuaThread L, int i) => f32(L.toNumber(i) ?? 0);
  int pushV(LuaThread L, Vec v) {
    L.setTop(0);
    L.push(pushVec(o, v));
    return 1;
  }

  int pushN(LuaThread L, double n) {
    L.setTop(0);
    L.push(f32(n));
    return 1;
  }

  b('Vector', (L) {
    final n = L.getTop();
    if (n >= 4) return n;
    return pushV(L, switch (n) {
      0 => Vec.zero,
      1 => vec(L, 1),
      2 => Vec(num(L, 1), num(L, 2), 0),
      _ => Vec(num(L, 1), num(L, 2), num(L, 3)),
    });
  });
  // The common ones over components in scratch, with Vec's float32 steps
  // in its order (perf: two or three vectors per call; the scripts call
  // these every frame).
  final c = Float64List(6);
  void comps(LuaThread L, int i, int at) {
    final arg = L.arg(i);
    final u = o.vectors.of(arg);
    if (u != null) {
      c[at] = u[0];
      c[at + 1] = u[1];
      c[at + 2] = u[2];
    } else {
      final v = luaToVec(o, arg) ?? Vec.zero;
      c[at] = v.x;
      c[at + 1] = v.y;
      c[at + 2] = v.z;
    }
  }

  int pushC(LuaThread L, double x, double y, double z) {
    L.setTop(0);
    L.push(o.vectors.push(x, y, z));
    return 1;
  }

  b('VectorAdd', (L) {
    comps(L, 1, 0);
    comps(L, 2, 3);
    return pushC(L, f32(c[3] + c[0]), f32(c[4] + c[1]), f32(c[5] + c[2]));
  });
  b('VectorSubtract', (L) {
    comps(L, 1, 0);
    comps(L, 2, 3);
    return pushC(L, f32(c[0] - c[3]), f32(c[1] - c[4]), f32(c[2] - c[5]));
  });
  b('VectorScale', (L) {
    comps(L, 1, 0);
    final s = num(L, 2);
    return pushC(L, f32(c[0] * s), f32(c[1] * s), f32(c[2] * s));
  });
  b('VectorLength', (L) {
    comps(L, 1, 0);
    return pushN(L, Vec.lengthOf(c[0], c[1], c[2]));
  });
  b('VectorLengthSq', (L) => pushN(L, vec(L, 1).lengthSq));
  // `(dy² + dx²) + dz²` of the difference (Vec.lengthSqYx).
  double distanceSq(LuaThread L) {
    comps(L, 1, 0);
    comps(L, 2, 3);
    final dx = f32(c[0] - c[3]), dy = f32(c[1] - c[4]), dz = f32(c[2] - c[5]);
    return f32(f32(f32(dy * dy) + f32(dx * dx)) + f32(dz * dz));
  }

  b('VectorDistance', (L) => pushN(L, math.sqrt(distanceSq(L))));
  b('VectorDistanceSq', (L) => pushN(L, distanceSq(L)));
  b('VectorDot', (L) {
    comps(L, 1, 0);
    comps(L, 2, 3);
    // `(a.y·b.y + a.x·b.x) + a.z·b.z` (Vec.dot).
    return pushN(
      L,
      f32(f32(f32(c[1] * c[4]) + f32(c[0] * c[3])) + f32(c[2] * c[5])),
    );
  });
  b('VectorCross', (L) => pushV(L, vec(L, 1).cross(vec(L, 2))));
  b('VectorNormalize', (L) {
    final target = L.getTop() >= 2 ? num(L, 2) : 1.0;
    return pushV(L, vec(L, 1).withLength(target));
  });
  b('VectorSetLength', (L) => pushV(L, vec(L, 1).withLength(num(L, 2))));
  b('VectorProject', (L) {
    final a = vec(L, 1), bb = vec(L, 2);
    return pushV(L, bb.scale(f32(bb.dot(a) / bb.dot(bb))));
  });
  b('VectorCompare', (L) {
    final d = vec(L, 1) - vec(L, 2);
    L.setTop(0);
    L.push(d.lengthSq < 1e-8);
    return 1;
  });
  b('VectorGetYawDelta', (L) {
    final a = vec(L, 1).normalized(), c = vec(L, 2).normalized();
    return pushN(L, libm.atan2(a.cross(c).y, a.dot(c)));
  });

  /// The in-place forms write only into a Vector3 userdata argument.
  void inPlace(String name, Vec Function(LuaThread L, Vec v) f) {
    b(name, (L) {
      final target = o.vectors.of(L.arg(1));
      final r = f(L, vec(L, 1));
      if (target != null) {
        target[0] = r.x;
        target[1] = r.y;
        target[2] = r.z;
      }
      L.setTop(0);
      return 0;
    });
  }

  inPlace('VectorScaleInPlace', (L, v) => v.scale(num(L, 2)));
  inPlace('VectorNormalizeInPlace', (L, v) => v.withLength(1));
  inPlace('VectorSetLengthInPlace', (L, v) => v.withLength(num(L, 2)));
  inPlace('VectorAddInPlace', (L, v) => v + vec(L, 2));

  Quat quat(LuaThread L, int i) => luaToQuat(o, L.arg(i)) ?? Quat.identity;
  int pushQ(LuaThread L, Quat q) {
    L.setTop(0);
    L.push(quatTable(q));
    return 1;
  }

  b('Quaternion', (L) {
    final n = L.getTop();
    switch (n) {
      case 0:
        return pushQ(L, Quat.identity);
      case 1:
        // A look rotation; a degenerate direction gives the
        // identity (the exe pushes uninitialised stack).
        final d = vec(L, 1).normalized();
        final len = d.length;
        if (len < 0.999999 || len > 1.000001) return pushQ(L, Quat.identity);
        return pushQ(
          L,
          Quat.fromEuler(-f32(libm.asin(d.y)), f32(libm.atan2(d.x, d.z)), 0),
        );
      case 2:
        final axis = vec(L, 1).normalized();
        return pushQ(L, axisAngle(axis, f32(num(L, 2) * 0.5)));
      case 4:
        double t(int i) {
          final v = L.toNumber(i) ?? 0;
          return v.isFinite && v.abs() < 2147483648
              ? v.truncateToDouble()
              : -2147483648.0;
        }
        return pushQ(L, Quat(t(1), t(2), t(3), t(4)).normalized());
      default:
        return n;
    }
  });
  b(
    'QuaternionGetForward',
    (L) => pushV(L, quat(L, 1).rotate(const Vec(0, 0, 1))),
  );
  b('QuaternionGetEuler', (L) {
    final (x, y, z) = quat(L, 1).toEuler();
    return pushV(L, Vec(x, y, z));
  });
  b('QuaternionComposite', (L) => pushQ(L, quat(L, 1) * quat(L, 2)));
  b('MathRotateAroundAxis', (L) {
    final v = vec(L, 1), axis = vec(L, 2);
    final h = f32(f32(num(L, 3) * degToRad) * 0.5);
    return pushV(L, axisAngle(axis, h).rotate(v));
  });
}

/// `lua_tonumber` of a table field: a number, a numeric string; else 0.
double _tonumber(Object? v) => switch (v) {
  final double d => d,
  final String s => stringToNumber(s) ?? 0,
  _ => 0,
};

/// The vector names Minecraft2.exe computes in float (formats/s2/bindings.md
/// "Vector deltas"), over [bindMathApi]'s on that exe; bound after it.
// alloc-setup: binds once; its closures are what the scripts call.
void bindFloatVectorApi(LuaContext ctx) {
  final o = ctx.objects;
  final mc2 = ctx.api.tracedIn(GameExe.minecraft2);
  // `-v` in float (`mulss` by -1, so 0 gives -0); a non-vector is the
  // origin.
  mc2('VectorNegate', (L) {
    final v = luaToVec(o, L.arg(1));
    L.setTop(0);
    final x = v?.x ?? 0.0, y = v?.y ?? 0.0, z = v?.z ?? 0.0;
    L.push(o.vectors.push(-x * 1.0, -y * 1.0, -z * 1.0));
    return 1;
  });

  // The signed angle from a to c about an axis, all in float: both
  // normalised (a length below 1e-20 left as it is), axis · (a × c) and
  // a · c in the exe's order, then the CRT's atan2f (formats/s2/bindings.md,
  // "Vector deltas"). VectorGetYawDelta replaces [bindMathApi]'s double version on that exe.
  for (final (name, ax, ay, az) in const [
    ('VectorGetYawDelta', 0.0, 1.0, 0.0),
    ('VectorGetRollDelta', 0.0, 0.0, 1.0),
  ]) {
    mc2(name, (L) {
      final a = luaToVec(o, L.arg(1));
      final c = luaToVec(o, L.arg(2));
      L.setTop(0);
      L.push(_delta(a, c, ax, ay, az));
      return 1;
    });
  }
}

double _delta(Vec? a, Vec? c, double ax, double ay, double az) {
  double r(double v) => ucrt.r32(v);
  (double, double, double) unit(Vec? v) {
    final x = v?.x ?? 0.0, y = v?.y ?? 0.0, z = v?.z ?? 0.0;
    final len2 = r(r(r(y * y) + r(x * x)) + r(z * z));
    final s = r(
      1.0 / (r(len2 - 9.999999682655225e-21) >= 0 ? r(_sqrt(len2)) : 1.0),
    );
    return (r(x * s), r(y * s), r(z * s));
  }

  final (px, py, pz) = unit(a);
  final (qx, qy, qz) = unit(c);
  final k0 = r(r(qz * py) - r(qy * pz));
  final k1 = r(r(qx * pz) - r(qz * px));
  final k2 = r(r(qy * px) - r(qx * py));
  final dot = r(r(r(qy * py) + r(qx * px)) + r(qz * pz));
  final cross = r(r(r(ay * k1) + r(ax * k0)) + r(k2 * az));
  return ucrt.atan2f(cross, dot);
}

double _sqrt(double v) => ucrt.sqrtf(v);
