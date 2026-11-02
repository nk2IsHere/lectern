import 'dart:typed_data';

import 'package:flutter_scene/scene.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;
import 'package:mcsm_particles/mcsm_particles.dart';
import 'package:vector_math/vector_math.dart';

import 'shared_targets.dart';
import 'world_text.dart' show warmQuad;

/// One emitter's bucket on the GPU: a node with an updatable mesh rebuilt
/// from each frame's fill (Telltale-frame quads mirrored into flutter_scene's
/// frame) and a TtParticle material — unlit, blended in the translucent pass
/// with depth test and no depth write (Main_Alpha, REPORT-particles §3.1).
class ParticleDraw {
  ParticleDraw._(this.node, this._geometry, this.material, this.softDepth);

  /// Drawn with the soft-depth program.
  final bool softDepth;

  /// [texture] is the atlas PNG; [blendMode] the emitter's (5 Add and 8
  /// AlphaAdd draw additively, the rest alpha-blended). [filter] is the
  /// texture's own (its T3Texture sidecar's `filter`, `mipCount`, `wrapU/V`;
  /// null: point-sampled, clamped). [softDepth]: `Emitter - Soft Depth
  /// Test`, the SOFT_DEPTH_TEST program (ps 3478), whose alpha fades by the
  /// opaque depth behind the particle ([apply]'s `far`).
  static Future<ParticleDraw> create({
    required String name,
    required String? texture,
    required int blendMode,
    ParticleTextureFilter? filter,
    bool softDepth = false,
  }) async {
    final additive = blendMode == 5 || blendMode == 8;
    final material = await loadFmatMaterial(
      'assets/materials/tt_particle${additive ? '_add' : ''}'
      '${softDepth ? '_soft' : ''}.fmat',
      package: 'mcsm_look_scene',
    );
    if (texture != null) {
      // The texture's own filter, as the exe samples the particle texture
      // [ORACLE 2026-10-31, Wine apitrace: Ep106 swamp, the linear
      // fx_smokeCloudWDBlur (fx_fogBlurry, 256², 9 levels) and color_FFFFFF
      // (fx_fireflies) draw with ANISOTROPIC/LINEAR mip/LINEAR mag and WRAP;
      // Ep101 treehouse, the nearest fx_mcFlameTorch (8×8, its 4 shipped
      // levels uploaded) with POINT min/POINT mip/POINT mag and WRAP].
      // Either way the mip chain is the texture's shipped one when the slice
      // carries it (`mipFiles`), else a generated one; a nearest texture
      // picks the nearest level, so a far one isn't point-sampled from its
      // base level.
      final linear = filter?.linear ?? false;
      final mipmaps = filter?.mipmaps ?? false;
      final t = await sharedFileTexture(
        texture,
        mipmaps: mipmaps,
        shippedMips: mipmaps ? filter!.mipFiles : 0,
      );
      gpu.SamplerAddressMode wrap(bool repeat) => repeat
          ? gpu.SamplerAddressMode.repeat
          : gpu.SamplerAddressMode.clampToEdge;
      final filterMode = linear
          ? gpu.MinMagFilter.linear
          : gpu.MinMagFilter.nearest;
      material.parameters.setTexture(
        'diffuse_map',
        t,
        sampler: gpu.SamplerOptions(
          minFilter: filterMode,
          magFilter: filterMode,
          mipFilter: linear && mipmaps
              ? gpu.MipFilter.linear
              : gpu.MipFilter.nearest,
          widthAddressMode: wrap(filter?.repeatU ?? false),
          heightAddressMode: wrap(filter?.repeatV ?? false),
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
    return ParticleDraw._(node, geometry, material, softDepth);
  }

  final Node node;
  final MeshGeometry _geometry;
  final PreprocessedMaterial material;
  Float32List _normals = Float32List(0);
  Float32List _positions = Float32List(0);

  /// Uploads [quads] (or hides the node when there are none or [visible] is
  /// false) with this frame's exposure and scene fog. [far]: the camera's
  /// far clip, which the soft-depth program divides both depths by
  /// (sCameraParams.w, BufferCamera +0x5c = Camera +0x178 [EXE 0x67bf16,
  /// 0x67c0ad]).
  void apply(
    ParticleQuads quads, {
    required bool visible,
    required double exposure,
    required ({bool enabled, double near, double far, Vector4 color}) fog,
    double far = 600,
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
      // No fog: the particle programs the exe draws have none (ps `texld;
      // mul v0; mul c26.z (exposure); max 0`, no fog term), with the scene's
      // fog on: Ep104 Witherstorm Interior's camera flash (Fog Enabled,
      // near 0.01, far 100) and Ep106 Graveyard Trap's torch smoke and
      // endermite sparkles [ORACLE 2026-10-31, Wine apitrace, fx4 and
      // vfx2]. Fogged, the flash drew 1–2 % greener and bluer than the exe.
      ..setVec4('misc', Vector4(exposure, 0, 0, 0))
      ..setVec4('fog_color', fog.color)
      ..setVec4(
        'fog_params',
        Vector4(fog.near, 1 / (range > 1e-6 ? range : 1e-6), 0, 0),
      );
    if (softDepth) {
      material.parameters.setVec4(
        'soft_params',
        Vector4(2000 / (far > 1e-6 ? far : 1e-6), 0, 0, 0),
      );
    }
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
    this.mipFiles = 0,
  });

  /// From the sidecar's JSON (null fields: nearest, no mips, repeat).
  factory ParticleTextureFilter.fromJson(Map<String, Object?> j) =>
      ParticleTextureFilter(
        linear: j['filter'] == 'linear',
        mipmaps: (j['mipCount'] as num? ?? 1) > 1,
        repeatU: (j['wrapU'] ?? 'repeat') == 'repeat',
        repeatV: (j['wrapV'] ?? 'repeat') == 'repeat',
        mipFiles: (j['mipFiles'] as num? ?? 0).toInt(),
      );

  final bool linear, mipmaps, repeatU, repeatV;

  /// The shipped mip levels below the base the slice carries
  /// (`<stem>.mip<k>.png`); 0 in slices made before them.
  final int mipFiles;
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
    'assets/materials/tt_particle_soft.fmat',
    'assets/materials/tt_particle_add_soft.fmat',
  ]) {
    final m = await loadFmatMaterial(asset, package: 'mcsm_look_scene');
    onMaterial?.call(m);
    nodes.add(Node(name: 'warm:$asset', mesh: Mesh(warmQuad(), m)));
  }
  return nodes;
}
