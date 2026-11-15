import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

double _f(double x) => ucrt.r32(x);

// The list forms' inputs copied in once, each element read once through
// the list (a typed list read through List<double> boxes per read, and the
// products read each element four times), and the result copied out.
final _ma = Float64List(16), _mb = Float64List(16), _mo = Float64List(16);

void _copyIn(List<double> from, Float64List to) {
  for (var i = 0; i < 16; i++) {
    to[i] = from[i];
  }
}

List<double> _copyOut(Float64List from) {
  final out = List<double>.filled(16, 0);
  for (var i = 0; i < 16; i++) {
    out[i] = from[i];
  }
  return out;
}

/// A 4×4 matrix inverse as Minecraft2.exe computes it (its Matrix4
/// inverse: cofactors, one reciprocal of the determinant, each step a
/// float32 SSE operation in its order), on 16 floats in memory order; a
/// zero determinant gives the identity (formats/s2/frame.md "Matrices").
/// Generated from the exe by the research script sse_to_dart.py.
List<double> matrixInverse(List<double> a) {
  _copyIn(a, _ma);
  matrixInverseInto(_ma, _mo);
  return _copyOut(_mo);
}

/// [matrixInverse] of [a] written into [out] (not [a]): typed, so a
/// read or write boxes no double (perf).
void matrixInverseInto(Float64List a, Float64List out) {
  final t1 = _f(a[2] * a[5]);
  final t2 = _f(a[0] * a[6]);
  final t3 = _f(a[7] * a[2]);
  final t4 = _f(a[1] * a[6]);
  final t5 = _f(a[7] * a[1]);
  final t6 = _f(t4 - t1);
  final t7 = _f(a[3] * a[5]);
  final t8 = _f(t5 - t7);
  final t9 = _f(a[3] * a[6]);
  final t10 = _f(a[11] * t6);
  final t11 = _f(t3 - t9);
  final t12 = _f(a[0] * a[7]);
  final t13 = _f(a[10] * t8);
  final t14 = _f(a[9] * t11);
  final t15 = _f(t10 - t13);
  final t16 = _f(a[4] * a[2]);
  final t17 = _f(t15 + t14);
  final t18 = _f(t2 - t16);
  final t19 = _f(a[8] * t11);
  final t20 = _f(a[4] * a[3]);
  final t21 = _f(a[0] * a[5]);
  final t22 = _f(t12 - t20);
  final t23 = _f(t18 * a[11]);
  final t24 = _f(t22 * a[10]);
  final t25 = _f(t23 - t24);
  final t26 = _f(a[4] * a[1]);
  final t27 = _f(t21 - t26);
  final t28 = _f(t22 * a[9]);
  final t29 = _f(t25 + t19);
  final t30 = _f(t27 * a[11]);
  final t31 = _f(t30 - t28);
  final t32 = _f(a[8] * t8);
  final t33 = _f(t18 * a[9]);
  final t34 = _f(t31 + t32);
  final t35 = _f(t27 * a[10]);
  final t36 = _f(a[8] * t6);
  final t37 = _f(t35 - t33);
  final t38 = _f(a[14] * t34);
  final t39 = _f(t37 + t36);
  final t40 = _f(a[13] * t29);
  final t41 = _f(a[15] * t39);
  final t42 = _f(t41 - t38);
  final t43 = _f(a[12] * t17);
  final t44 = _f(t42 + t40);
  final t45 = _f(t44 - t43);
  if (t45 == 0) {
    out
      ..fillRange(0, 16, 0)
      ..[0] = 1
      ..[5] = 1
      ..[10] = 1
      ..[15] = 1;
    return;
  }
  final t46 = _f(a[9] * a[6]);
  final t47 = _f(a[10] * a[5]);
  final t48 = _f(a[11] * a[5]);
  final t49 = _f(t47 - t46);
  final t50 = _f(a[11] * a[6]);
  final t51 = _f(a[9] * a[7]);
  final t52 = _f(a[10] * a[1]);
  final t53 = _f(t48 - t51);
  final t54 = _f(a[10] * a[7]);
  final t55 = _f(ucrt.f32FromBits(0x3f800000) / t45);
  final t56 = _f(t50 - t54);
  final t57 = _f(t49 * a[15]);
  final t58 = _f(t53 * a[14]);
  final t59 = _f(t56 * a[13]);
  final t60 = _f(t57 - t58);
  final t61 = _f(a[9] * a[2]);
  final t62 = _f(t60 + t59);
  final t63 = _f(t52 - t61);
  final t64 = _f(a[11] * a[1]);
  final t65 = _f(a[9] * a[3]);
  final t66 = _f(a[11] * a[2]);
  final t67 = _f(t64 - t65);
  final t68 = _f(t62 * t55);
  final t69 = _f(a[10] * a[3]);
  out[0] = t68;
  final t70 = _f(t63 * a[15]);
  final t71 = _f(t66 - t69);
  final t72 = _f(t67 * a[14]);
  final t73 = _f(t70 - t72);
  final t74 = _f(t71 * a[13]);
  final t75 = _f(t73 + t74);
  final t76 = _f(a[13] * t11);
  final t77 = _f(t75 * t55);
  final t78 = -t77;
  out[1] = t78;
  final t79 = _f(a[15] * t6);
  final t80 = _f(a[14] * t8);
  final t81 = _f(t79 - t80);
  final t82 = _f(t55 * t17);
  final t83 = _f(a[4] * a[11]);
  final t84 = _f(a[4] * a[10]);
  final t85 = _f(t81 + t76);
  final t86 = -t82;
  out[3] = t86;
  final t87 = _f(t85 * t55);
  out[2] = t87;
  final t88 = _f(a[8] * a[6]);
  final t89 = _f(t84 - t88);
  final t90 = _f(a[8] * a[7]);
  final t91 = _f(t83 - t90);
  final t92 = _f(t56 * a[12]);
  final t93 = _f(t53 * a[12]);
  final t94 = _f(t89 * a[15]);
  final t95 = _f(t91 * a[13]);
  final t96 = _f(t71 * a[12]);
  final t97 = _f(t67 * a[12]);
  final t98 = _f(t91 * a[14]);
  final t99 = _f(t94 - t98);
  final t100 = _f(a[8] * a[2]);
  final t101 = _f(t99 + t92);
  final t102 = _f(a[0] * a[11]);
  final t103 = _f(a[0] * a[10]);
  final t104 = _f(t101 * t55);
  final t105 = _f(t103 - t100);
  final t106 = _f(a[8] * a[3]);
  final t107 = -t104;
  out[4] = t107;
  final t108 = _f(t102 - t106);
  final t109 = _f(t105 * a[15]);
  final t110 = _f(a[15] * t18);
  final t111 = _f(t108 * a[13]);
  final t112 = _f(t108 * a[14]);
  final t113 = _f(t109 - t112);
  final t114 = _f(a[14] * t22);
  final t115 = _f(t110 - t114);
  final t116 = _f(t55 * t29);
  final t117 = _f(t113 + t96);
  final t118 = _f(a[4] * a[9]);
  final t119 = _f(t117 * t55);
  out[7] = t116;
  out[5] = t119;
  final t120 = _f(a[12] * t11);
  final t121 = _f(t115 + t120);
  final t122 = _f(t121 * t55);
  final t123 = -t122;
  out[6] = t123;
  final t124 = _f(a[8] * a[1]);
  final t125 = _f(a[8] * a[5]);
  final t126 = _f(t118 - t125);
  final t127 = _f(t126 * a[15]);
  final t128 = _f(t127 - t95);
  final t129 = _f(a[0] * a[9]);
  final t130 = _f(t128 + t93);
  final t131 = _f(t129 - t124);
  final t132 = _f(t130 * t55);
  final t133 = _f(t131 * a[15]);
  final t134 = _f(a[15] * t27);
  final t135 = _f(t133 - t111);
  out[8] = t132;
  final t136 = _f(t135 + t97);
  final t137 = _f(a[12] * t8);
  final t138 = _f(t136 * t55);
  final t139 = -t138;
  out[9] = t139;
  final t140 = _f(a[13] * t22);
  final t141 = _f(t134 - t140);
  final t142 = _f(t141 + t137);
  final t143 = _f(t142 * t55);
  final t144 = _f(t89 * a[13]);
  final t145 = _f(t55 * t34);
  final t146 = _f(t105 * a[13]);
  final t147 = _f(a[13] * t18);
  final t148 = -t145;
  out[11] = t148;
  final t149 = _f(t126 * a[14]);
  final t150 = _f(t131 * a[14]);
  final t151 = _f(a[14] * t27);
  final t152 = _f(t149 - t144);
  final t153 = _f(t49 * a[12]);
  final t154 = _f(t150 - t146);
  final t155 = _f(t151 - t147);
  final t156 = _f(t63 * a[12]);
  final t157 = _f(a[12] * t6);
  final t158 = _f(t152 + t153);
  final t159 = _f(t154 + t156);
  out[10] = t143;
  final t160 = _f(t155 + t157);
  final t161 = _f(t158 * t55);
  final t162 = _f(t159 * t55);
  final t163 = _f(t160 * t55);
  final t164 = -t161;
  final t165 = _f(t55 * t39);
  final t166 = -t163;
  out[12] = t164;
  out[14] = t166;
  out[13] = t162;
  out[15] = t165;
}

