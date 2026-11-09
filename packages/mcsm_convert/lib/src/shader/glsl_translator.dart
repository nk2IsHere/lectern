import 'dart:typed_data';

import 'package:telltale/telltale.dart';

import 'dxbc_container.dart';
import 'dxbc_opcodes.dart';
import 'dxbc_program.dart';
import 'glsl_alu.dart';
import 'glsl_context.dart';
import 'glsl_memory.dart';
import 'glsl_prelude.dart';

/// The patched engine impellerc's cap on one uniform block in bytes,
/// Vulkan's minimum maxUniformBufferRange (areas/s2.md "The look").
const impellercUniformLimit = 16384;

/// The varying a depth-clamped vertex stage ([GlslTranslator.clampDepth])
/// writes its unclamped depth to, and its location, past any stage's own
/// outputs; [depthClampPixelShader] reads it.
const depthClampVarying = 'mcsmDepth', depthClampLocation = 15;

/// The pixel stage of a depth-clamped vertex stage's depth-only draws:
/// Direct3D's depth clamp per pixel, the interpolated depth (screen-linear,
/// as the rasteriser interpolates it) clamped to [0, 1].
const depthClampPixelShader =
    '''#version 460 core
// Direct3D's depth clamp per pixel for depth-only draws: the vertex stage
// keeps its triangles from being clipped, this clamps each pixel's depth.
layout(location = $depthClampLocation) noperspective in float $depthClampVarying;
void main() { gl_FragDepth = clamp($depthClampVarying, 0.0, 1.0); }
''';

/// A uniform block: a constant buffer as `uvec4 data[rows]`, named by its
/// parameter.
class GlslBlock {
  const GlslBlock(this.name, this.parameter, this.slot, this.rows);
  final String name;
  final int? parameter;
  final int slot, rows;
  Map<String, Object?> toJson() => {
    'name': name,
    'parameter': parameter,
    'slot': slot,
    'rows': rows,
  };
}

/// A texture object: its GLSL name and type, parameter and `t#` register.
class GlslTexture {
  const GlslTexture(this.name, this.type, this.parameter, this.slot);
  final String name, type;
  final int? parameter;
  final int slot;
  Map<String, Object?> toJson() => {
    'name': name,
    'type': type,
    'parameter': parameter,
    'slot': slot,
  };
}

/// A sampler object `s<slot>`, mirroring D3D's sampler register.
class GlslSamplerState {
  const GlslSamplerState(this.slot, this.comparison);
  final int slot;
  final bool comparison;
  String get name => 's$slot';
  Map<String, Object?> toJson() => {
    'name': name,
    'slot': slot,
    'comparison': comparison,
  };
}

/// A vertex attribute: its GLSL location, DXBC register and semantic.
class GlslVertexInput {
  const GlslVertexInput(
    this.location,
    this.register,
    this.semantic,
    this.index,
    this.type,
  );
  final int location, register;
  final String semantic;
  final int index;
  final String type;
  Map<String, Object?> toJson() => {
    'location': location,
    'register': register,
    'semantic': semantic,
    'index': index,
    'type': type,
  };
}

/// A translated shader and what it binds.
class GlslShader {
  GlslShader(
    this.stage,
    this.source,
    this.blocks,
    this.textures,
    this.samplers,
    this.engineNeeds,
  );
  final DxStage stage;
  final String source;
  final List<GlslBlock> blocks;
  final List<GlslTexture> textures;
  final List<GlslSamplerState> samplers;
  final vertexInputs = <GlslVertexInput>[];

  /// Storage resources by GLSL name: raw or structured buffers (`RawT#`,
  /// `RawU#`: `buffer`) and typed UAVs (`u#`: their image type, such as
  /// `image2DArray` or `uimageBuffer`), which a frame binds as Direct3D
  /// bound the views.
  final storage = <String, String>{};

  /// What the shader needs that today's Flutter GPU and impellerc lack.
  final Set<String> engineNeeds;

  int get uniformBytes => blocks.fold(0, (s, b) => s + 16 * b.rows);

