// Vector and quaternion bindings (see formats/telltale/engine-api/agents.md,
// "Transforms and math").
import 'dart:math' as math;

import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_math/libm.dart' as libm;

import '../lua/objects.dart';
import '../util/math3d.dart';

/// `LuaToVector3`: a Vector3 userdata; a string or
/// number parsed as "x,y,z"; a table's x, y, z (missing → 0); anything else
/// null (callers use the origin).
Vec? luaToVec(LuaObjects o, Object? v) {
  final u = o.vectors.of(v);
  if (u != null) return Vec(u[0], u[1], u[2]);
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
void bindMathApi(
  LuaVm vm,
  LuaObjects o, {
  void Function(String name, LuaCFunction fn)? bind,
}) {
  final b =
      bind ?? (String n, LuaCFunction f) => vm.globals.set(n, LuaNative(f, n));
  Vec vec(LuaThread L, int i) => luaToVec(o, L.arg(i)) ?? Vec.zero;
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
  b('VectorAdd', (L) => pushV(L, vec(L, 1) + vec(L, 2)));
  b('VectorSubtract', (L) => pushV(L, vec(L, 1) - vec(L, 2)));
  b('VectorScale', (L) => pushV(L, vec(L, 1).scale(num(L, 2))));
  b('VectorLength', (L) => pushN(L, vec(L, 1).length));
  b('VectorLengthSq', (L) => pushN(L, vec(L, 1).lengthSq));
  b('VectorDistance', (L) {
    final d = vec(L, 1) - vec(L, 2);
    return pushN(L, math.sqrt(d.lengthSqYx));
  });
  b('VectorDistanceSq', (L) {
    final d = vec(L, 1) - vec(L, 2);
    return pushN(L, d.lengthSqYx);
  });
  b('VectorDot', (L) => pushN(L, vec(L, 1).dot(vec(L, 2))));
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
