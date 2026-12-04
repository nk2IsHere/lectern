import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:vector_math/vector_math.dart';

import '../frame/glb_source.dart';
import 'outline.dart';

/// Which shading path a Telltale mesh material takes
/// (formats/telltale/visual/shading.md "The Mesh effect's lighting").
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
    this.localTransform,
    this.detail,
    this.detailTexture,
    this.detailUvSet,
  });

  /// The detail map (mesh texture slot 4, absolute PNG path; DETAIL_TEXTURE,
  /// sampler sDetailMap), [detailTexture] its `.d3dtx` name (its texture
  /// instance's keys), [detailUvSet] the glTF TEXCOORD set of the detail UV
  /// (slot 10). Only the Ep105–108 shader packs have DETAIL_TEXTURE
  /// programs, and only the enchanted items (the warp glint), the Ep108 halo
  /// portal and twinkling star dome use it; none has an environment or
  /// normal map or a lightmap with it. The pixel shader lerps the diffuse
  /// texel toward the detail texel by detail.a · sDetailAlpha before the
  /// diffuse colour multiplies it; the alpha stays the diffuse's
  /// (formats/telltale/visual/materials.md "Detail maps").
  final String? detail, detailTexture;
  final int? detailUvSet;

  /// The D3DMesh local transform palette entry this set is drawn through
  /// (`mLocalTransformPaletteIndex` ≥ 0), or null: the set is placed by
  /// [LocalTransformEntry] instead of the agent's rotation.
  final LocalTransformEntry? localTransform;

  /// The environment map (mesh texture slot 3, absolute PNG path): ENV_TEXTURE
  /// binds it to sampler slot 20 sReflectionMap and adds
  /// `env(R.xy·(0.5, −0.5) + 0.5).rgb · env(uv).a · sMaterialSpecularIntensity`
  /// (programs 1360–1504, ps 645/655/716/723, 2720+ lightmapped).
  final String? environment;

  /// The normal map (slot 2, absolute PNG path; BUMP_TEXTURE, sampler slot 16
  /// sNormalMap), drawn only when the set has tangents (vs 294).
  final String? normalMap;

  /// mfBumpHeight (sMaterialBumpDepth = mfBumpHeight × the instance's +0xac
  /// (1) × 2.6).
  final double bumpHeight;

  /// The diffuse T3Texture's mAlphaMode (the slice sidecar's `alphaMode`;
  /// −1 unknown, 0 eTxNoAlpha): with 0, modes 1–3 draw opaque unless the
  /// alpha is forced or the set has eFlagVertexAlpha ([drawAlphaMode]).
  final int diffuseTextureAlphaMode;

  /// mSpecularColor, mSpecularPower, mfReflectivity.
  final Vector4 specularColor;
  final double specularPower, reflectivity;

  /// `mGlowIntensity`: the glow mask's g (0: no glow).
  final double glowIntensity;

  /// The set's outline constants; drawn when the flags
  /// have bits 20 and 21, on the set's hull primitive.
  final OutlineMaterial outline;

  /// This is the hull primitive's copy (the converter's `outlineHull`).
  final bool outlineHull;

  final String name;
  final Family family;

  /// mAlphaMode: 0 opaque, 1 alpha blend, 2–4 alpha test, 5 add, 8 alpha
  /// add (formats/telltale/visual/materials.md "Blending in display space
  /// and alpha modes").
  final int alphaMode;
  final int flags;
  bool get alphaTest => modeAlphaTests(alphaMode);

  /// Drawn on the alpha path (depth-sorted, no depth write, not a shadow
  /// receiver, not in the glow mask): alpha blend, or [additive].
  bool get blend => alphaMode == 1 || additive;

  /// Modes 5 (add) and 8 (alpha add) share one blend state, SRCALPHA/ONE
  /// with op ADD (formats/telltale/visual/materials.md "Blend states").
  /// Mode 5 has no VAR_ALPHA unless the draw's alpha is forced, so its pixel
  /// shader writes alpha 1 and the draw is a plain add ([varAlpha]).
  bool get additive => alphaMode == 5 || alphaMode == 8;

  /// Whether the draw's program has VAR_ALPHA (template bit 0x400, for modes
  /// 1, 2 and 8–10): the pixel shader writes tex.a · vertex alpha (Mesh
  /// ps 82), else 1 (ps 12). Mode 5 becomes 8 when the agent's alpha is
  /// forced ([alphaForced]: AgentLook.alphaForced; formats/telltale/visual/
  /// materials.md "Modes 5 and 8 (add) and VAR_ALPHA").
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
  /// exe sets as D3DSAMP_ADDRESSU/V (formats/telltale/visual/textures.md
  /// "Address modes"). False (wrap) without a sidecar.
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

  /// Features this material needs that the look doesn't draw (named
  /// warnings).
  final List<String> unsupported;

  /// Every material in [glbPath] by its glTF name (`<mesh>.d3dmesh#<i>`).
  static Map<String, TtMaterial> readGlb(String glbPath) =>
      fromGlb(GlbSource.read(glbPath));

  /// [readGlb] of a GLB already open.
  static Map<String, TtMaterial> fromGlb(GlbSource glb) {
    final j = glb.json;
    final dir = File(glb.file.diskPath).parent.path;
    final images = (j['images'] as List?) ?? const [];
    final textures = (j['textures'] as List?) ?? const [];
    final materials = (j['materials'] as List?) ?? const [];
    final out = <String, TtMaterial>{};
    for (final mesh in ((j['meshes'] as List?) ?? const []).cast<Map>()) {
      final uvSets = ((mesh['extras'] as Map?)?['uvSets'] as Map?) ?? const {};
      final palettes =
          ((mesh['extras'] as Map?)?['localTransformPalettes'] as List?) ??
          const [];
      for (final p in (mesh['primitives'] as List).cast<Map>()) {
        final index = p['material'] as int?;
        if (index == null) continue;
        final m = materials[index] as Map;
        final name = m['name'] as String;
        if (out.containsKey(name)) continue;
        final attrs = (p['attributes'] as Map).keys.toSet();
        out[name] = _read(
          m,
          attrs,
          uvSets,
          images,
          textures,
          dir,
          palettes,
          glb.file,
        );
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
    List palettes,
    GameFile glb,
  ) {
    final ex = (m['extras'] as Map?) ?? const {};
    final tt = (ex['telltale'] as Map?) ?? const {};
    final tx = ((ex['textures'] as Map?) ?? const {}).cast<String, Object?>();
    String? abs(Object? rel) => rel is String ? _join(dir, rel) : null;
    Map<String, Object?>? sidecar(String? png) {
      if (png == null) return null;
      final side = '${png.substring(0, png.length - 4)}.json';
      final f = File(side);
      if (f.existsSync()) {
        return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
      }
      return _overlaySidecar(glb, side);
    }

    final lightmapUvSet = (uvSets['lightmap'] as num?)?.toInt();
    final detailUvSet = (uvSets['detail'] as num?)?.toInt();
    final detailPng = abs(tx['detail']);
    // A detail map shares TtMesh's one extra sampler with the environment
    // and normal maps (no S1 program has DETAIL_TEXTURE with either) and is
    // read at its own UV set.
    final hasSurfaceMap =
        tx['environment'] != null ||
        (attrs.contains('TANGENT') && tx['normal'] != null);
    final detail = detailUvSet == null || hasSurfaceMap ? null : detailPng;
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
    final palette = (tt['mLocalTransformPaletteIndex'] as num?)?.toInt() ?? -1;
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
      // A set with a normal map and an environment map (the Ep104 swamp's
      // obj_waterFarlandsSwamp) draws BUMP_TEXTURE only: no S1 program has
      // both, and in the exe swapping the set's environment texture changes
      // no pixel while swapping its normal map changes the water [ORACLE
      // ep104 farlandsSwamp cs_Enter_11].
      environment: attrs.contains('TANGENT') && tx['normal'] != null
          ? null
          : abs(tx['environment']),
      normalMap: attrs.contains('TANGENT') ? abs(tx['normal']) : null,
      bumpHeight: (tt['mfBumpHeight'] as num?)?.toDouble() ?? 0,
      detail: detail,
      detailTexture: detail == null
          ? null
          : sidecar(detail)?['name'] as String? ?? '${_stem(detail)}.d3dtx',
      detailUvSet: detail == null ? null : detailUvSet,
      localTransform: palette < 0
          ? null
          : LocalTransformEntry._read(
              palettes,
              palette,
              (tt['localTransformEntry'] as num?)?.toInt() ?? 0,
            ),
      unsupported: [
        if (alphaMode < 0 || alphaMode > 14) 'alpha mode $alphaMode',
        if (lightmapTexture != null && lightmapUvSet == null)
          'lightmap without lightmap UVs',
        if (tx.containsKey('normal') && !attrs.contains('TANGENT'))
          'normal map without tangents',
        if (detailPng != null && detail == null)
          detailUvSet == null
              ? 'detail map without detail UVs'
              : 'detail map with an environment or normal map',
      ],
    );
  }
}