  /// impellerc's input type for this stage.
  String get inputType => switch (stage) {
    DxStage.vertex => 'vert',
    DxStage.pixel => 'frag',
    DxStage.compute => 'comp',
    _ => throw DxbcError('no GLSL stage for $stage'),
  };
}

/// A translation in pieces, so two stages can be fused (glsl_geometry.dart).
class GlslParts {
  GlslParts({
    required this.resources,
    required this.interface,
    required this.load,
    required this.store,
    required this.function,
    required this.shader,
  });

  /// Uniform blocks, samplers, buffers, images, shared memory, constants.
  final String resources;

  /// Inputs, outputs and their `uvec4` shadows.
  final String interface;
  final String load, store;

  /// The body as `void <mainName>() { … }`.
  final String function;

  /// The metadata (blocks, samplers, needs); its source is the whole shader.
  final GlslShader shader;
}

/// The lines every translation starts with. With [floatControls], Vulkan
/// gets SPIR-V's SignedZeroInfNanPreserve for 32-bit floats, as DXVK asks
/// [LOCAL DXVK shader dumps]. Off by default: on the oracle's frames it
/// changes no pixel and no time (formats/s2/shaders.md "Backend settings"),
/// and the NaN-aware helpers already test bits where D3D's rules need it.
String glslPrologue({bool floatControls = false}) =>
    '''#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
${floatControls ? _floatControlsExt : ''}// Translated from DXBC by mcsm_convert (formats/s2/shaders.md).
#ifdef IMPELLER_TARGET_OPENGLES
// GLES lacks derivative control and these queries; impellerc
// bundles always carry it, but S2 needs Metal or Vulkan.
#define dFdxCoarse dFdx
#define dFdyCoarse dFdy
#define dFdxFine dFdx
#define dFdyFine dFdy
#define textureQueryLevels(s) 1
#define textureSamples(s) 1
#endif
precision highp float;
precision highp int;
''';

const _floatControlsExt = '''#ifdef IMPELLER_TARGET_VULKAN
#extension GL_EXT_spirv_intrinsics : require
#endif
''';

const _floatControlsMode = '''#ifdef IMPELLER_TARGET_VULKAN
spirv_execution_mode(extensions = ["SPV_KHR_float_controls"], capabilities = [4466], 4461, 32);
#endif
''';

/// The execution-mode declaration [glslPrologue]'s extension enables.
String glslFloatControls({bool floatControls = false}) =>
    floatControls ? _floatControlsMode : '';

/// Translates one SM 5.0 vertex, pixel or compute shader to GLSL 4.60 for
/// impellerc, instruction for instruction (formats/s2/shaders.md
/// "Translating DXBC"). [bindings] is the blob's binding table, which names
/// its constant buffers and textures.
GlslShader translateDxbc(
  Uint8List dxbc,
  List<FxBinding> bindings, {
  bool floatControls = false,
  bool clampDepth = false,
  bool exact = true,
}) => GlslTranslator(
  DxProgram.decode(dxbc),
  bindings,
  floatControls: floatControls,
  clampDepth: clampDepth,
  exact: exact,
).translate();

class GlslTranslator extends GlslEmitter with GlslAlu, GlslMemory {
  GlslTranslator(
    super.program,
    super.bindings, {
    this.floatControls = false,
    this.clampDepth = false,
    this.exact = true,
  }) {
    prelude = GlslPrelude(exact: exact);
  }

  /// The exact form: `precise` temporaries, so nothing is contracted or
  /// reassociated past the shader's own order, and D3D's NaN rules for
  /// min, max and saturate. Without it the temporaries are plain and the
  /// helpers GLSL's own: impellerc's MSL then calls no `optnone` helper per
  /// multiply and add, which costs Metal most of a shader's time, at a level
  /// or so on some pixels (formats/s2/shaders.md "Backend settings"). The
  /// oracle comparisons keep the exact form.
  final bool exact;

  /// Whether Vulkan keeps IEEE NaN, infinity and −0 ([glslPrologue]).
  final bool floatControls;

