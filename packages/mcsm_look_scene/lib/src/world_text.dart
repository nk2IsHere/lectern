import 'dart:typed_data';

import 'package:flutter_scene/scene.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:vector_math/vector_math.dart';
import 'shared_targets.dart';

/// A world-space Text2 (WorldXYZ) on the GPU (research/2026-10-13/
/// REPORT-text2-render.md §4–5): per font page a shadow mesh and a glyph
/// mesh, rebuilt from the layout's quads through the text's model matrix
/// (layout pixels → the Telltale world) and mirrored into flutter_scene's
/// frame. All shadows draw before all glyphs.
///
/// Ruling (draw order against other Main_Alpha items not traced): text draws
/// after the scene's depth-sorted blended meshes (render order 0.5 / 0.6),
/// before particles (1, 2).
class WorldTextDraw {
  WorldTextDraw(
    this.name, {
    required this.pagePath,
    this.imagePath,
    this.onMaterial,
    this.screen = false,
  });

  final String name;

  /// Screen orientation (0): drawn with no z-test (REPORT-text2-render
  /// §2.4), on a plane the caller keeps parallel to the image plane.
  final bool screen;

  /// The PNG of font page i (the text's font).
  String Function(int page) pagePath;

  /// The PNG of an inline image's texture (`<name.d3dtx:dy>` markup), null
  /// when the slice lacks it; no callback draws no images.
  String? Function(String texture)? imagePath;

  /// Each new material (the caller keeps it out of the glow mask).
  final void Function(Material m)? onMaterial;

  late final node = Node(name: name);
  final _meshes = <(int, bool, String?), _PageMesh>{};
  _BoxMesh? _box;

  /// The text's Render Layer: Text2 sorts after the alpha meshes of its
  /// layer (key kind 2 · layer · n = 0xfff, REPORT-ui-traces (c)); the box,
  /// the shadow and the glyphs keep their order within it.
  int get layer => _layer;
  int _layer = 0;
  set layer(int v) {
    if (v == _layer) return;
    _layer = v;
    _box?.node.renderOrder = v + _BoxMesh.order;
    for (final m in _meshes.values) {
      m.node.renderOrder = v + m.order;
    }
  }

  /// The Text Background box ([textBackgroundBox] in layout pixels through
  /// [model]); null hides it. It draws before the shadows and glyphs.
  Future<void> setBox(
    ({List<double> vertices, List<int> indices})? box,
    Matrix4 model,
  ) async {
    if (box == null) {
      _box?.node.visible = false;
      return;
    }
    final b = _box ??= await _BoxMesh.create('$name:box', onMaterial)
      ..node.renderOrder = _layer + _BoxMesh.order;
    if (b.node.parent == null) node.add(b.node);
    b.rebuild(box, model);
    b.node.visible = true;
  }

  /// The box colour (alpha already × Background Alpha Multiply).
  void setBoxColor(Vector4 color, double exposure) {
    _box?.material.parameters
      ?..setVec4('box_color', color)
      ..setVec4('misc', Vector4(exposure, 1, 0, 0));
  }

  /// Rebuilds the meshes from [layout] placed by [model].
  Future<void> set(TextLayout layout, Matrix4 model) async {
    final groups = <(int, bool, String?), List<TextQuad>>{};
    for (final q in layout.quads) {
      if (q.image != null && imagePath == null) continue;
      (groups[(q.page, q.shadow, q.image?.toLowerCase())] ??= []).add(q);
    }
    for (final m in _meshes.values) {
      m.node.visible = false;
    }
    for (final MapEntry(key: k, value: quads) in groups.entries) {
      final png = k.$3 == null ? pagePath(k.$1) : imagePath!(k.$3!);
      if (png == null) continue;
      final m = _meshes[k] ??= await _PageMesh.create(
        '$name:${k.$3 ?? k.$1}${k.$2 ? ':shadow' : ''}',
        png,
        shadow: k.$2,
        onMaterial: onMaterial,
        screen: screen,
      );
      m.node.renderOrder = _layer + m.order;
      if (m.node.parent == null) node.add(m.node);
      m.rebuild(quads, model);
      m.node.visible = true;
    }
  }

