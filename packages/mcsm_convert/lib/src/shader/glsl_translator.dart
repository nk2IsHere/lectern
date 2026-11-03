import 'dart:typed_data';

import 'package:telltale/telltale.dart';

import 'dxbc_container.dart';
import 'dxbc_opcodes.dart';
import 'dxbc_program.dart';
import 'glsl_alu.dart';
import 'glsl_context.dart';
import 'glsl_memory.dart';

/// impellerc's cap on a shader's uniform data in bytes (S2d spec, R4).
const impellercUniformLimit = 6208;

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

/// A combined sampler: texture slot, sampler slot (−1 for loads only).
class GlslSampler {
  const GlslSampler(
    this.name,
    this.type,
    this.parameter,
    this.texture,
    this.sampler,
  );
  final String name, type;
  final int? parameter;
  final int texture, sampler;
  Map<String, Object?> toJson() => {
    'name': name,
    'type': type,
    'parameter': parameter,
    'texture': texture,
    'sampler': sampler,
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
    this.samplers,
    this.engineNeeds,
  );
  final DxStage stage;
  final String source;
  final List<GlslBlock> blocks;
  final List<GlslSampler> samplers;
  final vertexInputs = <GlslVertexInput>[];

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

/// Translates one SM 5.0 vertex, pixel or compute shader to GLSL 4.60 for
/// impellerc, instruction for instruction (formats/s2/shaders.md
/// "Translating DXBC"). [bindings] is the blob's binding table, which names
/// its constant buffers and textures.
GlslShader translateDxbc(Uint8List dxbc, List<FxBinding> bindings) =>
    GlslTranslator(DxProgram.decode(dxbc), bindings).translate();

class GlslTranslator extends GlslEmitter with GlslAlu, GlslMemory {
  GlslTranslator(super.program, super.bindings);

  int temps = 0;
  final indexable = <int, int>{};
  final inputInterp = <int, int>{};
  final inputSv = <int, int>{};
  final outputs = <int>{};
  final vertexInputs = <GlslVertexInput>[];
  var threadGroup = const [1, 1, 1];
  var earlyDepth = false;

  GlslShader translate() {
    final stage = program.stage;
    if (stage != DxStage.vertex &&
        stage != DxStage.pixel &&
        stage != DxStage.compute) {
      throw DxbcError('$stage shaders are not supported');
    }
    for (final ins in program.instructions) {
      if (!_declare(ins) && !alu(ins) && !memory(ins)) {
        throw DxbcError('unsupported instruction ${dxOpName(ins.op)}');
      }
    }
    if (stage == DxStage.compute) needs.add('compute shaders');
    return _assemble();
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
        if (o[0].type == DxReg.input) {
          inputInterp.putIfAbsent(o[0].reg, () => 0);
        }
        if (ins.extra.isNotEmpty) inputSv[o[0].reg] = ins.extra[0];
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
    6 => 'uvec4(uint(gl_VertexIndex))',
    7 => 'uvec4(uint(gl_PrimitiveID))',
    8 => 'uvec4(uint(gl_InstanceIndex))',
    9 => 'uvec4(gl_FrontFacing ? 0xffffffffu : 0u)',
    10 => 'uvec4(uint(gl_SampleID))',
    _ => throw DxbcError('system value $sv not supported as an input'),
  };