  /// A vertex stage whose draws Direct3D rasterises with depth clamp on
  /// (the key light's cascade shadow maps): the engine has no depth clamp,
  /// so the position's depth is clamped to [0, w] per vertex, which keeps
  /// the triangles from being clipped, and the unclamped depth goes to
  /// [depthClampVarying] for [depthClampPixelShader] to clamp per pixel. A
  /// per-vertex clamp alone moves a whole triangle that crosses the far
  /// plane nearer the light (formats/s2/lighting.md "The key light's
  /// cascades").
  final bool clampDepth;

  int temps = 0;
  final indexable = <int, int>{};
  final inputInterp = <int, int>{};
  final inputSv = <int, int>{};
  final outputs = <int>{};
  final vertexInputs = <GlslVertexInput>[];
  var threadGroup = const [1, 1, 1];
  var earlyDepth = false;

  /// Geometry stages translate only to be fused with their vertex stage.
  bool allowGeometry = false;
  int maxVertices = 0;

  GlslShader translate() => translateParts().shader;

  GlslParts translateParts() {
    final stage = program.stage;
    final ok =
        stage == DxStage.vertex ||
        stage == DxStage.pixel ||
        stage == DxStage.compute ||
        (allowGeometry && stage == DxStage.geometry);
    if (!ok) throw DxbcError('$stage shaders are not supported alone');
    for (final ins in program.instructions) {
      if (!_declare(ins) && !_geometry(ins) && !alu(ins) && !memory(ins)) {
        throw DxbcError('unsupported instruction ${dxOpName(ins.op)}');
      }
    }
    if (stage == DxStage.compute) needs.add('compute shaders');
    return _assemble();
  }

  /// A geometry stage's declarations and its emits: each emit hands the
  /// output registers to `dxEmit()`, which the fused shader defines.
  bool _geometry(DxInstruction ins) {
    switch (ins.op) {
      case DxOp.dclMaxout:
        maxVertices = ins.extra.first;
      case DxOp.dclInputprimitive || DxOp.dclOutputtopology || DxOp.dclStream:
        break;
      case DxOp.emit || DxOp.emitStream:
        emit('dxEmit();');
      case DxOp.cut || DxOp.cutStream:
        emit('dxCut();');
      case DxOp.emitthencut || DxOp.emitthencutStream:
        emit('dxEmit();');
        emit('dxCut();');
      default:
        return false;
    }
    return true;
  }

  /// Records a declaration; false for anything else.
  bool _declare(DxInstruction ins) {
    final o = ins.operands;
    switch (ins.op) {
      case DxOp.dclGlobalFlags:
        earlyDepth = ins.control & 4 != 0;
      case DxOp.dclTemps:
        temps = ins.extra[0];
      case DxOp.dclIndexableTemp:
        indexable[ins.extra[0]] = ins.extra[1];
      case DxOp.dclConstantbuffer:
        cbRows[o[0].reg] = o[0].indices[1].imm;
      case DxOp.dclSampler:
        if (ins.control & 0xf == 1) comparisonSamplers.add(o[0].reg);
      case DxOp.dclResource:
        final dim = ins.control & 0x1f;
        textures[o[0].reg] = (dim, ins.extra[0]);
        noteDim(dim);
      case DxOp.dclResourceRaw:
        srvBuffers[o[0].reg] = 0;
        needs.add('storage buffers (raw and structured)');
      case DxOp.dclResourceStructured:
        srvBuffers[o[0].reg] = ins.extra[0];
        needs.add('storage buffers (raw and structured)');
      case DxOp.dclUavRaw:
        uavBuffers[o[0].reg] = 0;
        needs.add('storage buffers (raw and structured)');
      case DxOp.dclUavStructured:
        uavBuffers[o[0].reg] = ins.extra[0];
        needs.add('storage buffers (raw and structured)');
      case DxOp.dclUavTyped:
        uavTyped[o[0].reg] = (ins.control & 0x1f, ins.extra[0]);
        needs.add('storage images (typed UAVs)');
      case DxOp.dclTgsmRaw:
        tgsm[o[0].reg] = (ins.extra[0] ~/ 4, 0);
      case DxOp.dclTgsmStructured:
        tgsm[o[0].reg] = (ins.extra[0] * ins.extra[1] ~/ 4, ins.extra[0]);
      case DxOp.dclThreadGroup:
        threadGroup = ins.extra;
      case DxOp.dclInput || DxOp.dclInputSgv || DxOp.dclInputSiv:
        // A geometry stage declares v[vertices][register].
        final r = o[0].indices.length > 1 ? o[0].indices[1].imm : o[0].reg;
        if (o[0].type == DxReg.input) inputInterp.putIfAbsent(r, () => 0);
        if (ins.extra.isNotEmpty) inputSv[r] = ins.extra[0];
      case DxOp.dclInputPs || DxOp.dclInputPsSgv || DxOp.dclInputPsSiv:
        inputInterp[o[0].reg] = ins.control & 0xf;
        if (ins.extra.isNotEmpty) inputSv[o[0].reg] = ins.extra[0];
      case DxOp.dclOutput || DxOp.dclOutputSgv || DxOp.dclOutputSiv:
        if (o[0].type == DxReg.output) outputs.add(o[0].reg);
      case DxOp.dclIndexRange:
        throw DxbcError('indexed input/output ranges are not supported');
      default:
        return false;
    }
    return true;
  }

