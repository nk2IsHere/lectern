import 'dart:typed_data';

import '../container/container.dart';
import '../errors.dart';
import '../io/byte_source.dart';

/// The magic and version a `t3fxpack` must carry [EXE2 pack loader]
/// (formats/s2/shaders.md "The packs").
const fxPackMagic = 0x844ff3c8;
const fxPackVersion = 157;

/// Bits 0–51 of a program's 96 feature bits are its effect's static features,
/// bits 52–82 its dynamic ones (formats/s2/shaders.md "Features").
const fxStaticFeatureBits = 52;

/// The stage of a pack shader record's `type` word [LOCAL fxpack_s2.py]:
/// every type-3 blob is an SM 5.0 compute shader, every type-2 one a geometry
/// shader with an `OSG5` signature.
enum FxStage {
  vertex(0),
  pixel(1),
  geometry(2),
  compute(3);

  const FxStage(this.code);
  final int code;

  static FxStage of(int code, String source) => values.firstWhere(
    (s) => s.code == code,
    orElse: () =>
        throw TelltaleFormatError('unknown shader type $code', source: source),
  );
}

/// One shader record: its stage, the 128-bit set of parameter ids it binds,
/// and where its blob lies in the pack.
class FxShader {
  const FxShader(this.stage, this.usage, this.offset, this.size);
  final FxStage stage;

  /// Four 32-bit words; bit `p` set means parameter id `p` is bound.
  final List<int> usage;
  final int offset;
  final int size;

  bool binds(int parameter) =>
      usage[parameter >> 5] >> (parameter & 31) & 1 != 0;
}

/// One pass of a program: the render-state words and the shader indices
/// (−1 for none). A compute program's pass names only [compute].
class FxPass {
  const FxPass({
    required this.state,
    this.stateMask,
    this.vertex = -1,
    this.pixel = -1,
    this.geometry = -1,
    this.compute = -1,
  });
  final List<int> state;
  final List<int>? stateMask;
  final int vertex, pixel, geometry, compute;

  Iterable<int> get shaders =>
      [vertex, pixel, geometry, compute].where((i) => i >= 0);
}

/// The key the exe files a program under: effect, static and dynamic
/// features, the material CRC and the quality level.
class FxProgramKey {
  const FxProgramKey(
    this.effect,
    this.staticFeatures,
    this.dynamicFeatures,
    this.materialCrc,
    this.quality,
  );
  final int effect;

  /// Bits 0–51 (feature ids 0–51).
  final int staticFeatures;

  /// Bits 0–30 for feature ids 52–82.
  final int dynamicFeatures;

  /// The 64-bit CRC, as Dart's signed 64-bit int.
  final int materialCrc;
  final int quality;

  String get crcHex =>
      materialCrc.toUnsigned(64).toRadixString(16).padLeft(16, '0');

  @override
  bool operator ==(Object other) =>
      other is FxProgramKey &&
      other.effect == effect &&
      other.staticFeatures == staticFeatures &&
      other.dynamicFeatures == dynamicFeatures &&
      other.materialCrc == materialCrc &&
      other.quality == quality;

  @override
  int get hashCode => Object.hash(
    effect,
    staticFeatures,
    dynamicFeatures,
    materialCrc,
    quality,
  );
}

/// One program record.
class FxProgram {
  const FxProgram(this.key, this.samplers, this.passes);
  final FxProgramKey key;

  /// Per sampler three raw words, kept as stored (their meaning is untraced).
  final List<List<int>> samplers;
  final List<FxPass> passes;
}

/// One record of a blob's binding table: a parameter id bound to a register.
class FxBinding {
  const FxBinding(this.parameter, this.size, this.slot, this.samplerSlot);
  final int parameter;

  /// The parameter's size in 32-bit scalars for constant buffers, 0 for
  /// textures and buffers.
  final int size;

  /// The register: `cb#` for a constant buffer, `t#` (or `u#`) otherwise.
  final int slot;

  /// The `s#` that samples the texture, or null.
  final int? samplerSlot;

  bool get isConstantBuffer => size != 0;
}

/// A shader blob split into Telltale's binding table and the DXBC container.
class FxShaderBlob {
  const FxShaderBlob(this.bindings, this.vertexInputs, this.dxbc);
  final List<FxBinding> bindings;

  /// For vertex shaders the 64-bit set of vertex inputs the shader reads;
  /// null for other stages.
  final int? vertexInputs;
  final Uint8List dxbc;

