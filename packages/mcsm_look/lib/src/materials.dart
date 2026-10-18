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
    this.diffuseClampU = false,
    this.diffuseClampV = false,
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
    this.diffuseTextureAlphaMode = -1,
    this.environment,
    this.normalMap,
    this.bumpHeight = 0,
  });

  /// The environment map (mesh texture slot 3, absolute PNG path): ENV_TEXTURE
  /// binds it to sampler slot 20 sReflectionMap and adds
  /// `env(R.xy·(0.5, −0.5) + 0.5).rgb · env(uv).a · sMaterialSpecularIntensity`
  /// (programs 1360–1504, ps 645/655/716/723, 2720+ lightmapped).
  final String? environment;

  /// The normal map (slot 2, absolute PNG path; BUMP_TEXTURE, sampler slot 16
  /// sNormalMap), drawn only when the set has tangents (vs 294).
  final String? normalMap;

  /// mfBumpHeight (sMaterialBumpDepth = mfBumpHeight × the instance's +0xac
  /// (1) × 2.6, S2 §5).
  final double bumpHeight;

  /// The diffuse T3Texture's mAlphaMode (the slice sidecar's `alphaMode`;
  /// −1 unknown, 0 eTxNoAlpha): with 0, modes 1–3 draw opaque unless the
  /// alpha is forced or the set has eFlagVertexAlpha ([drawAlphaMode]).
  final int diffuseTextureAlphaMode;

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

  /// mAlphaMode: 0 opaque, 1 alpha blend, 2–4 alpha test, 5 add, 8 alpha
  /// add (docs/formats/visual.md "Blending in display space and alpha
  /// modes").
  final int alphaMode;
  final int flags;
  bool get alphaTest => alphaMode >= 2 && alphaMode <= 4;

  /// Drawn on the alpha path (depth-sorted, no depth write, not a shadow
  /// receiver, not in the glow mask): alpha blend, or [additive].
  bool get blend => alphaMode == 1 || additive;

  /// Modes 5 (add) and 8 (alpha add) share one blend state, SRCALPHA/ONE
  /// with op ADD [EXE 0x4f67a0: jump table 0x4f6eec sends both to 0x4f6c04].
  /// Mode 5 has no VAR_ALPHA unless the draw's alpha is forced, so its pixel
  /// shader writes alpha 1 and the draw is a plain add ([varAlpha]).
  bool get additive => alphaMode == 5 || alphaMode == 8;

  /// Whether the draw's program has VAR_ALPHA (template bit 0x400, set by
  /// 0x4f6f90 for modes 1, 2 and 8–10): the pixel shader writes tex.a ·
  /// vertex alpha (Mesh ps 82), else 1 (ps 12). 0x4f6360 maps 5 to 8 when
  /// the agent's alpha is forced ([alphaForced]: AgentLook.alphaForced).
  bool varAlpha({required bool alphaForced}) => switch (alphaMode) {
    1 || 2 || 8 || 9 || 10 => true,
    5 => alphaForced,
    _ => false,
  };

  /// The diffuse texture's `.d3dtx` name (the light-group key).
  final String? diffuseTexture;

  /// The diffuse texture's file as the slice converted it: [diffuseTexture]
  /// is the texture's stored name, which can differ (ui_inventory_icon.d3dtx
  /// stores ui_useIcon; a gender set's skM1_jesseMale stores skM1_jesse).
  final String? diffuseFile;

  /// Whether the diffuse texture clamps U / V: its T3Texture sampler state
  /// (sidecar `wrapU`/`wrapV`; bits 0–3 / 4–7, 0 clamp, 1 wrap), which the
  /// exe's sampler apply 0x67def0 sets as D3DSAMP_ADDRESSU/V through the
  /// table 0xdd3aa8. False (wrap) without a sidecar.
  final bool diffuseClampU, diffuseClampV;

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
    var diffuseAlpha = -1;
    var clampU = false, clampV = false;
    final bct =
        (m['pbrMetallicRoughness'] as Map?)?['baseColorTexture'] as Map?;
    if (bct != null) {
      final src = (textures[bct['index'] as int] as Map)['source'] as int;
      final png = abs((images[src] as Map)['uri']);
      final side = sidecar(png);
      diffuseFile = png == null ? null : '${_stem(png)}.d3dtx';
      diffuse = side?['name'] as String? ?? diffuseFile;
      diffuseAlpha = (side?['alphaMode'] as num?)?.toInt() ?? -1;
      clampU = side?['wrapU'] == 'clamp';
      clampV = side?['wrapV'] == 'clamp';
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
      diffuseClampU: clampU,
      diffuseClampV: clampV,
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
      diffuseTextureAlphaMode: diffuseAlpha,
      environment: abs(tx['environment']),
      normalMap: attrs.contains('TANGENT') ? abs(tx['normal']) : null,
      bumpHeight: (tt['mfBumpHeight'] as num?)?.toDouble() ?? 0,
      unsupported: [
        if (alphaMode < 0 || (alphaMode > 5 && alphaMode != 8))
          'alpha mode $alphaMode',
        if (lightmapTexture != null && lightmapUvSet == null)
          'lightmap without lightmap UVs',
        if (tx.containsKey('normal') && !attrs.contains('TANGENT'))
          'normal map without tangents',
        if (tx.containsKey('normal') && tx.containsKey('environment'))
          'normal and environment maps together (no such S1 program)',
        if (tx.containsKey('detail')) 'detail map',
      ],
    );
  }
}

