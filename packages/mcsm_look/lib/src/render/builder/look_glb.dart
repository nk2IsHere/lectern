part of 'look_passes.dart';

// The mesh GLBs as S1's builder reads them, and TtMesh's MaterialParams
// layout.

/// One glTF primitive as the builder draws it: its material's name, its
/// index count and whether its material is double-sided.
typedef _Prim = ({
  String? material,
  int indices,
  bool doubleSided,
  String mesh,
  List<String>? palette,
  List<Matrix4>? inverseBinds,
});

/// A mesh GLB as the builder reads it: its primitives in mesh then
/// primitive order (as the cook names them, cook_geometry.dart), the materials, and
/// whether it is skinned.
class _Glb {
  _Glb(this.primitives, this.materials, this.skinned, this.bounds, this.binds);
  final List<_Prim> primitives;
  final Map<String, TtMaterial> materials;
  final bool skinned;

  /// Each mesh's stored bounds by D3DMesh name, and the skins' inverse
  /// binds by joint (the last skin's for a joint in several).
  final Map<String, MeshBounds> bounds;
  final Map<String, Matrix4> binds;

  static _Glb? read(GameFile? file) {
    if (file == null) return null;
    final GlbSource g;
    try {
      g = GlbSource.of(file);
    } on Object {
      return null;
    }
    final mats = ((g.json['materials'] as List?) ?? const []).cast<Map>();
    final accessors = ((g.json['accessors'] as List?) ?? const []).cast<Map>();
    final nodes = ((g.json['nodes'] as List?) ?? const []).cast<Map>();
    final skins = ((g.json['skins'] as List?) ?? const []).cast<Map>();
    // Each mesh's skin palette: its node's skin's joints by name (16 hex
    // digits, the skeleton's Symbols).
    // And its inverse bind matrices (glTF's column-major MAT4s, the
    // Telltale frame), from the binary chunk.
    final accessorsAll = accessors;
    final views = ((g.json['bufferViews'] as List?) ?? const []).cast<Map>();
    List<Matrix4> binds(int accessor) {
      final acc = accessorsAll[accessor];
      final view = views[acc['bufferView'] as int];
      final bin = 20 + g.jsonLength + 8;
      final at =
          bin +
          ((view['byteOffset'] as int?) ?? 0) +
          ((acc['byteOffset'] as int?) ?? 0);
      final f = ByteData.sublistView(g.bytes);
      return [
        for (var k = 0; k < (acc['count'] as int); k++)
          Matrix4.fromList([
            for (var i = 0; i < 16; i++)
              f.getFloat32(at + (k * 16 + i) * 4, Endian.little),
          ]),
      ];
    }

    final bindsBySkin = <int, List<Matrix4>>{};
    final meshBinds = <int, List<Matrix4>>{
      for (final n in nodes)
        if (n['mesh'] case final int m)
          if (n['skin'] case final int sk)
            if (skins[sk]['inverseBindMatrices'] case final int a)
              m: bindsBySkin[sk] ??= binds(a),
    };
    final palettes = <int, List<String>>{
      for (final n in nodes)
        if (n['mesh'] case final int m)
          if (n['skin'] case final int sk)
            m: [
              for (final j in (skins[sk]['joints'] as List).cast<int>())
                nodes[j]['name'] as String,
            ],
    };
    final meshes = ((g.json['meshes'] as List?) ?? const []).cast<Map>();
    return _Glb(
      [
        for (final (mi, m) in meshes.indexed)
          for (final p in (m['primitives'] as List).cast<Map>())
            (
              mesh: (m['name'] as String? ?? '').toLowerCase().replaceFirst(
                RegExp(r'\.d3dmesh$'),
                '',
              ),
              palette: palettes[mi],
              inverseBinds: meshBinds[mi],
              material: switch (p['material']) {
                final int i => mats[i]['name'] as String?,
                _ => null,
              },
              indices: accessors[p['indices'] as int]['count'] as int,
              doubleSided: switch (p['material']) {
                final int i => mats[i]['doubleSided'] == true,
                _ => false,
              },
            ),
      ],
      TtMaterial.fromGlb(g),
      ((g.json['skins'] as List?) ?? const []).isNotEmpty,
      MeshBounds.fromGlb(g),
      {
        for (final (sk, skin) in skins.indexed)
          if (skin['inverseBindMatrices'] case final int a)
            for (final (i, j) in (skin['joints'] as List).cast<int>().indexed)
              nodes[j]['name'] as String: (bindsBySkin[sk] ??= binds(a))[i],
      },
    );
  }
}

/// The TtMesh MaterialParams block's members in the material's order
/// (tt_mesh.fmat), and the defaults of those no constant writes.
const _params = [
  'mode', 'lm', 'misc', 'diffuse_color', 'ambient_color', 'fog_color', //
  'fog_params', 'uv_xform', 'sh0', 'sh1', 'sh2', 'sh3', 'sh4', 'sh5', 'sh6',
  'sh7', 'sh8', 'sh_min', 'cc_params', 'color_plane', 'light_px', 'light_py',
  'light_pz', 'light_r', 'light_g', 'light_b', 'light_cc', 'light_min',
  'light_inv', 'light_wa', 'light_wb', 'light_sr', 'light_sg', 'light_sb',
  'spec', 'spec_color', 'aux', 'detail_xform', 'detail_move', 'uv_rot',
  'shadow', 'shadow_light', 'shadow_screen', 'shadow_color',
];

/// [_params]' slots by name, and the block with every default in place.
final _paramAt = {for (final (i, k) in _params.indexed) k: i};
final _defaultParams = Float32List(_params.length * 4)
  ..setAll(0, [for (final k in _params) ..._defaults[k]!.storage]);
final _d3dmesh = RegExp(r'\.d3dmesh$', caseSensitive: false);
final _slashes = RegExp(r'[/\\]');

final _defaults = {
  for (final k in _params) k: Vector4.zero(),
  'lm': Vector4(1, 0.5, 1, 0),
  'misc': Vector4(1, 1, 0, 0),
  'diffuse_color': Vector4(1, 1, 1, 1),
  'fog_params': Vector4(0, 1, 0, 0),
  'uv_xform': Vector4(1, 1, 0, 0),
  'light_wa': Vector4(1, 1, 1, 1),
  'spec': Vector4(1, 0, 0, 0),
  'detail_xform': Vector4(1, 0, 0, 1),
  'uv_rot': Vector4(1, 0, 0, 1),
  'shadow_light': Vector4(0, 1, 0, 1),
  'shadow_screen': Vector4(0.015625, 0.027778, 1024, 0),
};
