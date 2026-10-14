import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'outline.dart';

/// Which shading path a Telltale mesh material takes
/// (research/2026-10-10/sp3e/REPORT-look-re.md §2.4).
enum Family {
  /// A lightmap (LGT_TEXTURE): `(lm·s·a)² + per-vertex light`.
  lightmapped,

  /// No lightmap, not skinned: lights per vertex (vs 909).
  vertexLit,

  /// Skinned: lights per pixel (ps 143).
  skinned,
}

/// One T3MeshMaterial as the slice GLB carries it (`extras.telltale`,
/// `extras.textures`, the mesh's `extras.uvSets`).
class TtMaterial {
  TtMaterial._({
    required this.name,
    required this.family,
    required this.alphaMode,
    required this.flags,
    required this.diffuseTexture,
    this.diffuseFile,
    required this.lightmap,
    required this.lightmapScale,
    required this.lightmapUvSet,
    required this.emissive,
    required this.vertexColor,
    required this.diffuseColor,
    required this.ambientColor,
    required this.receiveShadowIntensity,
    required this.sphereCenter,
    required this.sphereRadius,
    required this.unsupported,
    required this.specularColor,
    required this.specularPower,
    required this.reflectivity,
    required this.glowIntensity,
    required this.outline,
    required this.outlineHull,
  });

  /// mSpecularColor, mSpecularPower, mfReflectivity (S2 §2).
  final Vector4 specularColor;
  final double specularPower, reflectivity;

  /// `mGlowIntensity`: the glow mask's g (REPORT-glow §2.1; 0: no glow).
  final double glowIntensity;

  /// The set's outline constants (REPORT-outline §2.3); drawn when the flags
  /// have bits 20 and 21, on the set's hull primitive.
  final OutlineMaterial outline;

  /// This is the hull primitive's copy (converter 3g-r2: `outlineHull`).
  final bool outlineHull;

  final String name;
  final Family family;

  /// mAlphaMode: 0 opaque, 1 alpha blend, 2–4 alpha test.
  final int alphaMode;
  final int flags;
  bool get alphaTest => alphaMode >= 2 && alphaMode <= 4;
  bool get blend => alphaMode == 1;

  /// The diffuse texture's `.d3dtx` name (the light-group key).
  final String? diffuseTexture;

  /// The diffuse texture's file as the slice converted it: [diffuseTexture]
  /// is the texture's stored name, which can differ (ui_inventory_icon.d3dtx
  /// stores ui_useIcon; a gender set's skM1_jesseMale stores skM1_jesse).
  final String? diffuseFile;

  /// Absolute PNG paths.
  final String? lightmap, emissive;

  /// The lightmap texture's mHDRLightmapScale (sLightMapColor).
  final double lightmapScale;

  /// The glTF TEXCOORD set holding the lightmap UV (`uvSets['lightmap']`);
  /// null when the mesh has no lightmap UVs (then the material is not drawn
  /// lightmapped, and `unsupported` names the gap).
  final int? lightmapUvSet;
  final bool vertexColor;
  final Vector4 diffuseColor, ambientColor;

  /// mReceiveShadowIntensity (< 0: the agent's Receive Shadow Intensity).
  final double receiveShadowIntensity;

  /// mBoundingSphere, mesh-local, Telltale frame.
  final Vector3 sphereCenter;
  final double sphereRadius;

  /// Features this material needs that plan 3e doesn't draw (named warnings).
  final List<String> unsupported;

  /// Every material in [glbPath] by its glTF name (`<mesh>.d3dmesh#<i>`).
  static Map<String, TtMaterial> readGlb(String glbPath) {
    final bytes = File(glbPath).readAsBytesSync();
    final h = ByteData.sublistView(bytes);
    final len = h.getUint32(12, Endian.little);
    final j =
        jsonDecode(utf8.decode(bytes.sublist(20, 20 + len)))
            as Map<String, Object?>;
    final dir = File(glbPath).parent.path;
    final images = (j['images'] as List?) ?? const [];
    final textures = (j['textures'] as List?) ?? const [];
    final materials = (j['materials'] as List?) ?? const [];
    final out = <String, TtMaterial>{};
    for (final mesh in ((j['meshes'] as List?) ?? const []).cast<Map>()) {
      final uvSets = ((mesh['extras'] as Map?)?['uvSets'] as Map?) ?? const {};
      for (final p in (mesh['primitives'] as List).cast<Map>()) {
        final index = p['material'] as int?;
        if (index == null) continue;
        final m = materials[index] as Map;
        final name = m['name'] as String;
        if (out.containsKey(name)) continue;
        final attrs = (p['attributes'] as Map).keys.toSet();
        out[name] = _read(m, attrs, uvSets, images, textures, dir);
      }
    }
    return out;
  }