/// The alpha mode a set draws with this frame, as the mesh draw builder
/// picks it (formats/telltale/visual/materials.md "Alpha mode"): the diffuse
/// texture instance's `- Alpha Mode` key when ≥ 0, else the set's
/// mAlphaMode; with the draw's alpha [forced] (AgentLook.alphaForced) −1 and
/// 0 become 1 and 5 becomes 8, otherwise −1 becomes 0; then modes 1–3 draw
/// opaque (0) when the alpha isn't forced, the set lacks eFlagVertexAlpha
/// (0x400) and the diffuse texture's mAlphaMode is 0 (eTxNoAlpha).
int drawAlphaMode(TtMaterial tt, {int instanceMode = -1, bool forced = false}) {
  var mode = _mappedAlphaMode(tt, instanceMode, forced);
  if (!forced &&
      tt.flags & 0x400 == 0 &&
      tt.diffuseTextureAlphaMode == 0 &&
      mode >= 1 &&
      mode <= 3) {
    mode = 0;
  }
  return mode;
}

/// The set's alpha mode after the forced-alpha mapping (before the demotion
/// of modes 1–3).
int _mappedAlphaMode(TtMaterial tt, int instanceMode, bool forced) {
  var mode = instanceMode >= 0 ? instanceMode : tt.alphaMode;
  if (mode >= -1) {
    if (mode <= 0) {
      mode = forced ? 1 : 0;
    } else if (mode == 5 && forced) {
      mode = 8;
    }
  }
  return mode;
}