  /// Splits [blob]: `u32 n, u32 dxbcSize`, for vertex shaders 8 more bytes,
  /// then n records of 7 bytes `{u8 parameter, u8 0, u16 size, u8 slot,
  /// u8 samplerSlot or 0xff, u8 0}`, then the DXBC container
  /// [LOCAL fxpack_s2.py, dxbc_disasm.py].
  static FxShaderBlob parse(
    Uint8List blob,
    FxStage stage, {
    String source = '?',
  }) {
    final r = ByteReader(blob, source: source);
    final n = r.u32();
    final dxbcSize = r.u32();
    final vertexInputs = stage == FxStage.vertex ? r.u64() : null;
    final bindings = <FxBinding>[];
    for (var k = 0; k < n; k++) {
      final parameter = r.u8();
      r.u8();
      final size = r.u16();
      final slot = r.u8();
      final sampler = r.u8();
      r.u8();
      bindings.add(
        FxBinding(parameter, size, slot, sampler == 0xff ? null : sampler),
      );
    }
    if (r.remaining != dxbcSize ||
        dxbcSize < 4 ||
        String.fromCharCodes(blob, r.position, r.position + 4) != 'DXBC') {
      throw TelltaleFormatError(
        'shader blob: DXBC of $dxbcSize bytes expected at ${r.position}',
        source: source,
      );
    }
    return FxShaderBlob(bindings, vertexInputs, r.bytes(dxbcSize));
  }
}

/// An inflated `t3fxpack`: the shader and program tables and the blobs.
///
/// Layout [EXE2 pack loader] (formats/s2/shaders.md "The packs"): `u32 magic,
/// u32 version, u32 programCount, u32 shaderCount, u32 headerSize`, the
/// shader table, the program table, then the blobs up to the end.
class FxPack {
  FxPack._(this.name, this._bytes, this.shaders, this.programs);
  final String name;
  final Uint8List _bytes;
  final List<FxShader> shaders;
  final List<FxProgram> programs;

  /// Opens a pack file as shipped (a ZCTT container) and inflates it.
  /// [computeEffects] are the effect ids whose passes name one shader.
  static FxPack open(ByteSource file, Set<int> computeEffects) {
    final s = openContainer(file);
    try {
      return parse(s.read(0, s.length), computeEffects, name: file.name);
    } finally {
      s.close();
    }
  }

  /// Parses an inflated pack.
  static FxPack parse(
    Uint8List bytes,
    Set<int> computeEffects, {
    String name = '?',
  }) {
    final r = ByteReader(bytes, source: name);
    if (r.u32() != fxPackMagic) {
      throw TelltaleFormatError('not a t3fxpack', source: name, offset: 0);
    }
    final version = r.u32();
    if (version != fxPackVersion) {
      throw TelltaleFormatError(
        't3fxpack version $version',
        source: name,
        offset: 4,
      );
    }
    final nProg = r.u32();
    final nShader = r.u32();
    final headerSize = r.u32();
    final shaders = <FxShader>[
      for (var i = 0; i < nShader; i++)
        FxShader(
          FxStage.of(r.u32(), name),
          [r.u32(), r.u32(), r.u32(), r.u32()],
          r.u32(),
          r.u32(),
        ),
    ];
    final programs = <FxProgram>[];
    for (var i = 0; i < nProg; i++) {
      programs.add(_program(r, computeEffects));
    }
    if (r.position != headerSize) {
      throw TelltaleFormatError(
        'tables end at ${r.position}, header says $headerSize',
        source: name,
      );
    }
    for (final s in shaders) {
      if (s.offset + s.size > bytes.length) {
        throw TelltaleFormatError(
          'shader blob past the end',
          source: name,
          offset: s.offset,
        );
      }
    }
    return FxPack._(name, bytes, shaders, programs);
  }

  static FxProgram _program(ByteReader r, Set<int> computeEffects) {
    final effect = r.u32();
    final f0 = r.u32(), f1 = r.u32(), f2 = r.u32();
    final crc = r.u64();
    final quality = r.u32();
    final nPass = r.u32();
    final nSampler = r.u32();
    final samplers = [
      for (var k = 0; k < nSampler; k++) [r.u32(), r.u32(), r.u32()],
    ];
    final passes = <FxPass>[];
    for (var k = 0; k < nPass; k++) {
      final state = [r.u32(), r.u32(), r.u32()];
      if (computeEffects.contains(effect)) {
        passes.add(FxPass(state: state, compute: r.u32().toSigned(32)));
      } else {
        final mask = [r.u32(), r.u32(), r.u32()];
        passes.add(
          FxPass(
            state: state,
            stateMask: mask,
            vertex: r.u32().toSigned(32),
            pixel: r.u32().toSigned(32),
            geometry: r.u32().toSigned(32),
          ),
        );
      }
    }
    final key = FxProgramKey(
      effect,
      f0 | (f1 & 0xfffff) << 32,
      f1 >> 20 | f2 << 12,
      crc,
      quality,
    );
    return FxProgram(key, samplers, passes);
  }

  /// The raw blob of shader [index].
  Uint8List blob(int index) {
    final s = shaders[index];
    return Uint8List.sublistView(_bytes, s.offset, s.offset + s.size);
  }

  /// Shader [index]'s binding table and DXBC.
  FxShaderBlob shaderBlob(int index) => FxShaderBlob.parse(
    blob(index),
    shaders[index].stage,
    source: '$name#$index',
  );
}