/// The exe's 4×4 matrix product `a · b` (rows of [a] times columns of
/// [b], sums left to right), on 16 floats in memory order.
List<double> matrixMultiply(List<double> a, List<double> b) {
  _copyIn(a, _ma);
  _copyIn(b, _mb);
  matrixMultiplyInto(_ma, _mb, _mo);
  return _copyOut(_mo);
}

/// [matrixMultiply] of [a] and [b] written into [out] (neither of them):
/// typed, so a read or write boxes no double (perf).
void matrixMultiplyInto(Float64List a, Float64List b, Float64List out) {
  final t1 = _f(a[1] * b[4]);
  final t2 = _f(a[2] * b[8]);
  final t3 = _f(a[0] * b[0]);
  final t4 = _f(t3 + t1);
  final t5 = _f(a[3] * b[12]);
  final t6 = _f(t4 + t2);
  final t7 = _f(t6 + t5);
  out[0] = t7;
  final t8 = _f(b[1] * a[0]);
  final t9 = _f(b[5] * a[1]);
  final t10 = _f(b[9] * a[2]);
  final t11 = _f(t8 + t9);
  final t12 = _f(b[13] * a[3]);
  final t13 = _f(t11 + t10);
  final t14 = _f(b[10] * a[2]);
  final t15 = _f(t13 + t12);
  final t16 = _f(b[6] * a[1]);
  out[1] = t15;
  final t17 = _f(b[2] * a[0]);
  final t18 = _f(t17 + t16);
  final t19 = _f(b[14] * a[3]);
  final t20 = _f(t18 + t14);
  final t21 = _f(b[11] * a[2]);
  final t22 = _f(t20 + t19);
  final t23 = _f(b[7] * a[1]);
  out[2] = t22;
  final t24 = _f(b[3] * a[0]);
  final t25 = _f(t24 + t23);
  final t26 = _f(b[15] * a[3]);
  final t27 = _f(t25 + t21);
  final t28 = _f(a[6] * b[8]);
  final t29 = _f(t27 + t26);
  final t30 = _f(a[5] * b[4]);
  out[3] = t29;
  final t31 = _f(a[4] * b[0]);
  final t32 = _f(t31 + t30);
  final t33 = _f(t32 + t28);
  final t34 = _f(a[4] * b[1]);
  final t35 = _f(a[6] * b[9]);
  final t36 = _f(a[7] * b[12]);
  final t37 = _f(t33 + t36);
  final t38 = _f(a[5] * b[5]);
  final t39 = _f(t34 + t38);
  out[4] = t37;
  final t40 = _f(a[7] * b[13]);
  final t41 = _f(a[4] * b[2]);
  final t42 = _f(t39 + t35);
  final t43 = _f(a[4] * b[3]);
  final t44 = _f(a[6] * b[11]);
  final t45 = _f(a[6] * b[10]);
  final t46 = _f(t42 + t40);
  final t47 = _f(a[5] * b[6]);
  final t48 = _f(a[5] * b[7]);
  final t49 = _f(t41 + t47);
  out[5] = t46;
  final t50 = _f(a[7] * b[15]);
  final t51 = _f(a[7] * b[14]);
  final t52 = _f(t43 + t48);
  final t53 = _f(t49 + t45);
  final t54 = _f(t52 + t44);
  final t55 = _f(a[10] * b[8]);
  final t56 = _f(t53 + t51);
  final t57 = _f(a[9] * b[4]);
  final t58 = _f(t54 + t50);
  out[6] = t56;
  out[7] = t58;
  final t59 = _f(a[8] * b[0]);
  final t60 = _f(a[8] * b[1]);
  final t61 = _f(t59 + t57);
  final t62 = _f(a[11] * b[12]);
  final t63 = _f(t61 + t55);
  final t64 = _f(a[10] * b[9]);
  final t65 = _f(t63 + t62);
  final t66 = _f(a[9] * b[5]);
  final t67 = _f(t60 + t66);
  out[8] = t65;
  final t68 = _f(a[11] * b[13]);
  final t69 = _f(a[8] * b[2]);
  final t70 = _f(t67 + t64);
  final t71 = _f(a[8] * b[3]);
  final t72 = _f(a[10] * b[11]);
  final t73 = _f(a[10] * b[10]);
  final t74 = _f(t70 + t68);
  final t75 = _f(a[9] * b[6]);
  final t76 = _f(a[9] * b[7]);
  final t77 = _f(t69 + t75);
  out[9] = t74;
  final t78 = _f(a[11] * b[14]);
  final t79 = _f(t71 + t76);
  final t80 = _f(t77 + t73);
  final t81 = _f(t80 + t78);
  out[10] = t81;
  final t82 = _f(t79 + t72);
  final t83 = _f(a[11] * b[15]);
  final t84 = _f(a[13] * b[4]);
  final t85 = _f(a[14] * b[8]);
  final t86 = _f(t82 + t83);
  out[11] = t86;
  final t87 = _f(a[12] * b[0]);
  final t88 = _f(a[12] * b[1]);
  final t89 = _f(t87 + t84);
  final t90 = _f(a[15] * b[12]);
  final t91 = _f(t89 + t85);
  final t92 = _f(a[14] * b[9]);
  final t93 = _f(t91 + t90);
  final t94 = _f(a[13] * b[5]);
  final t95 = _f(t88 + t94);
  out[12] = t93;
  final t96 = _f(a[15] * b[13]);
  final t97 = _f(a[12] * b[3]);
  final t98 = _f(t95 + t92);
  final t99 = _f(a[12] * b[2]);
  final t100 = _f(a[14] * b[11]);
  final t101 = _f(t98 + t96);
  final t102 = _f(a[14] * b[10]);
  final t103 = _f(a[13] * b[6]);
  final t104 = _f(a[13] * b[7]);
  final t105 = _f(t99 + t103);
  out[13] = t101;
  final t106 = _f(a[15] * b[14]);
  final t107 = _f(t97 + t104);
  final t108 = _f(a[15] * b[15]);
  final t109 = _f(t105 + t102);
  final t110 = _f(t107 + t100);
  final t111 = _f(t109 + t106);
  final t112 = _f(t110 + t108);
  out[14] = t111;
  out[15] = t112;
}