/// Whether a set draws in the alpha pass (Main_Alpha: sorted by Render Layer
/// then depth, z-write per effDWA, not in the G-buffer) rather than the
/// opaque one (formats/telltale/visual/materials.md "The alpha-path flag"):
/// its mode after the forced-alpha mapping, before the demotion of modes
/// 1–3, is neither 0 nor 3; or the agent's alpha-path flag is up
/// ([agentAlphaPath], AgentLook.alphaPath: `Render Constant Alpha` set, RO
/// +0x470, ≥ 0 even at 1; or `Render Force As Alpha`, RO +0x346). The blend
/// state still follows [drawAlphaMode]: a mode-0 draw on the alpha path
/// blends nothing (alpha 1). So the Ep103 Witherstorm (Force As Alpha,
/// Render Layer −2) draws after the clouds (alpha, −5) whatever their depth.
bool drawsOnAlphaPath(
  TtMaterial tt, {
  int instanceMode = -1,
  bool forced = false,
  bool agentAlphaPath = false,
}) {
  final mode = _mappedAlphaMode(tt, instanceMode, forced);
  return (mode != 0 && mode != 3) || agentAlphaPath;
}

/// How a TtMesh draw blends for an alpha [mode] ([drawAlphaMode]), as the
/// mesh pass's blend state sets it (formats/telltale/visual/materials.md
/// "Blend states"):
/// - 1, 2, 10 SRCALPHA/INVSRCALPHA ([DrawBlend.blend]);
/// - 5, 8, 11, 12 SRCALPHA/ONE ([DrawBlend.add]);
/// - 6, 13, 14 DESTCOLOR/ZERO ([DrawBlend.multiply]);
/// - 7 ZERO/INVSRCCOLOR ([DrawBlend.invMultiply]);
/// - 9 REVSUBTRACT SRCALPHA/ONE ([DrawBlend.subtract]);
/// - 0, 3, 4 and anything else no blending ([DrawBlend.opaque]).
/// Modes 2–4 and 10–14 also carry a fixed-function alpha test, but the mesh
/// draw builder turns it off, so only the shader's ALPHA_TEST
/// ([modeAlphaTests]) cuts.
enum DrawBlend { opaque, blend, add, multiply, invMultiply, subtract }