  GlslShader _assemble() {
    final c = program.container;
    final stage = program.stage;
    final head = StringBuffer()
      ..writeln('#version 460 core')
      ..writeln(
        '// Translated from DXBC by mcsm_convert (formats/s2/shaders.md).',
      )
      ..writeln('#ifdef IMPELLER_TARGET_OPENGLES')
      ..writeln('// GLES lacks derivative control and these queries; impellerc')
      ..writeln('// bundles always carry it, but S2 needs Metal or Vulkan.')
      ..writeln('#define dFdxCoarse dFdx')
      ..writeln('#define dFdyCoarse dFdy')
      ..writeln('#define dFdxFine dFdx')
      ..writeln('#define dFdyFine dFdy')
      ..writeln('#define textureQueryLevels(s) 1')
      ..writeln('#define textureSamples(s) 1')
      ..writeln('#endif')
      ..writeln('precision highp float;')
      ..writeln('precision highp int;');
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
    final samplers = <GlslSampler>[];
    final pairs = combined.entries.toList()
      ..sort((a, b) => a.value.compareTo(b.value));
    for (final MapEntry(key: (t, s, shadow), value: name) in pairs) {
      final type = samplerType(t, shadow);
      samplers.add(
        GlslSampler(
          name,
          type,
          bindingFor(t, constantBuffer: false)?.parameter,
          t,
          s,
        ),
      );
      head.writeln('uniform $type $name;');
    }
    for (final MapEntry(key: slot, value: stride) in srvBuffers.entries) {
      head.writeln(
        'layout(std430) readonly buffer RawT$slot { uint d[]; } t${slot}_buf; // stride $stride',
      );
    }
    for (final MapEntry(key: slot, value: stride) in uavBuffers.entries) {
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
    final load = StringBuffer(), store = StringBuffer();
    _interface(c, head, load, store);
    final prelude = this.prelude.text();
    final out = StringBuffer()
      ..write(head)
      ..write(prelude)
      ..writeln('void shaderMain() {');
    for (var k = 0; k < temps; k++) {
      out.writeln('  precise uvec4 r$k = uvec4(0u);');
    }
    for (final MapEntry(key: x, value: n) in indexable.entries) {
      out.writeln('  precise uvec4 x$x[$n];');
    }
    out
      ..write(body)
      ..writeln('}')
      ..writeln('void main() {')
      ..write(load)
      ..writeln('  shaderMain();')
      ..write(store)
      ..writeln('}');
    if (uniformBytes(blocks) > impellercUniformLimit) {
      needs.add('uniform data over $impellercUniformLimit bytes');
    }
    return GlslShader(stage, out.toString(), blocks, samplers, needs)
      ..vertexInputs.addAll(vertexInputs);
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
      head.writeln('uvec4 v$r;');
      final sv = inputSv[r];
      if (sv != null && sv != 0) {
        load.writeln('  v$r = ${_svInput(sv)};');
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
        load.writeln('  v$r = ${_toBits(pad, t)};');
      } else {
        var q = _interp[inputInterp[r]] ?? '';
        if (GlslAlu.isIntegerType(t)) q = 'flat ';
        head.writeln(
          'layout(location = $r) ${q}in ${_vec(t)} psi$r; // ${el.join(' ')}',
        );
        load.writeln('  v$r = ${_toBits('psi$r', t)};');
      }
    }
    final outRegs = outputs.toList()..sort();
    var clip = 0;
    for (final r in outRegs) {
      head.writeln('uvec4 o$r = uvec4(0u);');
      final el = c.outputs.where((e) => e.register == r).toList();
      final sv = el.isEmpty ? 0 : el.first.systemValue;
      final t = el.isEmpty ? DxComponentType.float : el.first.componentType;
      if (stage == DxStage.vertex && sv == 1) {
        store.writeln('  gl_Position = uintBitsToFloat(o$r);');
      } else if (stage == DxStage.vertex && sv == 2) {
        needs.add('clip distances');
        for (final l in maskLanes(el.first.mask)) {
          store.writeln(
            '  gl_ClipDistance[${clip++}] = uintBitsToFloat(o$r.${'xyzw'[l]});',
          );
        }
      } else if (stage == DxStage.vertex) {
        final q = GlslAlu.isIntegerType(t) ? 'flat ' : '';
        head.writeln(
          'layout(location = $r) ${q}out ${_vec(t)} vso$r; // ${el.join(' ')}',
        );
        store.writeln('  vso$r = ${_fromBits('o$r', t)};');
      } else {
        head.writeln(
          'layout(location = $r) out ${_vec(t)} pso$r; // ${el.join(' ')}',
        );
        store.writeln('  pso$r = ${_fromBits('o$r', t)};');
        if (GlslAlu.isIntegerType(t)) needs.add('integer render targets');
      }
    }
  }
}