/// The alpha mode a set draws with this frame, as the mesh draw builder
/// picks it [EXE 0x6a1fa0–0x6a2107]: the diffuse texture instance's `- Alpha
/// Mode` key when ≥ 0, else the set's mAlphaMode; then 0x4f6360(mode,
/// forced): with the draw's alpha [forced] (AgentLook.alphaForced) −1 and 0
/// become 1 and 5 becomes 8, otherwise −1 becomes 0; then modes 1–3 draw
/// opaque (0) when the alpha isn't forced, the set lacks eFlagVertexAlpha
/// (0x400) and the diffuse texture's mAlphaMode is 0 (eTxNoAlpha).
int drawAlphaMode(TtMaterial tt, {int instanceMode = -1, bool forced = false}) {
  var mode = instanceMode >= 0 ? instanceMode : tt.alphaMode;
  if (mode >= -1) {
    if (mode <= 0) {
      mode = forced ? 1 : 0;
    } else if (mode == 5 && forced) {
      mode = 8;
    }
  }
  if (!forced &&
      tt.flags & 0x400 == 0 &&
      tt.diffuseTextureAlphaMode == 0 &&
      mode >= 1 &&
      mode <= 3) {
    mode = 0;
  }
  return mode;
}

/// How a TtMesh draw blends for an alpha [mode] ([drawAlphaMode]): 5 and 8
/// add (SRCALPHA/ONE), 1 blends (SRCALPHA/INVSRCALPHA), the rest draw on
/// the opaque path (2–4 with the alpha test). Mode 2 (blend + test), 6/7
/// (multiply) and 9/10 are drawn as before (opaque path, named unsupported
/// where they occur).
enum DrawBlend { opaque, blend, add }

DrawBlend drawBlendOf(int mode) => switch (mode) {
  5 || 8 => DrawBlend.add,
  1 => DrawBlend.blend,
  _ => DrawBlend.opaque,
};

/// Whether a draw with alpha [mode] has VAR_ALPHA (template bit 0x400, set
/// by 0x4f6f90 for modes 1, 2 and 8–10): its pixel shader writes tex.a ·
/// vertex alpha (Mesh ps 82), else 1 (ps 12).
bool modeHasVarAlpha(int mode) => switch (mode) {
  1 || 2 || 8 || 9 || 10 => true,
  _ => false,
};

/// Whether a draw with alpha [mode] alpha-tests (modes 2–4).
bool modeAlphaTests(int mode) => mode >= 2 && mode <= 4;

String _stem(String path) {
  final f = path.split(RegExp(r'[/\\]')).last;
  final dot = f.lastIndexOf('.');
  return dot < 0 ? f : f.substring(0, dot);
}

/// [rel] against [dir], with `..` collapsed.
String _join(String dir, String rel) {
  final sep = RegExp(r'[/\\]');
  final parts = [...dir.split(sep), ...rel.split(sep)];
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
