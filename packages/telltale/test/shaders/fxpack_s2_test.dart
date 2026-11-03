import 'dart:typed_data';

import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

/// A tiny inflated pack: one vertex and one compute shader, a Mesh program
/// and a compute program, in the loader's layout (formats/s2/shaders.md).
Uint8List _pack() {
  final b = BytesBuilder();
  void u32(int v) =>
      b.add(Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little));
  void u64(int v) =>
      b.add(Uint8List(8)..buffer.asByteData().setUint64(0, v, Endian.little));
  final vsBlob = Uint8List.fromList([
    ...[1, 0, 0, 0, 4, 0, 0, 0], // n = 1, dxbcSize = 4
    ...[3, 0, 0, 0, 0, 0, 0, 0], // vertex inputs
    0, 0, 168, 0, 0, 0xff, 0, // BufferCamera, 168 scalars, cb0
    ...'DXBC'.codeUnits,
  ]);
  final csBlob = Uint8List.fromList([
    ...[1, 0, 0, 0, 4, 0, 0, 0],
    87, 0, 0, 0, 2, 1, 0, // sLightMap0 at t2, sampled by s1
    ...'DXBC'.codeUnits,
  ]);
  const shaderTable = 2 * 28;
  final progMesh = 36 + 12 + 36; // one sampler, one pass
  final progCs = 36 + 16;
  final header = 20 + shaderTable + progMesh + progCs;
  u32(fxPackMagic);
  u32(fxPackVersion);
  u32(2);
  u32(2);
  u32(header);
  for (final (type, blob, off) in [
    (0, vsBlob, header),
    (3, csBlob, header + vsBlob.length),
  ]) {
    u32(type);
    for (final w in [1, 0, 0, 0]) {
      u32(w);
    }
    u32(off);
    u32(blob.length);
  }
  // Mesh: static LGT_TEXTURE (bit 4) and ALLOW_HBAO (8), dynamic ENV_LIGHTING
  // (55 = dynamic bit 3) and GLOW_OUTPUT (62 = dynamic bit 10).
  u32(0);
  u32(1 << 4 | 1 << 8);
  u32(1 << 20 + 3 | 1 << 20 + 10);
  u32(0);
  u64(0x6d31eeed94d31b31);
  u32(0);
  u32(1);
  u32(1);
  for (final w in [16, 0, 256]) {
    u32(w);
  }
  for (final w in [0, 0, 0, 0, 0, 0, 0, -1, -1]) {
    u32(w.toUnsigned(32));
  }
  // CS_ApplySkinning (a compute effect): one shader per pass.
  u32(151);
  for (final w in [0, 0, 0]) {
    u32(w);
  }
  u64(s2EngineProgramCrc);
  u32(0);
  u32(1);
  u32(0);
  for (final w in [0, 0, 0, 1]) {
    u32(w);
  }
  b.add(vsBlob);
  b.add(csBlob);
  return b.takeBytes();
}

void main() {
  test('parses the tables, keys and binding tables', () {
    final p = FxPack.parse(_pack(), s2ComputeEffects);
    expect(p.shaders.map((s) => s.stage), [FxStage.vertex, FxStage.compute]);
    expect(p.shaders[0].binds(0), isTrue);
    final mesh = p.programs[0];
    expect(mesh.key.effect, 0);
    expect(s2FeatureNames(mesh.key.staticFeatures, mesh.key.dynamicFeatures), [
      'LGT_TEXTURE',
      'ALLOW_HBAO',
      'ENV_LIGHTING',
      'GLOW_OUTPUT',
    ]);
    expect(mesh.key.crcHex, '6d31eeed94d31b31');
    expect(mesh.samplers, [
      [16, 0, 256],
    ]);
    expect(mesh.passes.single.vertex, 0);
    expect(mesh.passes.single.pixel, -1);
    expect(p.programs[1].passes.single.compute, 1);
    final vs = p.shaderBlob(0);
    expect(vs.vertexInputs, 3);
    expect(vs.bindings.single.parameter, 0);
    expect(vs.bindings.single.size, 168);
    expect(vs.bindings.single.samplerSlot, isNull);
    final cs = p.shaderBlob(1);
    expect(cs.vertexInputs, isNull);
    expect(cs.bindings.single.slot, 2);
    expect(cs.bindings.single.samplerSlot, 1);
    expect(String.fromCharCodes(cs.dxbc), 'DXBC');
  });

  test('rejects a pack whose tables miss the header size', () {
    final bytes = _pack();
    bytes.buffer.asByteData().setUint32(16, 99, Endian.little);
    expect(
      () => FxPack.parse(bytes, s2ComputeEffects),
      throwsA(isA<TelltaleFormatError>()),
    );
  });

  test('the exe tables line up with their ids', () {
    expect(s2Effects.length, 186);
    for (var i = 0; i < s2Effects.length; i++) {
      expect(s2Effects[i].id, i);
    }
    for (var i = 0; i < s2Parameters.length; i++) {
      expect(s2Parameters[i].id, i);
    }
    expect(s2Parameter(87).name, 'Sampler_sLightMap0');
    expect(s2Parameter(0).parameterClass, FxParameterClass.constantBuffer);
    expect(s2ComputeEffects, contains(151));
    expect(s2ComputeEffects, isNot(contains(173)));
    expect(s2MembersOf(4).first.name, 'sLightmapTransform');
  });
}
