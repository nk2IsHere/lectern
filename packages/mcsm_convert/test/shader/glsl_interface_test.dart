import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:test/test.dart';

import 'support.dart';

typedef A = Asm;

void main() {
  test(
    'vertex ids leave out the base vertex and instance, as D3D and DXVK do',
    () {
      final a = Asm(DxStage.vertex)
        ..input('SV_InstanceID', 0, sv: 8, type: 1, mask: 1)
        ..input('SV_VertexID', 1, sv: 6, type: 1, mask: 1)
        ..input('POSITION', 2, mask: 7)
        ..output('SV_Position', 0, sv: 1)
        ..output('TEXCOORD', 1)
        ..ins(DxOp.dclInputSgv, [
          A.dst(DxReg.input, [0], 'x'),
          [8],
        ])
        ..ins(DxOp.dclInputSgv, [
          A.dst(DxReg.input, [1], 'x'),
          [6],
        ])
        ..ins(DxOp.dclInput, [
          A.dst(DxReg.input, [2], 'xyz'),
        ])
        ..ins(DxOp.dclOutputSiv, [
          A.o(0),
          [1],
        ])
        ..dclOutput(1)
        ..dclTemps(1)
        ..ins(DxOp.iadd, [A.r(0, 'x'), A.v(0), A.v(1)])
        ..ins(DxOp.mov, [A.o(0), A.v(2, 'xyzz')])
        ..ins(DxOp.mov, [A.o(1), A.rs(0, 'xxxx')])
        ..ins(DxOp.ret, []);
      final g = translateAndCompile(a);
      expect(
        g.source,
        contains('v0 = uvec4(uint(gl_InstanceIndex - gl_BaseInstance));'),
      );
      expect(
        g.source,
        contains('v1 = uvec4(uint(gl_VertexIndex - gl_BaseVertex));'),
      );
      // The only attribute is numbered 0 (impellerc reflects 0..n-1).
      expect(g.source, contains('layout(location = 0) in vec3 vsi2;'));
      expect(g.vertexInputs.single.register, 2);
      expect(g.source, contains('gl_Position = uintBitsToFloat(o0);'));
      expect(g.source, contains('layout(location = 1) out vec4 vso1;'));
    },
  );

  test('a depth-clamped vertex stage clamps its position depth to [0, w] '
      'and hands the unclamped depth to the per-pixel clamp', () {
    Asm shader() => Asm(DxStage.vertex)
      ..input('POSITION', 0)
      ..output('SV_Position', 0, sv: 1)
      ..ins(DxOp.dclInput, [
        A.dst(DxReg.input, [0], 'xyzw'),
      ])
      ..ins(DxOp.dclOutputSiv, [
        A.o(0),
        [1],
      ])
      ..ins(DxOp.mov, [A.o(0), A.v(0)])
      ..ins(DxOp.ret, []);
    const clamp = 'gl_Position.z = clamp(gl_Position.z, 0.0, gl_Position.w);';
    const varying = 'layout(location = 15) noperspective out float mcsmDepth;';
    // A whole triangle past the far plane keeps its own depth up to the
    // clamp, per pixel as Direct3D clamps it, not pulled nearer per vertex.
    final clamped = translateAndCompile(shader(), clampDepth: true).source;
    expect(clamped, contains(clamp));
    expect(clamped, contains(varying));
    expect(
      clamped.indexOf('mcsmDepth = gl_Position.z / gl_Position.w;'),
      allOf(isNonNegative, lessThan(clamped.indexOf(clamp))),
    );
    final plain = translateAndCompile(shader()).source;
    expect(plain, isNot(contains(clamp)));
    expect(plain, isNot(contains('mcsmDepth')));
    expect(
      depthClampPixelShader,
      contains('layout(location = 15) noperspective in float mcsmDepth;'),
    );
    expect(
      depthClampPixelShader,
      contains('gl_FragDepth = clamp(mcsmDepth, 0.0, 1.0);'),
    );
    compileGlsl(depthClampPixelShader, 'frag');
  });

  test('pixel inputs keep their interpolation and SV_Position.w is 1/w', () {
    final a = Asm(DxStage.pixel)
      ..input('TEXCOORD', 0)
      ..input('COLOR', 1, type: 1)
      ..input('SV_Position', 2, sv: 1)
      ..output('SV_Target', 0)
      ..dclInputPs(0, 'xyzw', 4)
      ..dclInputPs(1, 'xyzw', 1)
      ..ins(DxOp.dclInputPsSiv, [
        A.dst(DxReg.input, [2], 'xyzw'),
        [1],
      ], ctrl: 4)
      ..dclOutput(0)
      ..dclTemps(1)
      ..ins(DxOp.add, [A.o(0), A.v(0), A.v(2)])
      ..ins(DxOp.ret, []);
    final g = translateAndCompile(a);
    expect(
      g.source,
      contains('layout(location = 0) noperspective in vec4 psi0;'),
    );
    expect(g.source, contains('layout(location = 1) flat in uvec4 psi1;'));
    expect(
      g.source,
      contains(
        'v2 = floatBitsToUint(vec4(gl_FragCoord.xyz, 1.0 / gl_FragCoord.w));',
      ),
    );
  });

  test('Vulkan float controls (IEEE NaN, infinity and -0) on request only', () {
    // The SPIR-V side is checked where bundles are built (shader_bundle_test).
    final a = pixelShader((a) => a.ins(DxOp.add, [A.r(0), A.cb(0, 0), A.v(0)]));
    final g = translateAndCompile(a);
    expect(g.source, isNot(contains('spirv_execution_mode')));
    final on = translateDxbc(a.build(), testBindings, floatControls: true);
    expect(on.source, contains('spirv_execution_mode('));
  });

  test('the fast form drops precise and the NaN rules, and still compiles', () {
    final a = pixelShader(
      (a) => a
        ..ins(DxOp.max, [A.r(0), A.cb(0, 0), A.v(0)])
        ..ins(DxOp.add, [A.r(1), A.r(0), A.v(0)], sat: true),
    );
    final exact = translateDxbc(a.build(), testBindings);
    expect(exact.source, contains('precise uvec4 r0'));
    expect(exact.source, contains('dxIsNan'));
    final fast = translateAndCompile(a, exact: false);
    expect(fast.source, isNot(contains('precise')));
    expect(fast.source, isNot(contains('dxIsNan')));
    expect(fast.source, contains('return max(a, b);'));
    expect(fast.source, contains('greaterThan(x, vec4(0.0))'));
  });
}