  /// This frame's visibility, exposure and Alpha Multiply, and Text Double
  /// Sided: the exe's Text2 render state culls back faces unless Double
  /// Sided (CULL = !Double Sided, 0x6d47d9–0x6d484c), so a WorldXYZ text is
  /// drawn only from its agent's local +Z side (where it reads correctly);
  /// from behind, mirrored, nothing (Ep106's opening credits from the free
  /// run's cameras). Screen texts face the camera and keep no culling.
  void update({
    required bool visible,
    required double exposure,
    required double alphaMultiply,
    bool doubleSided = true,
  }) {
    node.visible = visible;
    if (!visible) return;
    for (final m in _meshes.values) {
      m.material.parameters.setVec4(
        'misc',
        Vector4(exposure, alphaMultiply, m.shadow ? 1 : 0, 0),
      );
      m.material.doubleSided = screen || doubleSided;
    }
  }
}

class _PageMesh {
  _PageMesh(this.node, this.geometry, this.material, this.shadow);

  static Future<_PageMesh> create(
    String name,
    String png, {
    required bool shadow,
    void Function(Material m)? onMaterial,
    bool screen = false,
  }) async {
    final material = await loadFmatMaterial(
      screen
          ? 'assets/materials/tt_text_screen.fmat'
          : 'assets/materials/tt_text.fmat',
      package: 'mcsm_look_scene',
    );
    final t = await sharedFileTexture(png);
    // Sampler word 0x11: wrap, point-sampled (the noFilter font).
    material.parameters.setTexture(
      'diffuse_map',
      t,
      sampler: gpu.SamplerOptions(
        minFilter: gpu.MinMagFilter.nearest,
        magFilter: gpu.MinMagFilter.nearest,
        widthAddressMode: gpu.SamplerAddressMode.repeat,
        heightAddressMode: gpu.SamplerAddressMode.repeat,
      ),
    );
    // Translucent, so flutter_scene would cull a double-sided material's
    // back faces anyway; Double Sided draws both (update()).
    material
      ..doubleSided = true
      ..translucentDoubleSided = true;
    onMaterial?.call(material);
    final geometry = MeshGeometry.fromArrays(
      positions: Float32List(0),
      normals: Float32List(0),
      texCoords: Float32List(0),
      colors: Float32List(0),
      storage: GeometryStorage.updatable,
    );
    final node = Node(name: name, mesh: Mesh(geometry, material));
    return _PageMesh(node, geometry, material, shadow);
  }

  /// The mesh's place within its layer: shadows under glyphs.
  double get order => shadow ? 0.5 : 0.6;

  final Node node;
  final MeshGeometry geometry;
  final PreprocessedMaterial material;
  final bool shadow;

  /// Two triangles per quad, (v0,v2,v1), (v2,v0,v3) over top-left,
  /// bottom-left, bottom-right, top-right: clockwise on screen (flutter_scene's
  /// front face) seen from the agent's local +Z, where the text reads
  /// correctly, so back-face culling (Text Double Sided false) drops the
  /// mirrored side as the exe's does.
  void rebuild(List<TextQuad> quads, Matrix4 model) {
    final n = quads.length * 6;
    final positions = Float32List(n * 3);
    final normals = Float32List(n * 3);
    final uvs = Float32List(n * 2);
    final colors = Float32List(n * 4);
    const order = [0, 2, 1, 2, 0, 3];
    var k = 0;
    for (final q in quads) {
      final us = [q.u0, q.u0, q.u1, q.u1];
      final vs = [q.v0, q.v1, q.v1, q.v0];
      final c = q.color;
      for (final i in order) {
        final p = model.transformed3(
          Vector3(q.corners[i * 2], q.corners[i * 2 + 1], 0),
        );
        // Telltale → flutter_scene: z mirrored.
        positions
          ..[k * 3] = p.x
          ..[k * 3 + 1] = p.y
          ..[k * 3 + 2] = -p.z;
        normals[k * 3 + 2] = 1;
        uvs
          ..[k * 2] = us[i]
          ..[k * 2 + 1] = vs[i];
        // U8N RGBA, saturated.
        colors
          ..[k * 4] = c.x.clamp(0.0, 1.0)
          ..[k * 4 + 1] = c.y.clamp(0.0, 1.0)
          ..[k * 4 + 2] = c.z.clamp(0.0, 1.0)
          ..[k * 4 + 3] = c.w.clamp(0.0, 1.0);
        k++;
      }
    }
    // A fresh geometry per rebuild (text changes once per line): an
    // updatable geometry's ring slots can lag a rebuild in frames rendered
    // only now and then (capture).
    node.mesh = Mesh(
      MeshGeometry.fromArrays(
        positions: positions,
        normals: normals,
        texCoords: uvs,
        colors: colors,
      ),
      material,
    );
  }
}

