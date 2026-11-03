import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:test/test.dart';

import 'support.dart';

typedef A = Asm;

/// One instruction in the standard pixel shader, translated and compiled.
GlslShader one(int op, List<List<int>> ops, {bool sat = false, int ctrl = 0}) =>
    translateAndCompile(
      pixelShader((a) => a.ins(op, ops, sat: sat, ctrl: ctrl)),
    );

void main() {
  const f1 = 'uintBitsToFloat(r1.xyzw)', f2 = 'uintBitsToFloat(r2.xyzw)';
  const f3 = 'uintBitsToFloat(r3.xyzw)';

  group('float arithmetic keeps the shader order', () {
    test('mov moves bits', () {
      expectLine(
        one(DxOp.mov, [A.r(0), A.rs(1, 'wzyx')]),
        'r0.xyzw = r1.wzyx;',
      );
    });
    test('mov, movc and swapc negate as floats (a sign flip)', () {
      expectLine(
        one(DxOp.mov, [A.r(0, 'x'), A.rs(1, 'xyzw', true)]),
        'r0.x = floatBitsToUint((-uintBitsToFloat(r1.x)));',
      );
      expectLine(
        one(DxOp.movc, [A.r(0, 'x'), A.rs(1), A.rs(2, 'xyzw', true), A.rs(3)]),
        'r0.x = floatBitsToUint(((r1.x != 0u) ? (-uintBitsToFloat(r2.x)) : uintBitsToFloat(r3.x)));',
      );
      expectLine(
        one(DxOp.swapc, [
          A.r(0, 'x'),
          A.r(1, 'x'),
          A.rs(1),
          A.rs(2, 'xyzw', false, true),
          A.rs(3),
        ]),
        'uint s0 = ((r1.x != 0u) ? r3.x : floatBitsToUint(abs(uintBitsToFloat(r2.x))));',
      );
    });
    test('mov_sat clamps as a float with NaN to 0', () {
      final g = one(DxOp.mov, [A.r(0, 'x'), A.rs(1)], sat: true);
      expectLine(g, 'r0.x = floatBitsToUint(dxSat(uintBitsToFloat(r1.x)));');
      expect(
        g.source,
        contains(
          'float dxSat(float x) { return dxMin(dxMax(x, float(0.0)), float(1.0)); }',
        ),
      );
    });
    test('add, mul, div', () {
      expectLine(
        one(DxOp.add, [A.r(0), A.rs(1), A.rs(2)]),
        'r0.xyzw = floatBitsToUint(($f1 + $f2));',
      );
      expectLine(
        one(DxOp.mul, [A.r(0), A.rs(1), A.rs(2)]),
        'r0.xyzw = floatBitsToUint(($f1 * $f2));',
      );
      expectLine(
        one(DxOp.div, [A.r(0), A.rs(1), A.rs(2)]),
        'r0.xyzw = floatBitsToUint(($f1 / $f2));',
      );
    });
    test('mad is fused, as DXVK emits it', () {
      expectLine(
        one(DxOp.mad, [A.r(0), A.rs(1), A.rs(2), A.rs(3)]),
        'r0.xyzw = floatBitsToUint(fma($f1, $f2, $f3));',
      );
    });
    test('min and max return the non-NaN operand', () {
      final g = one(DxOp.min, [A.r(0, 'xy'), A.rs(1), A.rs(2)]);
      expectLine(
        g,
        'r0.xy = floatBitsToUint(dxMin(uintBitsToFloat(r1.xy), uintBitsToFloat(r2.xy)));',
      );
      expect(
        g.source,
        contains(
          'vec2 dxMin(vec2 a, vec2 b) { return mix(mix(min(a, b), a, dxIsNan(b)), b, dxIsNan(a)); }',
        ),
      );
      expectLine(
        one(DxOp.max, [A.r(0, 'z'), A.rs(1), A.rs(2)]),
        'r0.z = floatBitsToUint(dxMax(uintBitsToFloat(r1.z), uintBitsToFloat(r2.z)));',
      );
    });
    test('dp2, dp3, dp4 chain fma from the x product', () {
      expectLine(
        one(DxOp.dp2, [A.r(0, 'x'), A.rs(1), A.rs(2)]),
        'r0.x = floatBitsToUint(fma(uintBitsToFloat(r1.y), uintBitsToFloat(r2.y), (uintBitsToFloat(r1.x) * uintBitsToFloat(r2.x))));',
      );
      expectLine(
        one(DxOp.dp3, [A.r(0, 'yz'), A.rs(1), A.rs(2)]),
        'r0.yz = uvec2(floatBitsToUint(fma(uintBitsToFloat(r1.z), uintBitsToFloat(r2.z), fma(uintBitsToFloat(r1.y), uintBitsToFloat(r2.y), (uintBitsToFloat(r1.x) * uintBitsToFloat(r2.x))))));',
      );
      final g = one(DxOp.dp4, [A.r(0, 'w'), A.rs(1), A.rs(2)], sat: true);
      expect(
        bodyLines(g).any(
          (l) => l.startsWith(
            'r0.w = floatBitsToUint(dxSat(fma(uintBitsToFloat(r1.w), uintBitsToFloat(r2.w), fma(',
          ),
        ),
        isTrue,
      );
    });
    test('rcp, rsq, sqrt, exp, log, frc', () {
      expectLine(
        one(DxOp.rcp, [A.r(0, 'x'), A.rs(1)]),
        'r0.x = floatBitsToUint((float(1.0) / uintBitsToFloat(r1.x)));',
      );
      expectLine(
        one(DxOp.rsq, [A.r(0), A.rs(1)]),
        'r0.xyzw = floatBitsToUint(inversesqrt($f1));',
      );
      expectLine(
        one(DxOp.sqrt, [A.r(0), A.rs(1)]),
        'r0.xyzw = floatBitsToUint(sqrt($f1));',
      );
      expectLine(
        one(DxOp.exp, [A.r(0), A.rs(1)]),
        'r0.xyzw = floatBitsToUint(exp2($f1));',
      );
      expectLine(
        one(DxOp.log, [A.r(0), A.rs(1)]),
        'r0.xyzw = floatBitsToUint(log2($f1));',
      );
      expectLine(
        one(DxOp.frc, [A.r(0), A.rs(1)]),
        'r0.xyzw = floatBitsToUint(fract($f1));',
      );
    });
    test('rounding', () {
      expectLine(
        one(DxOp.roundNe, [A.r(0), A.rs(1)]),
        'r0.xyzw = floatBitsToUint(roundEven($f1));',
      );
      expectLine(
        one(DxOp.roundNi, [A.r(0), A.rs(1)]),
        'r0.xyzw = floatBitsToUint(floor($f1));',
      );
      expectLine(
        one(DxOp.roundPi, [A.r(0), A.rs(1)]),
        'r0.xyzw = floatBitsToUint(ceil($f1));',
      );
      expectLine(
        one(DxOp.roundZ, [A.r(0), A.rs(1)]),
        'r0.xyzw = floatBitsToUint(trunc($f1));',
      );
    });
    test('derivatives keep coarse and fine', () {
      expectLine(
        one(DxOp.derivRtx, [A.r(0), A.rs(1)]),
        'r0.xyzw = floatBitsToUint(dFdx($f1));',
      );
      expectLine(
        one(DxOp.derivRty, [A.r(0), A.rs(1)]),
        'r0.xyzw = floatBitsToUint(dFdy($f1));',
      );
      expectLine(
        one(DxOp.derivRtxCoarse, [A.r(0), A.rs(1)]),
        'r0.xyzw = floatBitsToUint(dFdxCoarse($f1));',
      );
      expectLine(
        one(DxOp.derivRtyCoarse, [A.r(0), A.rs(1)]),
        'r0.xyzw = floatBitsToUint(dFdyCoarse($f1));',
      );
      expectLine(
        one(DxOp.derivRtxFine, [A.r(0), A.rs(1)]),
        'r0.xyzw = floatBitsToUint(dFdxFine($f1));',
      );
      expectLine(
        one(DxOp.derivRtyFine, [A.r(0), A.rs(1)]),
        'r0.xyzw = floatBitsToUint(dFdyFine($f1));',
      );
    });
    test('sincos writes both before either lands', () {
      final g = one(DxOp.sincos, [A.r(1, 'x'), A.r(2, 'y'), A.rs(1)]);
      expectLine(g, 'float ts = sin(uintBitsToFloat(r1.x));');
      expectLine(g, 'float tc = cos(uintBitsToFloat(r1.y));');
      expectLine(g, 'r1.x = floatBitsToUint(ts);');
      expectLine(g, 'r2.y = floatBitsToUint(tc);');
      expectLine(
        one(DxOp.sincos, [A.nul, A.r(2, 'y'), A.rs(1)]),
        'r2.y = floatBitsToUint(tc);',
      );
    });
    test('modifiers, select-1 and immediates', () {
      expectLine(
        one(DxOp.add, [
          A.r(0, 'xy'),
          A.rs(1, 'xyzw', true, true),
          A.lf([0.5, -2, 1e-3, 0]),
        ]),
        'r0.xy = floatBitsToUint(((-abs(uintBitsToFloat(r1.xy))) + vec2(0.5, -2.0)));',
      );
      expectLine(
        one(DxOp.mul, [
          A.r(0, 'yw'),
          A.sel1(DxReg.temp, [1], 'z'),
          A.l1(A.f(1e-3)),
        ]),
        'r0.yw = floatBitsToUint((uintBitsToFloat(r1.zz) * vec2(0.001, 0.001)));',
      );
      expectLine(
        one(DxOp.mov, [A.r(0, 'x'), A.l1(0x7fc00000)]),
        'r0.x = 0x7fc00000u;',
      );
      expectLine(
        one(DxOp.add, [A.r(0, 'x'), A.rs(1), A.l1(0x7f800000)]),
        'r0.x = floatBitsToUint((uintBitsToFloat(r1.x) + uintBitsToFloat(0x7f800000u)));',
      );
    });
    test('constant buffers, also indexed by a register', () {
      expectLine(
        one(DxOp.mul, [A.r(0), A.rs(1), A.cb(1, 3, 'zzzz')]),
        'r0.xyzw = floatBitsToUint(($f1 * uintBitsToFloat(cb1.data[3].zzzz)));',
      );
      final g = translateAndCompile(
        pixelShader((a) => a.ins(DxOp.mov, [A.r(0), A.cbRel(0, 2, 1, 'y')])),
      );
      expectLine(g, 'r0.xyzw = cb0.data[int(r1.y) + 2].xyzw;');
      expect(g.blocks.map((b) => b.name), ['BufferCamera', 'BufferPost']);
    });
  });

  group('comparisons give all bits or none', () {
    for (final (op, glsl) in [
      (DxOp.eq, 'equal'),
      (DxOp.ne, 'notEqual'),
      (DxOp.lt, 'lessThan'),
      (DxOp.ge, 'greaterThanEqual'),
    ]) {
      test(dxOpName(op), () {
        expectLine(
          one(op, [A.r(0), A.rs(1), A.rs(2)]),
          'r0.xyzw = mix(uvec4(0u), uvec4(0xffffffffu), $glsl($f1, $f2));',
        );
      });
    }
    for (final (op, glsl, t) in [
      (DxOp.ieq, '==', 'int'),
      (DxOp.ine, '!=', 'int'),
      (DxOp.ilt, '<', 'int'),
      (DxOp.ige, '>=', 'int'),
      (DxOp.ult, '<', ''),
      (DxOp.uge, '>=', ''),
    ]) {
      test(dxOpName(op), () {
        final a = t.isEmpty ? 'r1.x' : 'int(r1.x)',
            b = t.isEmpty ? 'r2.x' : 'int(r2.x)';
        expectLine(
          one(op, [A.r(0, 'x'), A.rs(1), A.rs(2)]),
          'r0.x = (($a $glsl $b) ? 0xffffffffu : 0u);',
        );
      });
    }
    test('movc selects bits on any set bit', () {
      expectLine(
        one(DxOp.movc, [A.r(0, 'xy'), A.rs(1), A.rs(2), A.rs(3)]),
        'r0.xy = mix(r3.xy, r2.xy, notEqual(r1.xy, uvec2(0u)));',
      );
      expectLine(
        one(DxOp.movc, [A.r(0, 'x'), A.rs(1), A.rs(2), A.rs(3)], sat: true),
        'r0.x = floatBitsToUint(dxSat(((r1.x != 0u) ? uintBitsToFloat(r2.x) : uintBitsToFloat(r3.x))));',
      );
    });
    test('swapc', () {
      final g = one(DxOp.swapc, [
        A.r(0, 'x'),
        A.r(1, 'x'),
        A.rs(1),
        A.rs(2),
        A.rs(3),
      ]);
      expectLine(g, 'uint s0 = ((r1.x != 0u) ? r3.x : r2.x);');
      expectLine(g, 'uint s1 = ((r1.x != 0u) ? r2.x : r3.x);');
    });
  });

  group('integer and bit operations', () {
    test('bitwise', () {
      expectLine(
        one(DxOp.and, [A.r(0), A.rs(1), A.rs(2)]),
        'r0.xyzw = (r1.xyzw & r2.xyzw);',
      );
      expectLine(
        one(DxOp.or, [A.r(0), A.rs(1), A.rs(2)]),
        'r0.xyzw = (r1.xyzw | r2.xyzw);',
      );
      expectLine(
        one(DxOp.xor, [A.r(0), A.rs(1), A.rs(2)]),
        'r0.xyzw = (r1.xyzw ^ r2.xyzw);',
      );
      expectLine(one(DxOp.not, [A.r(0), A.rs(1)]), 'r0.xyzw = (~r1.xyzw);');
    });
    test('iadd with a negated source, ineg, imad, umad', () {
      expectLine(
        one(DxOp.iadd, [A.r(0, 'x'), A.rs(1), A.rs(2, 'xyzw', true)]),
        'r0.x = uint((int(r1.x) + (-int(r2.x))));',
      );
      expectLine(
        one(DxOp.ineg, [A.r(0, 'x'), A.rs(1)]),
        'r0.x = uint((-int(r1.x)));',
      );
      expectLine(
        one(DxOp.imad, [A.r(0, 'x'), A.rs(1), A.rs(2), A.rs(3)]),
        'r0.x = uint((int(r1.x) * int(r2.x) + int(r3.x)));',
      );
      expectLine(
        one(DxOp.umad, [A.r(0, 'x'), A.rs(1), A.rs(2), A.rs(3)]),
        'r0.x = (r1.x * r2.x + r3.x);',
      );
    });
    test('integer min and max', () {
      expectLine(
        one(DxOp.imax, [A.r(0, 'x'), A.rs(1), A.rs(2)]),
        'r0.x = uint(max(int(r1.x), int(r2.x)));',
      );
      expectLine(
        one(DxOp.imin, [A.r(0, 'x'), A.rs(1), A.rs(2)]),
        'r0.x = uint(min(int(r1.x), int(r2.x)));',
      );
      expectLine(
        one(DxOp.umax, [A.r(0, 'x'), A.rs(1), A.rs(2)]),
        'r0.x = max(r1.x, r2.x);',
      );
      expectLine(
        one(DxOp.umin, [A.r(0, 'x'), A.rs(1), A.rs(2)]),
        'r0.x = min(r1.x, r2.x);',
      );
    });
    test('shifts use the low five bits of the count', () {
      expectLine(
        one(DxOp.ishl, [A.r(0, 'x'), A.rs(1), A.l1(33)]),
        'r0.x = uint((int(r1.x) << (0x00000021u & uint(31u))));',
      );
      expectLine(
        one(DxOp.ishr, [A.r(0, 'xy'), A.rs(1), A.rs(2)]),
        'r0.xy = uvec2((ivec2(r1.xy) >> (r2.xy & uvec2(31u))));',
      );
      expectLine(
        one(DxOp.ushr, [A.r(0, 'x'), A.rs(1), A.rs(2)]),
        'r0.x = (r1.x >> (r2.x & uint(31u)));',
      );
    });
    test('imul and umul give both halves', () {
      final g = one(DxOp.imul, [A.r(0, 'x'), A.r(1, 'x'), A.rs(2), A.rs(3)]);
      expectLine(g, 'int tl = (int(r2.x) * int(r3.x));');
      expectLine(g, 'imulExtended(int(r2.x), int(r3.x), th, tx);');
      expectLine(
        one(DxOp.umul, [A.nul, A.r(1, 'x'), A.rs(2), A.rs(3)]),
        'uint tl = (r2.x * r3.x);',
      );
    });
    test('udiv by zero gives all bits', () {
      final g = one(DxOp.udiv, [A.r(0, 'x'), A.r(1, 'x'), A.rs(2), A.rs(3)]);
      expectLine(g, 'uint tq = dxUdiv(r2.x, r3.x);');
      expectLine(g, 'uint tr = dxUrem(r2.x, r3.x);');
      expect(g.source, contains('return b == 0u ? 0xffffffffu : a / b;'));
    });
    test('conversions saturate like D3D', () {
      expectLine(
        one(DxOp.itof, [A.r(0), A.rs(1)]),
        'r0.xyzw = floatBitsToUint(vec4(ivec4(r1.xyzw)));',
      );
      expectLine(
        one(DxOp.utof, [A.r(0, 'x'), A.rs(1)]),
        'r0.x = floatBitsToUint(float(r1.x));',
      );
      final g = one(DxOp.ftoi, [A.r(0, 'xy'), A.rs(1)]);
      expectLine(g, 'r0.xy = uvec2(dxFtoi(uintBitsToFloat(r1.xy)));');
      expect(g.source, contains('ivec2 dxFtoi(vec2 x)'));
      expectLine(
        one(DxOp.ftou, [A.r(0, 'x'), A.rs(1)]),
        'r0.x = dxFtou(uintBitsToFloat(r1.x));',
      );
    });
    test('bit counts and scans', () {
      expectLine(
        one(DxOp.countbits, [A.r(0, 'x'), A.rs(1)]),
        'r0.x = uint(bitCount(r1.x));',
      );
      expectLine(
        one(DxOp.bfrev, [A.r(0, 'x'), A.rs(1)]),
        'r0.x = bitfieldReverse(r1.x);',
      );
      expectLine(
        one(DxOp.firstbitLo, [A.r(0, 'x'), A.rs(1)]),
        'r0.x = uint(findLSB(r1.x));',
      );
      expectLine(
        one(DxOp.firstbitHi, [A.r(0, 'x'), A.rs(1)]),
        'r0.x = dxFirstbitHi(r1.x);',
      );
      expectLine(
        one(DxOp.firstbitShi, [A.r(0, 'x'), A.rs(1)]),
        'r0.x = dxFirstbitShi(int(r1.x));',
      );
    });
    test('bit fields per lane, read before written', () {
      expectLine(
        one(DxOp.ubfe, [
          A.r(1, 'xy'),
          A.l([8, 8, 0, 0]),
          A.l([0, 8, 0, 0]),
          A.rs(1, 'yxzw'),
        ]),
        'r1.xy = uvec2(dxUbfe(0x00000008u, 0x00000000u, r1.y), dxUbfe(0x00000008u, 0x00000008u, r1.x));',
      );
      expectLine(
        one(DxOp.ibfe, [A.r(0, 'x'), A.rs(1), A.rs(2), A.rs(3)]),
        'r0.x = uint(dxIbfe(r1.x, r2.x, int(r3.x)));',
      );
      expectLine(
        one(DxOp.bfi, [A.r(0, 'x'), A.rs(1), A.rs(2), A.rs(3), A.rs(0)]),
        'r0.x = dxBfi(r1.x, r2.x, r3.x, r0.x);',
      );
    });
    test('half floats', () {
      expectLine(
        one(DxOp.f32tof16, [A.r(0, 'xy'), A.rs(1)]),
        'r0.xy = uvec2(dxF32to16(uintBitsToFloat(r1.x)), dxF32to16(uintBitsToFloat(r1.y)));',
      );
      expectLine(
        one(DxOp.f16tof32, [A.r(0, 'x'), A.rs(1)]),
        'r0.x = floatBitsToUint(dxF16to32(r1.x));',
      );
    });
    test('carry and borrow', () {
      expectLine(
        one(DxOp.uaddc, [A.r(0, 'x'), A.r(1, 'x'), A.rs(2), A.rs(3)]),
        'uint tc; uint tv = uaddCarry(r2.x, r3.x, tc);',
      );
      expectLine(
        one(DxOp.usubb, [A.r(0, 'x'), A.r(1, 'x'), A.rs(2), A.rs(3)]),
        'uint tc; uint tv = usubBorrow(r2.x, r3.x, tc);',
      );
    });
  });

  group('flow control', () {
    test('if, else, loops and conditional exits', () {
      final g = translateAndCompile(
        pixelShader((a) {
          a.ins(DxOp.ifOp, [
            A.sel1(DxReg.temp, [1], 'x'),
          ], ctrl: 1 << 7);
          a.ins(DxOp.loop, []);
          a.ins(DxOp.breakc, [
            A.sel1(DxReg.temp, [1], 'y'),
          ], ctrl: 0);
          a.ins(DxOp.continuec, [
            A.sel1(DxReg.temp, [1], 'z'),
          ], ctrl: 1 << 7);
          a.ins(DxOp.breakOp, []);
          a.ins(DxOp.endloop, []);
          a.ins(DxOp.elseOp, []);
          a.ins(DxOp.discard, [
            A.sel1(DxReg.temp, [1], 'w'),
          ], ctrl: 1 << 7);
          a.ins(DxOp.retc, [
            A.sel1(DxReg.temp, [2], 'x'),
          ], ctrl: 0);
          a.ins(DxOp.endif, []);
        }),
      );
      for (final l in [
        'if (r1.x != 0u) {',
        'while (true) {',
        'if (r1.y == 0u) break;',
        'if (r1.z != 0u) continue;',
        'break;',
        '} else {',
        'if (r1.w != 0u) discard;',
        'if (r2.x == 0u) return;',
      ]) {
        expectLine(g, l);
      }
    });
    test('switch', () {
      final g = translateAndCompile(
        pixelShader((a) {
          a.ins(DxOp.switchOp, [
            A.sel1(DxReg.temp, [1], 'x'),
          ]);
          a.ins(DxOp.caseOp, [A.l1(3)]);
          a.ins(DxOp.mov, [A.r(0), A.rs(2)]);
          a.ins(DxOp.breakOp, []);
          a.ins(DxOp.defaultOp, []);
          a.ins(DxOp.breakOp, []);
          a.ins(DxOp.endswitch, []);
          a.ins(DxOp.nop, []);
        }),
      );
      expectLine(g, 'switch (int(r1.x)) {');
      expectLine(g, 'case 3:');
      expectLine(g, 'default:');
    });
    test('indexable temps and the immediate constant buffer', () {
      final a = pixelShader(
        (a) {
          a.ins(DxOp.mov, [
            A.dst(DxReg.indexableTemp, [0, 1], 'xy'),
            A.rs(1),
          ]);
          a.ins(DxOp.mov, [
            A.r(0),
            [
              2 |
                  1 << 2 |
                  0xe4 << 4 |
                  DxReg.indexableTemp << 12 |
                  2 << 20 |
                  2 << 25,
              0,
              ...A.sel1(DxReg.temp, [1], 'x'),
            ],
          ]);
          a.ins(DxOp.mov, [
            A.r(2),
            [
              2 |
                  1 << 2 |
                  0xe4 << 4 |
                  DxReg.immediateConstantBuffer << 12 |
                  1 << 20 |
                  3 << 22,
              1,
              ...A.sel1(DxReg.temp, [1], 'y'),
            ],
          ]);
        },
        decl: (a) {
          a.ins(DxOp.dclIndexableTemp, [
            [0, 4, 4],
          ]);
          a.ins(DxOp.customdata, [
            [10, 1, 2, 3, 4, 5, 6, 7, 8],
          ], ctrl: 3);
        },
      );
      final g = translateAndCompile(a);
      expectLine(g, 'precise uvec4 x0[4];');
      expectLine(g, 'x0[1].xy = r1.xy;');
      expectLine(g, 'r0.xyzw = x0[int(r1.x)].xyzw;');
      expectLine(g, 'r2.xyzw = icb[int(r1.y) + 1].xyzw;');
      expect(
        g.source,
        contains(
          'const uvec4 icb[2] = uvec4[2](uvec4(0x1u, 0x2u, 0x3u, 0x4u), uvec4(0x5u, 0x6u, 0x7u, 0x8u));',
        ),
      );
    });
  });
}