  static const _interp = {
    1: 'flat ',
    3: 'centroid ',
    4: 'noperspective ',
    5: 'noperspective centroid ',
    6: 'sample ',
    7: 'noperspective sample ',
  };

  String _vec(DxComponentType t) => switch (t) {
    DxComponentType.uint => 'uvec4',
    DxComponentType.sint => 'ivec4',
    _ => 'vec4',
  };

  String _toBits(String code, DxComponentType t) => switch (t) {
    DxComponentType.uint => code,
    DxComponentType.sint => 'uvec4($code)',
    _ => 'floatBitsToUint($code)',
  };

  String _fromBits(String code, DxComponentType t) => switch (t) {
    DxComponentType.uint => code,
    DxComponentType.sint => 'ivec4($code)',
    _ => 'uintBitsToFloat($code)',
  };

  /// The builtin a system-value input reads, as `uvec4`.
  String _svInput(int sv) => switch (sv) {
    1 => 'floatBitsToUint(vec4(gl_FragCoord.xyz, 1.0 / gl_FragCoord.w))',
    // D3D's ids leave out the draw's base vertex and base instance, which
    // Vulkan's and Metal's include; DXVK subtracts them [LOCAL DXVK shader dumps].
    6 => 'uvec4(uint(gl_VertexIndex - gl_BaseVertex))',
    7 => 'uvec4(uint(gl_PrimitiveID))',
    8 => 'uvec4(uint(gl_InstanceIndex - gl_BaseInstance))',
    9 => 'uvec4(gl_FrontFacing ? 0xffffffffu : 0u)',
    10 => 'uvec4(uint(gl_SampleID))',
    _ => throw DxbcError('system value $sv not supported as an input'),
  };