/// The Text Background box mesh (0x9be8e0): 12 vertices, 14 triangles,
/// drawn before the text's shadows and glyphs (sub-order 0, REPORT-ui-traces
/// (a)).
class _BoxMesh {
  _BoxMesh(this.node, this.geometry, this.material);

  static Future<_BoxMesh> create(
    String name,
    void Function(Material m)? onMaterial,
  ) async {
    final material = await loadFmatMaterial(
      'assets/materials/tt_text_box.fmat',
      package: 'mcsm_look_scene',
    );
    onMaterial?.call(material);
    final geometry = MeshGeometry.fromArrays(
      positions: Float32List(0),
      normals: Float32List(0),
      texCoords: Float32List(0),
      colors: Float32List(0),
      storage: GeometryStorage.updatable,
    );
    final node = Node(name: name, mesh: Mesh(geometry, material))
      ..renderOrder = order;
    return _BoxMesh(node, geometry, material);
  }

  /// The box's place within its layer: under the shadows and glyphs.
  static const order = 0.45;

  final Node node;
  final MeshGeometry geometry;
  final PreprocessedMaterial material;

  void rebuild(
    ({List<double> vertices, List<int> indices}) box,
    Matrix4 model,
  ) {
    final n = box.indices.length;
    final positions = Float32List(n * 3);
    final normals = Float32List(n * 3);
    final uvs = Float32List(n * 2);
    final colors = Float32List(n * 4);
    for (var k = 0; k < n; k++) {
      final i = box.indices[k];
      final p = model.transformed3(
        Vector3(box.vertices[i * 2], box.vertices[i * 2 + 1], 0),
      );
      positions
        ..[k * 3] = p.x
        ..[k * 3 + 1] = p.y
        ..[k * 3 + 2] = -p.z;
      normals[k * 3 + 2] = 1;
      colors.fillRange(k * 4, k * 4 + 4, 1);
    }
    node.mesh = Mesh(
      MeshGeometry.fromArrays(
        positions: positions,
        normals: normals,
        texCoords: uvs,
        colors: colors,
      ),
      material,
    );
  }
}

/// One node per text material (glyphs in the world and on screen, the
/// background box), each drawing a degenerate quad, for a warm-up frame
/// (LookBinding.prewarm) to build their pipelines. [onMaterial]: as the
/// text's own materials get it.
Future<List<Node>> textWarmNodes({
  void Function(Material m)? onMaterial,
}) async {
  final nodes = <Node>[];
  for (final asset in const [
    'assets/materials/tt_text.fmat',
    'assets/materials/tt_text_screen.fmat',
    'assets/materials/tt_text_box.fmat',
  ]) {
    final m = await loadFmatMaterial(asset, package: 'mcsm_look_scene');
    onMaterial?.call(m);
    nodes.add(Node(name: 'warm:$asset', mesh: Mesh(warmQuad(), m)));
  }
  return nodes;
}

/// A degenerate quad in the text and particle meshes' vertex layout
/// (positions, normals, UVs, colours).
MeshGeometry warmQuad() => MeshGeometry.fromArrays(
  positions: Float32List(18),
  normals: Float32List(18),
  texCoords: Float32List(12),
  colors: Float32List(24),
);