DrawBlend drawBlendOf(int mode) => switch (mode) {
  1 || 2 || 10 => DrawBlend.blend,
  5 || 8 || 11 || 12 => DrawBlend.add,
  6 || 13 || 14 => DrawBlend.multiply,
  7 => DrawBlend.invMultiply,
  9 => DrawBlend.subtract,
  _ => DrawBlend.opaque,
};

/// Whether a draw with alpha [mode] has VAR_ALPHA (template bit 0x400, for
/// modes 1, 2 and 8–10): its pixel shader writes tex.a · vertex alpha (Mesh
/// ps 82), else 1 (ps 12).
bool modeHasVarAlpha(int mode) => switch (mode) {
  1 || 2 || 8 || 9 || 10 => true,
  _ => false,
};

/// Whether a draw with alpha [mode] alpha-tests: the shader's ALPHA_TEST
/// (template bit 0x200, for modes 2–4 and 11–14; formats/telltale/visual/
/// materials.md "Modes 5 and 8 (add) and VAR_ALPHA").
bool modeAlphaTests(int mode) =>
    (mode >= 2 && mode <= 4) || (mode >= 11 && mode <= 14);

String _stem(String path) {
  final f = path.split(RegExp(r'[/\\]')).last;
  final dot = f.lastIndexOf('.');
  return dot < 0 ? f : f.substring(0, dot);
}

// alloc-cold: a GLB's texture sidecar, read once with its material.
/// The sidecar at [side], a path in the folder of the overlay that holds
/// [glb], as that overlay reads it through the overlays beneath. A season
/// may hold the texture of an episode's mesh. Null without one.
Map<String, Object?>? _overlaySidecar(GameFile glb, String side) {
  final overlay = File(File(glb.diskPath).parent.path).parent.path;
  if (!side.startsWith('$overlay/')) return null;
  final f = sliceGameFile(overlay, side.substring(overlay.length + 1));
  return f == null
      ? null
      : jsonDecode(f.readAsString()) as Map<String, Object?>;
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

/// One `D3DMesh::LocalTransformEntry` (the mesh's `extras.
/// localTransformPalettes`, Telltale frame): the exe builds the set's
/// matrix from it every frame (formats/telltale/visual/meshes.md "How the
/// exe draws a local-transform palette set"). Type 0 (the only one S1 uses)
/// faces the
/// camera: the vertex goes to `p + g·(R_face·(axis ⊙ v) + R·t)` with p, R
/// the agent node's world position and rotation, g its Render Global Scale,
/// axis its Render Axis Scale, t the entry's translation and R_face =
/// q_cam · q(180° about Y); the entry's rotation is not read. Types 1 and 2
/// are untraced; other types take the entry's transform as the set's local
/// transform.
class LocalTransformEntry {
  const LocalTransformEntry({
    required this.cameraFacing,
    required this.rotation,
    required this.translation,
  });

  final int cameraFacing;

  /// Quaternion (x, y, z, w) and translation, Telltale frame.
  final Vector4 rotation;
  final Vector3 translation;

  /// The palette's entry, or (slices converted before the palettes were
  /// carried) the type-0 identity entry every single-entry palette in S1
  /// has (fx_haloWitherstormStageB, fx_haloEndermanA).
  static LocalTransformEntry _read(List palettes, int palette, int entry) {
    if (palette < palettes.length) {
      final p = palettes[palette] as List;
      if (entry < p.length) {
        final e = p[entry] as Map;
        final r = (e['rotation'] as List).cast<num>();
        final t = (e['translation'] as List).cast<num>();
        return LocalTransformEntry(
          cameraFacing: (e['cameraFacing'] as num).toInt(),
          rotation: Vector4(
            r[0].toDouble(),
            r[1].toDouble(),
            r[2].toDouble(),
            r[3].toDouble(),
          ),
          translation: Vector3(
            t[0].toDouble(),
            t[1].toDouble(),
            t[2].toDouble(),
          ),
        );
      }
    }
    return LocalTransformEntry(
      cameraFacing: 0,
      rotation: Vector4(0, 0, 0, 1),
      translation: Vector3.zero(),
    );
  }
}