  static TtMaterial _read(
    Map m,
    Set<Object?> attrs,
    Map uvSets,
    List images,
    List textures,
    String dir,
  ) {
    final ex = (m['extras'] as Map?) ?? const {};
    final tt = (ex['telltale'] as Map?) ?? const {};
    final tx = ((ex['textures'] as Map?) ?? const {}).cast<String, Object?>();
    String? abs(Object? rel) => rel is String ? _join(dir, rel) : null;
    Map<String, Object?>? sidecar(String? png) {
      if (png == null) return null;
      final f = File('${png.substring(0, png.length - 4)}.json');
      return f.existsSync()
          ? jsonDecode(f.readAsStringSync()) as Map<String, Object?>
          : null;
    }

    final lightmapUvSet = (uvSets['lightmap'] as num?)?.toInt();
    final lightmapTexture = abs(tx['lightmap']);
    // A lightmap texture without lightmap UVs can't be sampled (never from
    // another UV set blindly): light it unlightmapped and name it.
    final lightmap = lightmapUvSet == null ? null : lightmapTexture;
    String? diffuse, diffuseFile;
    final bct =
        (m['pbrMetallicRoughness'] as Map?)?['baseColorTexture'] as Map?;
    if (bct != null) {
      final src = (textures[bct['index'] as int] as Map)['source'] as int;
      final png = abs((images[src] as Map)['uri']);
      final side = sidecar(png);
      diffuseFile = png == null ? null : '${_stem(png)}.d3dtx';
      diffuse = side?['name'] as String? ?? diffuseFile;
    }
    final alphaMode = (tt['mAlphaMode'] as num?)?.toInt() ?? 0;
    final flags = (tt['mFlags'] as num?)?.toInt() ?? 0;
    final sphere = (tt['mBoundingSphere'] as Map?) ?? const {};
    final c = (sphere['mCenter'] as List?)?.cast<num>() ?? const [0, 0, 0];
    Vector4 color(Object? v, Vector4 d) => v is List
        ? Vector4(
            (v[0] as num).toDouble(),
            (v[1] as num).toDouble(),
            (v[2] as num).toDouble(),
            (v[3] as num).toDouble(),
          )
        : d;
    return TtMaterial._(
      name: m['name'] as String,
      family: lightmap != null
          ? Family.lightmapped
          : attrs.contains('JOINTS_0')
          ? Family.skinned
          : Family.vertexLit,
      alphaMode: alphaMode,
      flags: flags,
      diffuseTexture: diffuse,
      diffuseFile: diffuseFile,
      lightmap: lightmap,
      lightmapScale:
          (sidecar(lightmap)?['hdrLightmapScale'] as num?)?.toDouble() ?? 1,
      lightmapUvSet: lightmapUvSet,
      emissive: abs(tx['emissive']),
      vertexColor: attrs.contains('COLOR_0'),
      diffuseColor: color(tt['mDiffuseColor'], Vector4(1, 1, 1, 1)),
      ambientColor: color(tt['mAmbientColor'], Vector4(0, 0, 0, 1)),
      receiveShadowIntensity:
          (tt['mReceiveShadowIntensity'] as num?)?.toDouble() ?? -1,
      sphereCenter: Vector3(c[0].toDouble(), c[1].toDouble(), c[2].toDouble()),
      sphereRadius: (sphere['mRadius'] as num?)?.toDouble() ?? 0,
      specularColor: color(tt['mSpecularColor'], Vector4(0, 0, 0, 1)),
      specularPower: (tt['mSpecularPower'] as num?)?.toDouble() ?? 0,
      reflectivity: (tt['mfReflectivity'] as num?)?.toDouble() ?? 0,
      glowIntensity: (tt['mGlowIntensity'] as num?)?.toDouble() ?? 0,
      outline: OutlineMaterial(
        color: color(tt['mToonOutlineColor'], Vector4(0, 0, 0, 1)),
        invertColor: color(tt['mToonOutlineInvertColor'], Vector4(0, 0, 0, 1)),
        size: (tt['mToonOutlineSize'] as num?)?.toDouble() ?? 0,
        minZ: (tt['mToonMinZConstOutlineSize'] as num?)?.toDouble() ?? 0,
        maxZ: (tt['mToonMaxZConstOutlineSize'] as num?)?.toDouble() ?? 0,
      ),
      outlineHull: tt['outlineHull'] == true,
      unsupported: [
        if (alphaMode < 0 || alphaMode > 4) 'alpha mode $alphaMode',
        if (lightmapTexture != null && lightmapUvSet == null)
          'lightmap without lightmap UVs',
        if (tx.containsKey('normal')) 'normal map',
        if (tx.containsKey('detail')) 'detail map',
        if (tx.containsKey('environment')) 'environment map',
      ],
    );
  }
}

String _stem(String path) {
  final f = path.split('/').last;
  final dot = f.lastIndexOf('.');
  return dot < 0 ? f : f.substring(0, dot);
}

/// [rel] against [dir], with `..` collapsed.
String _join(String dir, String rel) {
  final parts = [...dir.split('/'), ...rel.split('/')];
  final out = <String>[];
  for (final p in parts) {
    if (p == '..' && out.isNotEmpty && out.last != '..') {
      out.removeLast();
    } else if (p != '.') {
      out.add(p);
    }
  }
  return out.join('/');
}
