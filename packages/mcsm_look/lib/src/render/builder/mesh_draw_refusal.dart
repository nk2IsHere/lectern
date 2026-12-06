part of 'mesh_draws.dart';

/// Receives every mesh draw made anew that no effect of the app draws, with
/// its pass type, label, program key and the first test of the effects'
/// choice that it fails. Null leaves the builder without the census.
void Function(int passType, String label, ProgramKey key, String reason)?
sliceProgramCensus;

// alloc-cold: a census of draws made anew.
/// The first test of the effects' choice for [d]'s draw in pass type
/// [passType] that the draw fails.
String _refusal(BuildFrame f, MeshDraw d, ProgramKey key, int passType) {
  final look = d.look;
  if (look == null) return 'no description';
  final bits =
      's${key.staticBits.toRadixString(16)} d${key.dynamicBits.toRadixString(16)}';
  final m =
      'surface ${look.surface}${look.vertex != null ? ' vertex' : ''}'
      '${d.material.runtimeTransforms ? ' moved' : ''}';
  String keyOk(int effect, int statics, int dynamics) => key.effect != effect
      ? 'effect ${key.effect}'
      : key.staticBits & ~statics != 0
      ? 'static bits ${(key.staticBits & ~statics).toRadixString(16)}'
      : key.dynamicBits & ~dynamics != 0
      ? 'dynamic bits ${(key.dynamicBits & ~dynamics).toRadixString(16)}'
      : '';
  switch (passType) {
    case 0:
      final k = keyOk(0, libraryStaticBits, libraryDynamicBits);
      if (k.isNotEmpty) return 'main: key $k ($m)';
      if (libraryMaterial(look)) {
        if (blendClass(d.passBlendMode) != blendClass(look.blendMode)) {
          return 'main library: blend class ${blendClass(d.passBlendMode)} '
              'of ${blendClass(look.blendMode)} ($m)';
        }
        final index = f.builder.assets.library;
        if (index == null) return _noIndex;
        if (d.material.runtimeTransforms && !_movesDescribed(look)) {
          return 'main library: moved ($m)';
        }
        final entry = libraryEntryKey(look);
        if (index.indexOf(entry) == null) {
          return 'main library: no entry $entry';
        }
        if (key.staticBits & skinningCompute != 0 && look.vertex != null) {
          return 'main library: skinned vertex function ($m)';
        }
        return 'main library: no form or input ($bits, $m)';
      }
      if (!clusteredMaterial(look)) {
        return 'main: not clustered ($m, shading ${look.shading}, empty '
            '${look.emptyTextures.join('+')})';
      }
      if (d.material.runtimeTransforms && !_movesDescribed(look)) {
        return 'main clustered: moved ($bits, $m)';
      }
      return 'main clustered: stream or input ($bits, $m)';
    case 1 || 2 || 5 when look.vertex != null:
      final name = const {1: 'prez', 2: 'shadow', 5: 'gbuffer'}[passType];
      final index = f.builder.assets.library;
      if (key.staticBits & skinningCompute != 0) {
        return '$name library: skinned ($bits, $m)';
      }
      if (blendClass(d.passBlendMode) != blendClass(look.blendMode)) {
        return '$name library: blend class ${blendClass(d.passBlendMode)} '
            'of ${blendClass(look.blendMode)} ($m)';
      }
      if (index == null) return _noIndex;
      if (index.indexOf(libraryEntryKey(look)) == null) {
        return '$name library: no entry ${libraryEntryKey(look)}';
      }
      return '$name library: key, form, stream or input ($bits, $m)';
    case 1 || 5:
      final name = passType == 1 ? 'prez' : 'gbuffer';
      final k = passType == 1
          ? keyOk(9, skinningOn | skinningCompute, alphaTest)
          : keyOk(
              13,
              skinningOn | skinningCompute,
              alphaTest | programVarAlpha | 1 << 20,
            );
      if (k.isNotEmpty) return '$name: key $k ($m)';
      if (!gBufferAlphaMaterial(look)) {
        return '$name: reads material, not alpha form ($m, cutoff '
            '${look.alphaCutoff}, base ${look.alphaFromBase}, vertex colour '
            '${look.alphaFromVertexColor}, uv ${look.base?.texCoord})';
      }
      if (d.material.runtimeTransforms &&
          look.base?.moved == null &&
          !look.emptyBase) {
        return '$name: moved ($m)';
      }
      return '$name: alpha input ($m)';
    case 2:
      final k = keyOk(
        12,
        skinningOn | skinningCompute,
        1 << 13 | meshShadowCascade,
      );
      return 'shadow: key $k ($m)';
    case 7:
      return 'linear depth: $bits ($m)';
  }
  return 'pass type $passType';
}

/// The refusal of a library draw on a slice whose cooked cache is not whole
/// (`pulledDir`): no library index, so no library form draws.
const _noIndex =
    'library: no cooked library forms (the cooked cache lacks its bundles or '
    'index): cook the episode with mcsm cook --programs';
