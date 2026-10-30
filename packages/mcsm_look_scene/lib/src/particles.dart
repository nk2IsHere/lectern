import 'dart:typed_data';

import 'package:flutter_scene/scene.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;
import 'package:mcsm_particles/mcsm_particles.dart';
import 'package:vector_math/vector_math.dart';

import 'world_text.dart' show warmQuad;
import 'shared_targets.dart';

/// One emitter's bucket on the GPU: a node with an updatable mesh rebuilt
/// from each frame's fill (Telltale-frame quads mirrored into flutter_scene's
/// frame) and a TtParticle material — unlit, blended in the translucent pass
/// with depth test and no depth write (Main_Alpha, REPORT-particles §3.1).
class ParticleDraw {
  ParticleDraw._(this.node, this._geometry, this.material);

  /// [texture] is the atlas PNG; [blendMode] the emitter's (5 Add and 8
  /// AlphaAdd draw additively, the rest alpha-blended). [filter] is the
  /// texture's own (its T3Texture sidecar's `filter`, `mipCount`, `wrapU/V`;
  /// null: point-sampled, clamped).
  static Future<ParticleDraw> create({
    required String name,
    required String? texture,
    required int blendMode,
    ParticleTextureFilter? filter,
  }) async {
    final additive = blendMode == 5 || blendMode == 8;
    final material = await loadFmatMaterial(
      additive
          ? 'assets/materials/tt_particle_add.fmat'
          : 'assets/materials/tt_particle.fmat',
      package: 'mcsm_look_scene',
    );
    if (texture != null) {
      // The texture's own filter, as the exe samples the particle atlas
      // [ORACLE 2026-10-31, Wine apitrace of the Ep106 swamp: the linear
      // fx_smokeCloudWDBlur (fx_fogBlurry, 256², 9 levels) and color_FFFFFF
      // (fx_fireflies) draw with ANISOTROPIC/LINEAR mip/LINEAR mag and WRAP,
      // the nearest fx_mcFlameTorch and fx_mcSmoke with POINT/POINT/POINT].
      // Linear textures get a generated mip chain in place of the shipped
      // one (the slice's PNG holds level 0 only). Nearest ones stay
      // point-sampled without mips, as the footage's square texels (§5
      // target 4); the exe's point mip levels for minified ones are open.
      final linear = filter?.linear ?? false;
      final t = await sharedFileTexture(
        texture,
        mipmaps: linear && filter!.mipmaps,
      );
      gpu.SamplerAddressMode wrap(bool repeat) => linear && repeat
          ? gpu.SamplerAddressMode.repeat
          : gpu.SamplerAddressMode.clampToEdge;
      material.parameters.setTexture(
        'diffuse_map',
        t,
        sampler: linear
            ? gpu.SamplerOptions(
                minFilter: gpu.MinMagFilter.linear,
                magFilter: gpu.MinMagFilter.linear,
                mipFilter: filter!.mipmaps
                    ? gpu.MipFilter.linear
                    : gpu.MipFilter.nearest,
                widthAddressMode: wrap(filter.repeatU),
                heightAddressMode: wrap(filter.repeatV),
              )
            : gpu.SamplerOptions(
                minFilter: gpu.MinMagFilter.nearest,
                magFilter: gpu.MinMagFilter.nearest,
                widthAddressMode: gpu.SamplerAddressMode.clampToEdge,
                heightAddressMode: gpu.SamplerAddressMode.clampToEdge,
              ),
      );
    }
    final geometry = MeshGeometry.fromArrays(
      positions: Float32List(0),
      normals: Float32List(0),
      texCoords: Float32List(0),
      colors: Float32List(0),
      storage: GeometryStorage.updatable,
    );
    final node = Node(name: name, mesh: Mesh(geometry, material))
      ..visible = false;
    return ParticleDraw._(node, geometry, material);
  }

  final Node node;
  final MeshGeometry _geometry;
  final PreprocessedMaterial material;
  Float32List _normals = Float32List(0);
  Float32List _positions = Float32List(0);

  /// Uploads [quads] (or hides the node when there are none or [visible] is
  /// false) with this frame's exposure and scene fog.
  void apply(
    ParticleQuads quads, {
    required bool visible,
    required double exposure,
    required ({bool enabled, double near, double far, Vector4 color}) fog,
  }) {
    final n = quads.count * 6;
    node.visible = visible && n > 0;
    if (!node.visible) return;
    if (_positions.length < n * 3) _positions = Float32List(n * 3 * 2);
    final positions = Float32List.sublistView(_positions, 0, n * 3);
    for (var i = 0; i < n; i++) {
      // Telltale → flutter_scene: z mirrored.
      positions[i * 3] = quads.positions[i * 3];
      positions[i * 3 + 1] = quads.positions[i * 3 + 1];
      positions[i * 3 + 2] = -quads.positions[i * 3 + 2];
    }
    final texCoords = Float32List.sublistView(quads.uvs, 0, n * 2);
    final colors = Float32List.sublistView(quads.colors, 0, n * 4);
    if (_geometry.vertexCount == n) {
      // The same count as last frame: only the streams that move are
      // uploaded (the normals stay; perf: a rebuild re-uploads all six).
      _geometry
        ..updatePositions(positions)
        ..updateTexCoords(texCoords)
        ..updateColors(colors);
    } else {
      if (_normals.length != n * 3) {
        _normals = Float32List(n * 3);
        for (var i = 0; i < n; i++) {
          _normals[i * 3 + 2] = 1;
        }
      }
      _geometry.rebuild(
        positions: positions,
        normals: _normals,
        texCoords: texCoords,
        colors: colors,
      );
    }
    final range = fog.far - fog.near;
    material.parameters
      ..setVec4('misc', Vector4(exposure, fog.enabled ? 1 : 0, 0, 0))
      ..setVec4('fog_color', fog.color)
      ..setVec4(
        'fog_params',
        Vector4(fog.near, 1 / (range > 1e-6 ? range : 1e-6), 0, 0),
      );
  }
}

/// A particle atlas texture's sampling, from its T3Texture sidecar
/// (`textures/<name>.json`): `filter` linear or nearest, `mipCount` > 1,
/// `wrapU`/`wrapV` repeat.
class ParticleTextureFilter {
  const ParticleTextureFilter({
    required this.linear,
    required this.mipmaps,
    this.repeatU = true,
    this.repeatV = true,
  });

  /// From the sidecar's JSON (null fields: nearest, no mips, repeat).
  factory ParticleTextureFilter.fromJson(Map<String, Object?> j) =>
      ParticleTextureFilter(
        linear: j['filter'] == 'linear',
        mipmaps: (j['mipCount'] as num? ?? 1) > 1,
        repeatU: (j['wrapU'] ?? 'repeat') == 'repeat',
        repeatV: (j['wrapV'] ?? 'repeat') == 'repeat',
      );

  final bool linear, mipmaps, repeatU, repeatV;
}

/// One node per particle material (alpha and additive), each drawing a
/// degenerate quad, for a warm-up frame (LookBinding.prewarm) to build
/// their pipelines. [onMaterial]: as the particles' own materials get it.
Future<List<Node>> particleWarmNodes({
  void Function(Material m)? onMaterial,
}) async {
  final nodes = <Node>[];
  for (final asset in const [
    'assets/materials/tt_particle.fmat',
    'assets/materials/tt_particle_add.fmat',
  ]) {
    final m = await loadFmatMaterial(asset, package: 'mcsm_look_scene');
    onMaterial?.call(m);
    nodes.add(Node(name: 'warm:$asset', mesh: Mesh(warmQuad(), m)));
  }
  return nodes;
}
