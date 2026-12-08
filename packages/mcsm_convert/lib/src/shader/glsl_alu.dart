import 'dxbc_container.dart';
import 'dxbc_opcodes.dart';
import 'dxbc_program.dart';
import 'glsl_context.dart';

/// Arithmetic, logic, conversion and flow-control instructions.
///
/// Float maths keeps the shader's own order: temps are `precise`, so the
/// compiler contracts nothing, and `mad` is `fma` and `dp#` a chain of
/// `fma` on the product of the x lanes, which is what DXVK emits for them
/// [LOCAL DXVK shader dumps] (formats/s2/shaders.md "Translating DXBC").
mixin GlslAlu on GlslEmitter {
  /// Translates [ins] when it is an ALU or flow instruction; false otherwise.
  bool alu(DxInstruction ins) {
    final o = ins.operands;
    final sat = ins.saturate;
    switch (ins.op) {
      // A move copies bits; its operand modifiers are float ones (sign
      // flip, sign clear), as for every float instruction.
      case DxOp.mov:
        final t = sat || _modified(o[1]) ? 'f' : 'u';
        return _map(ins, t, (a) => a[0], sat: sat);
      case DxOp.add:
        return _map(ins, 'f', (a) => '(${a[0]} + ${a[1]})', sat: sat);
      case DxOp.mul:
        return _map(ins, 'f', (a) => '(${a[0]} * ${a[1]})', sat: sat);
      case DxOp.div:
        return _map(ins, 'f', (a) => '(${a[0]} / ${a[1]})', sat: sat);
      case DxOp.mad:
        return _map(
          ins,
          'f',
          (a) => 'fma(${a[0]}, ${a[1]}, ${a[2]})',
          sat: sat,
        );
      case DxOp.min || DxOp.max:
        final h = ins.op == DxOp.min ? 'dxMin' : 'dxMax';
        return _mapN(ins, 'f', (a, n) => prelude.call(h, n, a), sat: sat);
      case DxOp.dp2 || DxOp.dp3 || DxOp.dp4:
        _dot(ins, ins.op - DxOp.dp2 + 2);
        return true;
      case DxOp.rcp:
        return _mapN(
          ins,
          'f',
          (a, n) => '(${glslType('f', n)}(1.0) / ${a[0]})',
          sat: sat,
        );
      case DxOp.rsq:
        return _map(ins, 'f', (a) => 'inversesqrt(${a[0]})', sat: sat);
      case DxOp.sqrt:
        return _map(ins, 'f', (a) => 'sqrt(${a[0]})', sat: sat);
      case DxOp.exp:
        return _map(ins, 'f', (a) => 'exp2(${a[0]})', sat: sat);
      case DxOp.log:
        return _map(ins, 'f', (a) => 'log2(${a[0]})', sat: sat);
      case DxOp.frc:
        return _map(ins, 'f', (a) => 'fract(${a[0]})', sat: sat);
      case DxOp.roundNe:
        return _map(ins, 'f', (a) => 'roundEven(${a[0]})', sat: sat);
      case DxOp.roundNi:
        return _map(ins, 'f', (a) => 'floor(${a[0]})', sat: sat);
      case DxOp.roundPi:
        return _map(ins, 'f', (a) => 'ceil(${a[0]})', sat: sat);
      case DxOp.roundZ:
        return _map(ins, 'f', (a) => 'trunc(${a[0]})', sat: sat);
      case DxOp.derivRtx:
        return _map(ins, 'f', (a) => 'dFdx(${a[0]})', sat: sat);
      case DxOp.derivRty:
        return _map(ins, 'f', (a) => 'dFdy(${a[0]})', sat: sat);
      case DxOp.derivRtxCoarse:
        return _map(ins, 'f', (a) => 'dFdxCoarse(${a[0]})', sat: sat);
      case DxOp.derivRtyCoarse:
        return _map(ins, 'f', (a) => 'dFdyCoarse(${a[0]})', sat: sat);
      case DxOp.derivRtxFine:
        return _map(ins, 'f', (a) => 'dFdxFine(${a[0]})', sat: sat);
      case DxOp.derivRtyFine:
        return _map(ins, 'f', (a) => 'dFdyFine(${a[0]})', sat: sat);
      case DxOp.sincos:
        _sincos(ins);
        return true;
      case DxOp.eq:
        return _cmp(ins, 'f', '==', 'equal');
      case DxOp.ne:
        return _cmp(ins, 'f', '!=', 'notEqual');
      case DxOp.lt:
        return _cmp(ins, 'f', '<', 'lessThan');
      case DxOp.ge:
        return _cmp(ins, 'f', '>=', 'greaterThanEqual');
      case DxOp.ieq:
        return _cmp(ins, 'i', '==', 'equal');
      case DxOp.ine:
        return _cmp(ins, 'i', '!=', 'notEqual');
      case DxOp.ilt:
        return _cmp(ins, 'i', '<', 'lessThan');
      case DxOp.ige:
        return _cmp(ins, 'i', '>=', 'greaterThanEqual');
      case DxOp.ult:
        return _cmp(ins, 'u', '<', 'lessThan');
      case DxOp.uge:
        return _cmp(ins, 'u', '>=', 'greaterThanEqual');
      case DxOp.movc:
        _movc(ins);
        return true;
      case DxOp.swapc:
        _swapc(ins);
        return true;
      case DxOp.and:
        return _map(ins, 'u', (a) => '(${a[0]} & ${a[1]})');
      case DxOp.or:
        return _map(ins, 'u', (a) => '(${a[0]} | ${a[1]})');
      case DxOp.xor:
        return _map(ins, 'u', (a) => '(${a[0]} ^ ${a[1]})');
      case DxOp.not:
        return _map(ins, 'u', (a) => '(~${a[0]})');
      case DxOp.iadd:
        return _map(ins, 'i', (a) => '(${a[0]} + ${a[1]})');
      case DxOp.ineg:
        return _map(ins, 'i', (a) => '(-${a[0]})');
      case DxOp.imad:
        return _map(ins, 'i', (a) => '(${a[0]} * ${a[1]} + ${a[2]})');
      case DxOp.umad:
        return _map(ins, 'u', (a) => '(${a[0]} * ${a[1]} + ${a[2]})');
      case DxOp.imax:
        return _map(ins, 'i', (a) => 'max(${a[0]}, ${a[1]})');
      case DxOp.imin:
        return _map(ins, 'i', (a) => 'min(${a[0]}, ${a[1]})');
      case DxOp.umax:
        return _map(ins, 'u', (a) => 'max(${a[0]}, ${a[1]})');
      case DxOp.umin:
        return _map(ins, 'u', (a) => 'min(${a[0]}, ${a[1]})');
      // Shift counts use their low five bits (D3D11 22.13).
      case DxOp.ishl:
        return _mapTyped(
          ins,
          ['i', 'u'],
          'i',
          (a, n) => '(${a[0]} << (${a[1]} & ${glslType('u', n)}(31u)))',
        );
      case DxOp.ishr:
        return _mapTyped(
          ins,
          ['i', 'u'],
          'i',
          (a, n) => '(${a[0]} >> (${a[1]} & ${glslType('u', n)}(31u)))',
        );
      case DxOp.ushr:
        return _mapTyped(
          ins,
          ['u', 'u'],
          'u',
          (a, n) => '(${a[0]} >> (${a[1]} & ${glslType('u', n)}(31u)))',
        );
      case DxOp.imul || DxOp.umul:
        _mul64(ins, ins.op == DxOp.imul ? 'i' : 'u');
        return true;
      case DxOp.udiv:
        _udiv(ins);
        return true;
      case DxOp.itof:
        return _mapTyped(
          ins,
          ['i'],
          'f',
          (a, n) => '${glslType('f', n)}(${a[0]})',
          sat: sat,
        );
      case DxOp.utof:
        return _mapTyped(
          ins,
          ['u'],
          'f',
          (a, n) => '${glslType('f', n)}(${a[0]})',
          sat: sat,
        );
      case DxOp.ftoi:
        return _mapTyped(
          ins,
          ['f'],
          'i',
          (a, n) => prelude.call('dxFtoi', n, a),
        );
      case DxOp.ftou:
        return _mapTyped(
          ins,
          ['f'],
          'u',
          (a, n) => prelude.call('dxFtou', n, a),
        );
      case DxOp.countbits:
        return _mapTyped(ins, ['u'], 'i', (a, n) => 'bitCount(${a[0]})');
      case DxOp.bfrev:
        return _map(ins, 'u', (a) => 'bitfieldReverse(${a[0]})');
      case DxOp.firstbitLo:
        return _mapTyped(ins, ['u'], 'i', (a, n) => 'findLSB(${a[0]})');
      case DxOp.firstbitHi:
        return _perLane(
          ins,
          ['u'],
          'u',
          (a) => prelude.call('dxFirstbitHi', 1, a),
        );
      case DxOp.firstbitShi:
        return _perLane(
          ins,
          ['i'],
          'u',
          (a) => prelude.call('dxFirstbitShi', 1, a),
        );
      case DxOp.ubfe:
        return _perLane(
          ins,
          ['u', 'u', 'u'],
          'u',
          (a) => prelude.call('dxUbfe', 1, a),
        );
      case DxOp.ibfe:
        return _perLane(
          ins,
          ['u', 'u', 'i'],
          'i',
          (a) => prelude.call('dxIbfe', 1, a),
        );
      case DxOp.bfi:
        return _perLane(
          ins,
          ['u', 'u', 'u', 'u'],
          'u',
          (a) => prelude.call('dxBfi', 1, a),
        );
      case DxOp.f32tof16:
        return _perLane(
          ins,
          ['f'],
          'u',
          (a) => prelude.call('dxF32to16', 1, a),
        );
      case DxOp.f16tof32:
        return _perLane(
          ins,
          ['u'],
          'f',
          (a) => prelude.call('dxF16to32', 1, a),
          sat: sat,
        );
      case DxOp.uaddc || DxOp.usubb:
        _carry(ins);
        return true;
    }
    return flow(ins, o);
  }

  /// Flow control: structured if/loop/switch, conditional break, continue,
  /// return and discard; a condition is any bit set (or none, for `_z`).
  bool flow(DxInstruction ins, List<DxOperand> o) {
    String cond() =>
        '(${lane(o[0], 0, 'u')} ${ins.testNonZero ? '!=' : '=='} 0u)';
    switch (ins.op) {
      case DxOp.ifOp:
        emit('if ${cond()} {');
        indent++;
      case DxOp.elseOp:
        indent--;
        emit('} else {');
        indent++;
      case DxOp.endif || DxOp.endloop || DxOp.endswitch:
        indent--;
        emit('}');
      case DxOp.loop:
        emit('while (true) {');
        indent++;
      case DxOp.breakOp:
        emit('break;');
      case DxOp.breakc:
        emit('if ${cond()} break;');
      case DxOp.continueOp:
        emit('continue;');
      case DxOp.continuec:
        emit('if ${cond()} continue;');
      case DxOp.ret:
        emit('return;');
      case DxOp.retc:
        emit('if ${cond()} return;');
      case DxOp.discard:
        emit('if ${cond()} discard;');
      case DxOp.switchOp:
        emit('switch (${lane(o[0], 0, 'i')}) {');
        indent++;
      case DxOp.caseOp:
        emit('case ${lane(o[0], 0, 'i')}:');
      case DxOp.defaultOp:
        emit('default:');
      case DxOp.nop:
        break;
      default:
        return false;
    }
    return true;
  }

  /// A per-lane instruction whose sources all compute in type [t].
  bool _map(
    DxInstruction ins,
    String t,
    String Function(List<String>) f, {
    bool sat = false,
  }) => _mapTyped(
    ins,
    List.filled(ins.operands.length - 1, t),
    t,
    (a, n) => f(a),
    sat: sat,
  );

  bool _mapN(
    DxInstruction ins,
    String t,
    String Function(List<String>, int) f, {
    bool sat = false,
  }) => _mapTyped(ins, List.filled(ins.operands.length - 1, t), t, f, sat: sat);

  /// Sources read as [types] over the destination's lanes, the result of
  /// type [result] written in one statement.
  bool _mapTyped(
    DxInstruction ins,
    List<String> types,
    String result,
    String Function(List<String>, int) f, {
    bool sat = false,
  }) {
    final d = ins.operands[0];
    final lanes = lanesOf(d);
    if (lanes.isEmpty) return true;
    final args = [
      for (var k = 1; k < ins.operands.length; k++)
        read(
          ins.operands[k],
          lanes,
          types[(k - 1).clamp(0, types.length - 1)],
        ).code,
    ];
    write(d, GExpr(f(args, lanes.length), result, lanes.length), sat: sat);
    return true;
  }

  /// A scalar helper per lane, gathered into one vector so a destination
  /// that is also a source is read before it is written.
  bool _perLane(
    DxInstruction ins,
    List<String> types,
    String result,
    String Function(List<String>) f, {
    bool sat = false,
  }) {
    final d = ins.operands[0];
    final lanes = lanesOf(d);
    if (lanes.isEmpty) return true;
    final items = [
      for (final l in lanes)
        f([
          for (var k = 1; k < ins.operands.length; k++)
            lane(ins.operands[k], l, types[k - 1]),
        ]),
    ];
    final n = lanes.length;
    write(
      d,
      GExpr(
        n == 1 ? items[0] : '${glslType(result, n)}(${items.join(', ')})',
        result,
        n,
      ),
      sat: sat,
    );
    return true;
  }

  void _dot(DxInstruction ins, int k) {
    final d = ins.operands[0];
    if (lanesOf(d).isEmpty) return;
    String c(int i, int l) => lane(ins.operands[i], l, 'f');
    var e = '(${c(1, 0)} * ${c(2, 0)})';
    for (var l = 1; l < k; l++) {
      e = 'fma(${c(1, l)}, ${c(2, l)}, $e)';
    }
    write(d, GExpr(e, 'f', 1), sat: ins.saturate);
  }

  bool _cmp(DxInstruction ins, String t, String op, String fn) {
    final d = ins.operands[0];
    final lanes = lanesOf(d);
    if (lanes.isEmpty) return true;
    final n = lanes.length;
    final a = read(ins.operands[1], lanes, t).code;
    final b = read(ins.operands[2], lanes, t).code;
    final c = n == 1 ? '($a $op $b)' : '$fn($a, $b)';
    write(d, GExpr(GlslEmitter.convert(c, 'b', 'u', n), 'u', n));
    return true;
  }

  String _select(String c, String yes, String no, int n, String t) => n == 1
      ? '(($c != 0u) ? $yes : $no)'
      : 'mix($no, $yes, notEqual($c, ${glslType('u', n)}(0u)))';

  /// `movc` moves bits; with `_sat` the chosen value is clamped as a float.
  void _movc(DxInstruction ins) {
    final [d, c, a, b] = ins.operands;
    final lanes = lanesOf(d);
    if (lanes.isEmpty) return;
    final t = ins.saturate || _modified(a) || _modified(b) ? 'f' : 'u';
    final n = lanes.length;
    final e = _select(
      read(c, lanes, 'u').code,
      read(a, lanes, t).code,
      read(b, lanes, t).code,
      n,
      t,
    );
    write(d, GExpr(e, t, n), sat: ins.saturate);
  }

  static bool _modified(DxOperand o) => o.neg || o.abs;

  /// [o]'s bits over [l], float modifiers applied.
  String _bits(DxOperand o, List<int> l) => _modified(o)
      ? GlslEmitter.convert(read(o, l, 'f').code, 'f', 'u', l.length)
      : read(o, l, 'u').code;

  /// `swapc d0, d1, c, a, b`: d0 = c ? b : a, d1 = c ? a : b.
  void _swapc(DxInstruction ins) {
    final [d0, d1, c, a, b] = ins.operands;
    emit('{');
    indent++;
    final t0 = _tempsFor(d0, 'u', 's0', () {
      final l = lanesOf(d0);
      return _select(
        read(c, l, 'u').code,
        _bits(b, l),
        _bits(a, l),
        l.length,
        'u',
      );
    });
    // game-name: a shader temporary's prefix, not a season
    final t1 = _tempsFor(d1, 'u', 's1', () {
      final l = lanesOf(d1);
      return _select(
        read(c, l, 'u').code,
        _bits(a, l),
        _bits(b, l),
        l.length,
        'u',
      );
    });
    if (t0 != null) write(d0, t0);
    if (t1 != null) write(d1, t1);
    indent--;
    emit('}');
  }

  /// Declares a block-local temp holding [d]'s lanes of [expr], so several
  /// destinations of one instruction see the sources before any write.
  GExpr? _tempsFor(DxOperand d, String t, String name, String Function() expr) {
    final n = lanesOf(d).length;
    if (n == 0) return null;
    emit('${glslType(t, n)} $name = ${expr()};');
    return GExpr(name, t, n);
  }

  void _sincos(DxInstruction ins) {
    final [ds, dc, a] = ins.operands;
    emit('{');
    indent++;
    final s = _tempsFor(
      ds,
      'f',
      'ts',
      () => 'sin(${read(a, lanesOf(ds), 'f').code})',
    );
    final c = _tempsFor(
      dc,
      'f',
      'tc',
      () => 'cos(${read(a, lanesOf(dc), 'f').code})',
    );
    if (s != null) write(ds, s, sat: ins.saturate);
    if (c != null) write(dc, c, sat: ins.saturate);
    indent--;
    emit('}');
  }

  /// `imul`/`umul hi, lo, a, b`: the 64-bit product's halves.
  void _mul64(DxInstruction ins, String t) {
    final [hi, lo, a, b] = ins.operands;
    emit('{');
    indent++;
    final tl = _tempsFor(lo, t, 'tl', () {
      final l = lanesOf(lo);
      return '(${read(a, l, t).code} * ${read(b, l, t).code})';
    });
    if (lanesOf(hi).isNotEmpty) {
      final l = lanesOf(hi);
      final ty = glslType(t, l.length);
      emit('$ty th; $ty tx;');
      emit(
        '${t == 'i' ? 'imulExtended' : 'umulExtended'}(${read(a, l, t).code}, ${read(b, l, t).code}, th, tx);',
      );
      write(hi, GExpr('th', t, l.length));
    }
    if (tl != null) write(lo, tl);
    indent--;
    emit('}');
  }

  void _udiv(DxInstruction ins) {
    final [dq, dr, a, b] = ins.operands;
    emit('{');
    indent++;
    String per(DxOperand d, String h) {
      final l = lanesOf(d);
      final items = [
        for (final k in l)
          prelude.call(h, 1, [lane(a, k, 'u'), lane(b, k, 'u')]),
      ];
      return l.length == 1
          ? items[0]
          : '${glslType('u', l.length)}(${items.join(', ')})';
    }

    final q = _tempsFor(dq, 'u', 'tq', () => per(dq, 'dxUdiv'));
    final r = _tempsFor(dr, 'u', 'tr', () => per(dr, 'dxUrem'));
    if (q != null) write(dq, q);
    if (r != null) write(dr, r);
    indent--;
    emit('}');
  }

  /// `uaddc d, carry, a, b` and `usubb d, borrow, a, b`.
  void _carry(DxInstruction ins) {
    final [d, dc, a, b] = ins.operands;
    final l = lanesOf(d).isNotEmpty ? lanesOf(d) : lanesOf(dc);
    final ty = glslType('u', l.length);
    emit('{');
    indent++;
    emit(
      '$ty tc; $ty tv = ${ins.op == DxOp.uaddc ? 'uaddCarry' : 'usubBorrow'}'
      '(${read(a, l, 'u').code}, ${read(b, l, 'u').code}, tc);',
    );
    if (lanesOf(d).isNotEmpty) write(d, GExpr('tv', 'u', l.length));
    if (lanesOf(dc).isNotEmpty) write(dc, GExpr('tc', 'u', l.length));
    indent--;
    emit('}');
  }

  /// Integer inputs must be flat; used by the interface writer.
  static bool isIntegerType(DxComponentType t) =>
      t == DxComponentType.uint || t == DxComponentType.sint;
}
