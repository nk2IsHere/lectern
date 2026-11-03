import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:test/test.dart';

import 'support.dart';

typedef A = Asm;

/// The standard pixel shader with t0 (2D), t1 (2D array), t2 (3D uint), t3
/// (2D array, compared), t4 (buffer) and t5 (cube) declared.
GlslShader tex(void Function(Asm a) body) => translateAndCompile(
  pixelShader(
    body,
    decl: (a) {
      a
        ..dclSampler(0)
        ..dclSampler(1)
        ..dclSampler(2, 1)
        ..dclResource(0, DxDim.tex2d)
        ..dclResource(1, DxDim.tex2dArray)
        ..dclResource(2, DxDim.tex3d, 4)
        ..dclResource(3, DxDim.tex2dArray)
        ..dclResource(4, DxDim.buffer)
        ..dclResource(5, DxDim.cube);
    },
  ),
);

/// Extended opcode token with texel offsets u, v (4-bit signed).
List<int> off(int u, int v) => [1 | (u & 0xf) << 9 | (v & 0xf) << 13];

void main() {
  group('sampling', () {
    test('sample, through the resource swizzle', () {
      final g = tex(
        (a) => a.ins(DxOp.sample, [
          A.r(0, 'xyz'),
          A.rs(1),
          A.t(0, 'wzyx'),
          A.s(0),
        ]),
      );
      expectLine(
        g,
        'r0.xyz = floatBitsToUint((texture(sampler2D(Sampler_sPostInput0, s0), uintBitsToFloat(r1.xy))).wzy);',
      );
      expect(g.samplers.single.toJson(), {
        'name': 's0',
        'slot': 0,
        'comparison': false,
      });
      expect(g.textures.single.toJson(), {
        'name': 'Sampler_sPostInput0',
        'type': 'texture2D',
        'parameter': 111,
        'slot': 0,
      });
    });
    test('sample with offsets, bias, level and gradients', () {
      final g = tex((a) {
        a.ins(DxOp.sample, [A.r(0), A.rs(1), A.t(0), A.s(0)], ext: off(-1, 2));
        a.ins(DxOp.sampleB, [
          A.r(0),
          A.rs(1),
          A.t(0),
          A.s(0),
          A.sel1(DxReg.temp, [2], 'x'),
        ]);
        a.ins(DxOp.sampleL, [
          A.r(0),
          A.rs(1),
          A.t(1),
          A.s(1),
          A.sel1(DxReg.temp, [2], 'y'),
        ]);
        a.ins(DxOp.sampleD, [
          A.r(0),
          A.rs(1),
          A.t(1),
          A.s(1),
          A.rs(2),
          A.rs(3),
        ]);
      });
      expectLine(
        g,
        'r0.xyzw = floatBitsToUint((textureOffset(sampler2D(Sampler_sPostInput0, s0), uintBitsToFloat(r1.xy), ivec2(-1, 2))).xyzw);',
      );
      expectLine(
        g,
        'r0.xyzw = floatBitsToUint((texture(sampler2D(Sampler_sPostInput0, s0), uintBitsToFloat(r1.xy), uintBitsToFloat(r2.x))).xyzw);',
      );
      expectLine(
        g,
        'r0.xyzw = floatBitsToUint((textureLod(sampler2DArray(Sampler_sLightMap0, s1), uintBitsToFloat(r1.xyz), uintBitsToFloat(r2.y))).xyzw);',
      );
      expectLine(
        g,
        'r0.xyzw = floatBitsToUint((textureGrad(sampler2DArray(Sampler_sLightMap0, s1), uintBitsToFloat(r1.xyz), uintBitsToFloat(r2.xy), uintBitsToFloat(r3.xy))).xyzw);',
      );
      expect(g.engineNeeds, contains('2D array textures (sampler2DArray)'));
    });
    test('a cube map', () {
      final g = tex(
        (a) => a.ins(DxOp.sample, [A.r(0), A.rs(1), A.t(5), A.s(0)]),
      );
      expectLine(
        g,
        'r0.xyzw = floatBitsToUint((texture(samplerCube(T5, s0), uintBitsToFloat(r1.xyz))).xyzw);',
      );
      expect(g.textures.single.type, 'textureCube');
    });
    test('sample_c and sample_c_lz compare in every lane', () {
      final g = tex((a) {
        a.ins(DxOp.sampleCLz, [
          A.r(0, 'x'),
          A.rs(1),
          A.t(3, 'xxxx'),
          A.s(2),
          A.sel1(DxReg.temp, [1], 'w'),
        ]);
        a.ins(DxOp.sampleC, [
          A.r(0, 'y'),
          A.rs(1),
          A.t(0, 'xxxx'),
          A.s(2),
          A.sel1(DxReg.temp, [1], 'z'),
        ]);
      });
      expectLine(
        g,
        'r0.x = floatBitsToUint((vec4(textureGrad(sampler2DArrayShadow(Sampler_sEVSMShadow0, s2), vec4(uintBitsToFloat(r1.xyz), uintBitsToFloat(r1.w)), vec2(0.0), vec2(0.0)))).x);',
      );
      expectLine(
        g,
        'r0.y = floatBitsToUint((vec4(texture(sampler2DShadow(Sampler_sPostInput0, s2), vec3(uintBitsToFloat(r1.xy), uintBitsToFloat(r1.z))))).x);',
      );
      expect(g.samplers.single.toJson(), {
        'name': 's2',
        'slot': 2,
        'comparison': true,
      });
    });
    test('gather4 with the sampler component, an offset and a programmable offset', () {
      final g = tex((a) {
        a.ins(DxOp.gather4, [
          A.r(0),
          A.rs(1),
          A.t(0),
          A.sel1(DxReg.sampler, [0], 'y'),
        ]);
        a.ins(DxOp.gather4, [
          A.r(0),
          A.rs(1),
          A.t(1),
          A.sel1(DxReg.sampler, [1], 'x'),
        ], ext: off(1, -1));
        a.ins(DxOp.gather4Po, [
          A.r(0),
          A.rs(1),
          A.rs(2),
          A.t(0),
          A.sel1(DxReg.sampler, [0], 'w'),
        ]);
        a.ins(DxOp.gather4C, [
          A.r(0),
          A.rs(1),
          A.t(3),
          A.sel1(DxReg.sampler, [2], 'x'),
          A.sel1(DxReg.temp, [2], 'z'),
        ]);
      });
      expectLine(
        g,
        'r0.xyzw = floatBitsToUint((textureGather(sampler2D(Sampler_sPostInput0, s0), uintBitsToFloat(r1.xy), 1)).xyzw);',
      );
      expectLine(
        g,
        'r0.xyzw = floatBitsToUint((textureGatherOffset(sampler2DArray(Sampler_sLightMap0, s1), uintBitsToFloat(r1.xyz), ivec2(1, -1), 0)).xyzw);',
      );
      expectLine(
        g,
        'r0.xyzw = floatBitsToUint((textureGatherOffset(sampler2D(Sampler_sPostInput0, s0), uintBitsToFloat(r1.xy), ivec2(r2.xy), 3)).xyzw);',
      );
      expectLine(
        g,
        'r0.xyzw = floatBitsToUint((textureGather(sampler2DArrayShadow(Sampler_sEVSMShadow0, s2), uintBitsToFloat(r1.xyz), uintBitsToFloat(r2.z))).xyzw);',
      );
    });
  });

  group('loads and queries', () {
    test('ld takes its mip from the lane after the address', () {
      final g = tex((a) {
        a.ins(DxOp.ld, [A.r(0, 'x'), A.rs(1), A.t(0, 'wxyz')]);
        a.ins(DxOp.ld, [A.r(0, 'y'), A.rs(1), A.t(2, 'yyyy')], ext: off(1, 0));
        a.ins(DxOp.ld, [A.r(0, 'z'), A.rs(1), A.t(4)]);
      });
      expectLine(
        g,
        'r0.x = floatBitsToUint((texelFetch(Sampler_sPostInput0, ivec2(r1.xy), int(r1.z))).w);',
      );
      expectLine(
        g,
        'r0.y = (texelFetchOffset(Sampler_sLightGrid, ivec3(r1.xyz), int(r1.w), ivec3(1, 0, 0))).y;',
      );
      expectLine(g, 'r0.z = floatBitsToUint((texelFetch(T4, int(r1.x))).z);');
      expect(
        g.engineNeeds,
        containsAll([
          '3D textures (sampler3D)',
          'integer textures',
          'buffer textures (samplerBuffer)',
        ]),
      );
      expect(g.textures.firstWhere((t) => t.slot == 2).type, 'utexture3D');
    });
    test('ld_ms reads one sample', () {
      final g = translateAndCompile(
        pixelShader(
          (a) => a.ins(DxOp.ldMs, [
            A.r(0),
            A.rs(1),
            A.t(0),
            A.sel1(DxReg.temp, [2], 'x'),
          ]),
          decl: (a) => a.dclResource(0, DxDim.tex2dms),
        ),
      );
      expectLine(
        g,
        'r0.xyzw = floatBitsToUint((texelFetch(Sampler_sPostInput0, ivec2(r1.xy), int(r2.x))).xyzw);',
      );
      expect(g.textures.single.type, 'texture2DMS');
    });
    test('resinfo in float, reciprocal and uint forms', () {
      final g = tex((a) {
        a.ins(DxOp.resinfo, [A.r(0, 'xy'), A.l1(0), A.t(0)]);
        a.ins(DxOp.resinfo, [
          A.r(0, 'xyz'),
          A.sel1(DxReg.temp, [1], 'x'),
          A.t(1),
        ], ctrl: 1);
        a.ins(DxOp.resinfo, [A.r(0, 'w'), A.l1(0), A.t(0, 'wwww')], ctrl: 2);
      });
      expectLine(
        g,
        'uvec3 tz = (0x00000000u < tl) ? uvec3(uvec2(textureSize(Sampler_sPostInput0, int(min(0x00000000u, uint(textureQueryLevels(Sampler_sPostInput0)) - 1u)))), 0u) : uvec3(0u);',
      );
      expectLine(g, 'r0.xy = floatBitsToUint((vec4(vec3(tz), float(tl))).xy);');
      expectLine(
        g,
        'r0.xyz = floatBitsToUint((vec4(mix(vec3(0.0), vec3(1.0) / vec3(tz), bvec3(true, true, true)), float(tl))).xyz);',
      );
      expectLine(g, 'r0.w = (uvec4(tz, tl)).w;');
    });
    test(
      'lod (Vulkan only: impellerc aborts on it for Metal), bufinfo, sampleinfo',
      () {
        final lod = translateAndCompile(
          pixelShader(
            (a) => a.ins(DxOp.lod, [A.r(0, 'xy'), A.rs(1), A.t(0), A.s(0)]),
            decl: (a) => a
              ..dclSampler(0)
              ..dclResource(0, DxDim.tex2d),
          ),
          targets: const ['--vulkan'],
        );
        expectLine(
          lod,
          'r0.xy = floatBitsToUint((vec4(textureQueryLod(sampler2D(Sampler_sPostInput0, s0), uintBitsToFloat(r1.xy)), 0.0, 0.0)).xy);',
        );
        final g = tex(
          (a) => a.ins(DxOp.bufinfo, [A.r(0, 'x'), A.t(4, 'xxxx')]),
        );
        expectLine(g, 'r0.x = (uvec4(uint(textureSize(T4)))).x;');
        final ms = translateAndCompile(
          pixelShader(
            (a) => a.ins(DxOp.sampleInfo, [A.r(0, 'x'), A.t(0, 'xxxx')]),
            decl: (a) => a.dclResource(0, DxDim.tex2dms),
          ),
        );
        expectLine(
          ms,
          'r0.x = (uvec4(uint(textureSamples(Sampler_sPostInput0)))).x;',
        );
      },
    );
  });

  group('compute: buffers, shared memory, images, atomics, barriers', () {
    GlslShader cs(void Function(Asm a) body) {
      final a = Asm(DxStage.compute)
        ..ins(DxOp.dclUavRaw, [A.u(0)])
        ..ins(DxOp.dclUavStructured, [
          A.u(1),
          [16],
        ])
        ..ins(DxOp.dclResourceRaw, [A.t(0)])
        ..ins(DxOp.dclUavTyped, [
          A.u(2),
          [0x5555],
        ], ctrl: DxDim.tex2d)
        ..ins(DxOp.dclTgsmRaw, [
          A.g(0),
          [256],
        ])
        ..ins(DxOp.dclTgsmStructured, [
          A.g(1),
          [8, 16],
        ])
        ..ins(DxOp.dclInput, [A.dst(DxReg.threadId, [], 'xyz')])
        ..ins(DxOp.dclThreadGroup, [
          [8, 8, 1],
        ])
        ..dclTemps(4);
      body(a);
      a.ins(DxOp.ret, []);
      return translateAndCompile(a);
    }

    test('thread ids and raw loads and stores', () {
      final g = cs((a) {
        a.ins(DxOp.mov, [A.r(0), A.src(DxReg.threadId, [], 'xyzz')]);
        a.ins(DxOp.ldRaw, [
          A.r(1, 'xy'),
          A.sel1(DxReg.temp, [0], 'x'),
          A.t(0, 'zwxx'),
        ]);
        a.ins(DxOp.storeRaw, [
          A.u(0, 'xy'),
          A.sel1(DxReg.temp, [0], 'y'),
          A.rs(1),
        ]);
        a.ins(DxOp.storeRaw, [
          A.g(0, 'x'),
          A.sel1(DxReg.temp, [0], 'x'),
          A.rs(1),
        ]);
      });
      expect(
        g.source,
        contains(
          'layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;',
        ),
      );
      expectLine(g, 'r0.xyzw = uvec4(gl_GlobalInvocationID, 0u).xyzz;');
      expectLine(g, 'uint ta = (r0.x >> 2u);');
      expectLine(g, 'r1.xy = uvec2(t0_buf.d[ta + 2u], t0_buf.d[ta + 3u]);');
      expectLine(g, 'u0.d[ta + 1u] = tv.y;');
      expectLine(g, 'g0[ta + 0u] = tv;');
      expect(
        g.engineNeeds,
        containsAll([
          'compute shaders',
          'storage buffers (raw and structured)',
          'storage images (typed UAVs)',
        ]),
      );
    });
    test('structured loads and stores', () {
      final g = cs((a) {
        a.ins(DxOp.ldStructured, [
          A.r(1, 'x'),
          A.sel1(DxReg.temp, [0], 'x'),
          A.l1(4),
          A.src(DxReg.tgsm, [1], 'yyyy'),
        ]);
        a.ins(DxOp.storeStructured, [
          A.u(1, 'xyzw'),
          A.sel1(DxReg.temp, [0], 'y'),
          A.l1(0),
          A.rs(2),
        ]);
      });
      expectLine(g, 'uint ta = ((r0.x * 8u + 0x00000004u) >> 2u);');
      expectLine(g, 'r1.x = g1[ta + 1u];');
      expectLine(g, 'uint ta = ((r0.y * 16u + 0x00000000u) >> 2u);');
      expectLine(g, 'u1.d[ta + 3u] = tv.w;');
    });
    test('typed UAVs', () {
      final g = cs((a) {
        a.ins(DxOp.ldUavTyped, [
          A.r(1),
          A.rs(0),
          A.src(DxReg.uav, [2], 'xyzw'),
        ]);
        a.ins(DxOp.storeUavTyped, [A.u(2), A.rs(0), A.rs(1)]);
      });
      expect(g.source, contains('layout(rgba32f) uniform image2D u2;'));
      expectLine(
        g,
        'r1.xyzw = floatBitsToUint((imageLoad(u2, ivec2(r0.xy))).xyzw);',
      );
      expectLine(g, 'imageStore(u2, ivec2(r0.xy), uintBitsToFloat(r1.xyzw));');
    });
    test('atomics and barriers', () {
      final g = cs((a) {
        a.ins(DxOp.atomicIadd, [
          A.u(0, 'x'),
          A.sel1(DxReg.temp, [0], 'x'),
          A.sel1(DxReg.temp, [1], 'x'),
        ]);
        a.ins(DxOp.immAtomicIadd, [
          A.r(2, 'x'),
          A.g(0, 'x'),
          A.sel1(DxReg.temp, [0], 'x'),
          A.l1(1),
        ]);
        a.ins(DxOp.immAtomicExch, [A.r(2, 'y'), A.u(1, 'x'), A.rs(0), A.l1(7)]);
        a.ins(DxOp.sync, [], ctrl: 3);
        a.ins(DxOp.sync, [], ctrl: 8);
      });
      expectLine(g, 'atomicAdd(u0.d[(r0.x >> 2u)], r1.x);');
      expectLine(g, 'r2.x = atomicAdd(g0[(r0.x >> 2u)], 0x00000001u);');
      expectLine(
        g,
        'r2.y = atomicExchange(u1.d[((r0.x * 16u + r0.y) >> 2u)], 0x00000007u);',
      );
      expect(
        bodyLines(g).join('\n'),
        contains('memoryBarrierShared();\nbarrier();\nmemoryBarrier();'),
      );
    });
  });
}