  GlslParts _assemble() {
    final c = program.container;
    final stage = program.stage;
    final head = StringBuffer();
    if (stage == DxStage.compute) {
      head.writeln(
        'layout(local_size_x = ${threadGroup[0]}, local_size_y = ${threadGroup[1]}, '
        'local_size_z = ${threadGroup[2]}) in;',
      );
    }
    if (earlyDepth && stage == DxStage.pixel) {
      head.writeln('layout(early_fragment_tests) in;');
    }
    final blocks = <GlslBlock>[];
    for (final MapEntry(key: slot, value: rows)
        in (cbRows.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))) {
      final b = bindingFor(slot, constantBuffer: true);
      final name = parameterName(slot, constantBuffer: true);
      blocks.add(GlslBlock(name, b?.parameter, slot, rows));
      head.writeln('uniform $name { uvec4 data[$rows]; } ${cbInstance(slot)};');
    }
    final texs = <GlslTexture>[];
    for (final t in usedTextures.toList()..sort()) {
      final name = parameterName(t, constantBuffer: false);
      final type = textureType(t);
      texs.add(
        GlslTexture(
          name,
          type,
          bindingFor(t, constantBuffer: false)?.parameter,
          t,
        ),
      );
      head.writeln('uniform $type $name; // t$t');
    }
    final samplers = <GlslSamplerState>[];
    for (final MapEntry(key: slot, value: cmp)
        in (samplerObjects.entries.toList()
          ..sort((a, b) => a.key.compareTo(b.key)))) {
      samplers.add(GlslSamplerState(slot, cmp));
      head.writeln('uniform sampler${cmp ? 'Shadow' : ''} s$slot;');
    }
    final storage = <String, String>{};
    for (final MapEntry(key: slot, value: stride) in srvBuffers.entries) {
      storage['RawT$slot'] = 'buffer';
      head.writeln(
        'layout(std430) readonly buffer RawT$slot { uint d[]; } t${slot}_buf; // stride $stride',
      );
    }
    for (final MapEntry(key: slot, value: stride) in uavBuffers.entries) {
      storage['RawU$slot'] = 'buffer';
      head.writeln(
        'layout(std430) buffer RawU$slot { uint d[]; } u$slot; // stride $stride',
      );
    }
    for (final MapEntry(key: slot, value: (dim, ret)) in uavTyped.entries) {
      // The view's format is set by the frame that binds it, not the DXBC.
      final fmt = switch (ret & 0xf) {
        3 => 'r32i',
        4 => 'r32ui',
        _ => 'rgba32f',
      };
      storage['u$slot'] = imageType(dim, ret);
      head.writeln('layout($fmt) uniform ${imageType(dim, ret)} u$slot;');
    }
    for (final MapEntry(key: g, value: (words, _)) in tgsm.entries) {
      head.writeln('shared uint g$g[$words];');
    }
    if (program.immediateConstants.isNotEmpty) {
      final v = program.immediateConstants;
      final rows = [
        for (var k = 0; k < v.length; k += 4)
          'uvec4(${[for (var j = 0; j < 4; j++) '0x${v[k + j].toRadixString(16)}u'].join(', ')})',
      ];
      head.writeln(
        'const uvec4 icb[${rows.length}] = uvec4[${rows.length}](${rows.join(', ')});',
      );
    }
    final face = StringBuffer(), load = StringBuffer(), store = StringBuffer();
    _interface(c, face, load, store);
    final fn = StringBuffer()..writeln('void $mainName() {');
    for (var k = 0; k < temps; k++) {
      fn.writeln('  ${exact ? 'precise ' : ''}uvec4 r$k = uvec4(0u);');
    }
    for (final MapEntry(key: x, value: n) in indexable.entries) {
      fn.writeln('  ${exact ? 'precise ' : ''}uvec4 x$x[$n];');
    }
    fn
      ..write(body)
      ..writeln('}');
    if (blocks.any((b) => 16 * b.rows > impellercUniformLimit)) {
      needs.add('a uniform block over $impellercUniformLimit bytes');
    }
    final source = StringBuffer()
      ..write(glslPrologue(floatControls: floatControls))
      ..write(glslFloatControls(floatControls: floatControls))
      ..write(head)
      ..write(face)
      ..write(prelude.text())
      ..write(fn)
      ..writeln('void main() {')
      ..write(load)
      ..writeln('  $mainName();')
      ..write(store)
      ..writeln('}');
    final shader =
        GlslShader(stage, source.toString(), blocks, texs, samplers, needs)
          ..vertexInputs.addAll(vertexInputs)
          ..storage.addAll(storage);
    return GlslParts(
      resources: head.toString(),
      interface: face.toString(),
      load: load.toString(),
      store: store.toString(),
      function: fn.toString(),
      shader: shader,
    );
  }

  static int uniformBytes(List<GlslBlock> b) =>
      b.fold(0, (s, x) => s + 16 * x.rows);

  /// Inputs and outputs: varyings and vertex attributes at their signature
  /// registers, copied into `uvec4` shadows before and after the body.
  void _interface(
    DxbcContainer c,
    StringBuffer head,
    StringBuffer load,
    StringBuffer store,
  ) {
    final stage = program.stage;
    final inRegs = {...inputInterp.keys}.toList()..sort();
    var location = 0;
    for (final r in inRegs) {
      head.writeln('uvec4 $inputPrefix$r;');
      final sv = inputSv[r];
      if (sv != null && sv != 0) {
        load.writeln('  $inputPrefix$r = ${_svInput(sv)};');
        continue;
      }
      final el = c.inputs.where((e) => e.register == r).toList();
      final t = el.isEmpty ? DxComponentType.float : el.first.componentType;
      if (stage == DxStage.vertex) {
        final width = el.fold(0, (m, e) => m | e.mask).bitLength.clamp(1, 4);
        final ty = width == 1
            ? const {'vec4': 'float', 'uvec4': 'uint', 'ivec4': 'int'}[_vec(t)]!
            : _vec(t).replaceFirst('4', '$width');
        // Impeller reflects vertex attributes only at locations 0..n-1, so
        // they are numbered in register order; [vertexInputs] keeps the map.
        vertexInputs.add(
          GlslVertexInput(
            location,
            r,
            el.isEmpty ? '' : el.first.name,
            el.isEmpty ? 0 : el.first.semanticIndex,
            ty,
          ),
        );
        head.writeln(
          'layout(location = ${location++}) in $ty vsi$r; // ${el.join(' ')}',
        );
        final pad = width == 4
            ? 'vsi$r'
            : '${_vec(t)}(vsi$r${', 0' * (4 - width)})';
        load.writeln('  $inputPrefix$r = ${_toBits(pad, t)};');
      } else {
        var q = _interp[inputInterp[r]] ?? '';
        if (GlslAlu.isIntegerType(t)) q = 'flat ';
        head.writeln(
          'layout(location = $r) ${q}in ${_vec(t)} psi$r; // ${el.join(' ')}',
        );
        load.writeln('  $inputPrefix$r = ${_toBits('psi$r', t)};');
      }
    }
    // A geometry stage's outputs are a vertex stage's (glsl_geometry.dart).
    final vertexLike = stage == DxStage.vertex || stage == DxStage.geometry;
    final outRegs = outputs.toList()..sort();
    var clip = 0;
    for (final r in outRegs) {
      head.writeln('uvec4 $outputPrefix$r = uvec4(0u);');
      final el = c.outputs.where((e) => e.register == r).toList();
      final sv = el.isEmpty ? 0 : el.first.systemValue;
      final t = el.isEmpty ? DxComponentType.float : el.first.componentType;
      if (vertexLike && sv == 1) {
        // Positions are invariant, as DXVK declares them [LOCAL DXVK shader
        // dumps]: passes that draw the same mesh with different shaders
        // (depth pre-pass, G-buffer, main) then rasterise the same pixels.
        head.writeln('invariant gl_Position;');
        store.writeln('  gl_Position = uintBitsToFloat($outputPrefix$r);');
        if (clampDepth) {
          head.writeln(
            'layout(location = $depthClampLocation) noperspective out float '
            '$depthClampVarying;',
          );
          store
            ..writeln('  $depthClampVarying = gl_Position.z / gl_Position.w;')
            ..writeln(
              '  gl_Position.z = clamp(gl_Position.z, 0.0, gl_Position.w);',
            );
        }
      } else if (vertexLike && sv == 2) {
        needs.add('clip distances');
        for (final l in maskLanes(el.first.mask)) {
          store.writeln(
            '  gl_ClipDistance[${clip++}] = uintBitsToFloat($outputPrefix$r.${'xyzw'[l]});',
          );
        }
      } else if (vertexLike) {
        final q = GlslAlu.isIntegerType(t) ? 'flat ' : '';
        head.writeln(
          'layout(location = $r) ${q}out ${_vec(t)} vso$r; // ${el.join(' ')}',
        );
        store.writeln('  vso$r = ${_fromBits('$outputPrefix$r', t)};');
      } else {
        head.writeln(
          'layout(location = $r) out ${_vec(t)} pso$r; // ${el.join(' ')}',
        );
        store.writeln('  pso$r = ${_fromBits('$outputPrefix$r', t)};');
        if (GlslAlu.isIntegerType(t)) needs.add('integer render targets');
      }
    }
  }
}
