import '../errors.dart';
import 'lua52.dart';

typedef LuaNative = List<Object?> Function(List<Object?> args);

/// A Lua table. Keys are normalised (integral doubles become ints).
class LuaTable {
  final Map<Object, Object?> fields = {};

  static Object _key(Object? k) {
    if (k == null) throw ArgumentError('table index is nil');
    if (k is double && k.isFinite && k == k.truncateToDouble()) {
      return k.toInt();
    }
    return k;
  }

  Object? operator [](Object? k) => fields[_key(k)];

  void operator []=(Object? k, Object? v) {
    final key = _key(k);
    if (v == null) {
      fields.remove(key);
    } else {
      fields[key] = v;
    }
  }

  /// The array part 1..n (stops at the first gap).
  List<Object?> toList() => [
    for (var i = 1; fields.containsKey(i); i++) fields[i],
  ];
}

String _toStr(Object? v, String source) => switch (v) {
  final String s => s,
  final double d when d.isFinite && d == d.truncateToDouble() =>
    d.toInt().toString(),
  final num n => n.toString(),
  _ => throw TelltaleFormatError(
    'attempt to concatenate a ${v.runtimeType}',
    source: source,
  ),
};

/// Runs straight-line setup code (no loops or closures), e.g. resource
/// descriptors. Upvalue 0 is `_ENV` = [env]. Anything else raises
/// [TelltaleFormatError].
void runStraightLine(
  LuaProto f,
  LuaTable env, {
  String source = '?',
  int maxSteps = 100000,
}) {
  final regs = List<Object?>.filled(f.maxStackSize + 16, null);
  Object? rk(int x) => (x & 0x100) != 0 ? f.constants[x & 0xFF] : regs[x];
  Never fail(String msg, int pc) =>
      throw TelltaleFormatError('$msg (pc $pc)', source: source);
  LuaTable table(Object? v, int pc) =>
      v is LuaTable ? v : fail('attempt to index a ${v.runtimeType}', pc);
  LuaTable upval(int i, int pc) =>
      i == 0 ? env : fail('upvalue $i unsupported', pc);

  var pc = 0;
  for (var steps = 0; steps < maxSteps; steps++) {
    if (pc >= f.code.length) return;
    final i = f.code[pc++];
    final op = i & 0x3F,
        a = (i >> 6) & 0xFF,
        c = (i >> 14) & 0x1FF,
        b = (i >> 23) & 0x1FF,
        bx = i >> 14;
    switch (op) {
      case 0: // MOVE
        regs[a] = regs[b];
      case 1: // LOADK
        regs[a] = f.constants[bx];
      case 2: // LOADKX
        regs[a] = f.constants[f.code[pc++] >> 6];
      case 3: // LOADBOOL
        regs[a] = b != 0;
        if (c != 0) pc++;
      case 4: // LOADNIL
        for (var j = 0; j <= b; j++) {
          regs[a + j] = null;
        }
      case 5: // GETUPVAL
        regs[a] = upval(b, pc);
      case 6: // GETTABUP
        regs[a] = upval(b, pc)[rk(c)];
      case 7: // GETTABLE
        regs[a] = table(regs[b], pc)[rk(c)];
      case 8: // SETTABUP
        upval(a, pc)[rk(b)] = rk(c);
      case 10: // SETTABLE
        table(regs[a], pc)[rk(b)] = rk(c);
      case 11: // NEWTABLE
        regs[a] = LuaTable();
      case 22: // CONCAT
        regs[a] = [for (var j = b; j <= c; j++) _toStr(regs[j], source)].join();
      case 23: // JMP
        pc += bx - 131071;
      case 29: // CALL
        final fn = regs[a];
        if (fn is! LuaNative) fail('attempt to call a ${fn.runtimeType}', pc);
        if (b == 0 || c == 0) fail('variable-count CALL unsupported', pc);
        final res = fn([for (var j = 1; j < b; j++) regs[a + j]]);
        for (var j = 0; j < c - 1; j++) {
          regs[a + j] = j < res.length ? res[j] : null;
        }
      case 31: // RETURN
        return;
      case 36: // SETLIST
        if (b == 0) fail('variable-count SETLIST unsupported', pc);
        final block = c != 0 ? c : f.code[pc++] >> 6;
        final t = table(regs[a], pc);
        for (var j = 1; j <= b; j++) {
          t[(block - 1) * 50 + j] = regs[a + j];
        }
      default:
        fail('opcode $op not supported by the straight-line evaluator', pc);
    }
  }
  throw TelltaleFormatError('step limit exceeded', source: source);
}
