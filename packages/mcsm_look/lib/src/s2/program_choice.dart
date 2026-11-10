import 'frame_plan.dart';
import 'material_s2.dart';
import 'shader_index.dart';

part 'program_tables_s2.g.dart';

/// Static feature bits (formats/s2/shaders.md "Features").
const s2SkinningOn = 1 << 1;
const s2SkinningCompute = 1 << 3;
const s2LgtTexture = 1 << 4;
const s2AllowHbao = 1 << 8;

/// Dynamic feature bits (bit 52 + n of a program's features is bit n here).
const s2RimLight = 1 << 0;
const s2EnvLighting = 1 << 3;
const s2CinLighting = 1 << 4;
const s2EnvKeyLight = 1 << 5;
const s2EnvKeyLightShadow = 1 << 6;
const s2GlowOutput = 1 << 10;
const s2MeshShadowCascade = 1 << 14;
const s2AlphaTest = 1 << 17;
const s2VarAlpha = 1 << 18;
const s2LineDepthAlphaTest = 1 << 28;
const _fetches = 0x7 << 21;

/// The level the exe's renderer runs at (its render-feature level is 9,
/// which it maps to 1) and the PC platform bit. [formats/s2/shaders.md]
const s2RenderLevel = 1;
const s2Platform = 2;

/// The effect whose programs draw a material pass of [passType]; pass types
/// 1, 2 and 5 share one CRC across pre-Z, shadow map and G-buffer, matched
/// to them in that order. Types 11 and 12 have no programs.
int? s2PassEffect(int passType) => switch (passType) {
  0 => 0,
  1 => 9,
  2 => 12,
  3 => 14,
  5 => 13,
  6 => 16,
  7 => 11,
  8 => 153,
  9 => 7,
  10 => 8,
  _ => null,
};

/// The static features a mesh asks for: skinning (compute at quality 0),
/// the scene lightmap when its mesh has an entry, HBAO.
int s2StaticRequest({
  bool skinned = false,
  bool lightmapped = false,
  bool hbao = true,
}) =>
    (skinned ? s2SkinningOn | s2SkinningCompute : 0) |
    (lightmapped ? s2LgtTexture : 0) |
    (hbao ? s2AllowHbao : 0);

/// The dynamic features a draw asks for before the effect's rules trim
/// them: what the agent's light environment grants ([lightBits]: env
/// lighting, key light and its shadow, 2× and 3× environments), what the
/// pass adds ([passBits], e.g. MESH_SHADOW_CASCADE), the blend mode's alpha
/// test and variable alpha, and the line depth alpha test of translucent
/// draws while NPR lines are on.
/// [formats/s2/frame.md] [ORACLE2 ep201 Treasure Room Intro]
int s2DynamicRequest({
  int lightBits = 0,
  int passBits = 0,
  int blendMode = 0,
  bool translucent = false,
  bool lines = true,
}) =>
    lightBits |
    passBits |
    (_alphaTestModes.contains(blendMode) ? s2AlphaTest : 0) |
    (_varAlphaModes.contains(blendMode) ? s2VarAlpha : 0) |
    (translucent && lines ? s2LineDepthAlphaTest : 0);

const _alphaTestModes = {2, 3, 4, 10, 11, 12, 13, 14};
const _varAlphaModes = {1, 2, 8, 9, 10};

/// Whether a draw is translucent: a blend mode other than opaque (0) and
/// alpha test (3), a set `Render Constant Alpha`, or `Render Force As
/// Alpha`. [formats/s2/frame.md]
bool s2Translucent(
  int blendMode, {
  bool constantAlpha = false,
  bool forceAlpha = false,
}) => (blendMode != 0 && blendMode != 3) || constantAlpha || forceAlpha;

/// The dynamic features a material instance allows: all but those its light
/// model excludes, the rim light unless `Material - Light Rim Enable`, the
/// buffer fetches unless its shader inputs ask for them (bit 16), and glow
/// output unless it glows. Light models 0–11: Unlit, VertexLit, Diffuse,
/// Phong, PhongGloss, Toon, two PBS, Cloth, Hair, Skin, Hybrid Cloth.
/// [formats/s2/shaders.md]
int s2MaterialAllowedDynamic(
  S2MaterialSlot slot, {
  int lightModel = 3,
  bool rimEnabled = false,
}) {
  var m = ~_lightModelExcluded[lightModel.clamp(0, 11)] & 0xffffffff;
  if (!rimEnabled) m &= ~s2RimLight;
  if (slot.shaderInputs[0] & 0x10000 == 0) m &= ~_fetches;
  if (!slot.glows) m &= ~s2GlowOutput;
  return m;
}

const _lightModelExcluded = [3, 3, 3, 3, 0, 3, 1, 1, 1, 1, 1, 1];

/// Trims [dynamicBits] as the exe's program lookup does before it hashes
/// them: each static and requested dynamic feature adds the dynamic bits it
/// implies, the effect's mask for the quality applies, then each remaining
/// bit drops whose feature the quality, the platform or the level excludes,
/// or whose required static bits are missing or excluded ones present.
/// [formats/s2/shaders.md]
int s2NormalizeDynamic(
  int effect,
  int staticBits,
  int dynamicBits, {
  int quality = 0,
}) {
  var d = dynamicBits;
  for (var b = 0; b < 52; b++) {
    if (staticBits >> b & 1 != 0) d |= _features[b].$3;
  }
  for (var b = 0; b < 31; b++) {
    if (dynamicBits >> b & 1 != 0) d |= _features[52 + b].$3;
  }
  d &= _effects[effect].$2[quality];
  for (var b = 0; b < 31; b++) {
    if (d >> b & 1 != 0 && !_featureOk(52 + b, staticBits, quality)) {
      d &= ~(1 << b);
    }
  }
  return d;
}

/// The same rules on static bits: the effect's static mask for the quality,
/// then each feature's quality, platform, level and static requirements.
int s2NormalizeStatic(int effect, int staticBits, {int quality = 0}) {
  var s = staticBits & _effects[effect].$1[quality];
  for (var b = 0; b < 52; b++) {
    if (s >> b & 1 != 0 && !_featureOk(b, s, quality)) s &= ~(1 << b);
  }
  return s;
}

bool _featureOk(int f, int staticBits, int quality) {
  final (req, exc, _, q, plat, lo, hi) = _features[f];
  if (q >> quality & 1 != 0 || plat >> s2Platform & 1 != 0) return false;
  if (staticBits & req != req || staticBits & exc != 0) return false;
  if (lo >= 0 && s2RenderLevel < lo) return false;
  if (hi >= 0 && s2RenderLevel > hi) return false;
  return true;
}

/// A draw's program: its key, the program (null when the slice has none in
/// the family) and whether the exact key exists.
class S2ProgramChoice {
  const S2ProgramChoice(this.key, this.program, this.exact);
  final S2ProgramKey key;
  final S2Program? program;
  final bool exact;
}

/// The program a material pass draws with: the pass's effect and CRC, the
/// trimmed static and dynamic bits, quality [quality]. When the slice lacks
/// that exact key (the exe would skip the draw), the family member with the
/// most of the asked dynamic bits and no others stands in, so a draw never
/// goes without a program while its family has one.
S2ProgramChoice? s2ChooseProgram(
  S2ShaderIndex index,
  S2MaterialSlot slot,
  int passType, {
  required int staticRequest,
  required int dynamicRequest,
  int allowedDynamic = 0xffffffff,
  int quality = 0,
  int blendMode = 0,
}) {
  final effect = s2PassEffect(passType);
  final pass = slot.pass(passType, blendMode: blendMode);
  if (effect == null || pass == null) return null;
  final s = s2NormalizeStatic(effect, staticRequest, quality: quality);
  final d = s2NormalizeDynamic(
    effect,
    s,
    dynamicRequest & allowedDynamic,
    quality: quality,
  );
  final family = _family(index, effect, pass.crc, quality);
  final key = S2ProgramKey(effect, s, d, pass.crc, quality);
  final exact = family['$s/$d'];
  if (exact != null) return S2ProgramChoice(key, exact, true);
  S2Program? best;
  var bestScore = -1;
  for (final p in family.values) {
    final k = p.key;
    if (k.dynamicBits & ~d != 0 || k.staticBits & ~s != 0) continue;
    final score = _bits(k.staticBits & s) * 64 + _bits(k.dynamicBits & d);
    if (score > bestScore) {
      best = p;
      bestScore = score;
    }
  }
  return S2ProgramChoice(key, best, false);
}

int _bits(int v) {
  var n = 0;
  for (var x = v; x != 0; x &= x - 1) {
    n++;
  }
  return n;
}

final _families = Expando<Map<String, Map<String, S2Program>>>();

/// The programs of one (effect, CRC, quality) by "static/dynamic".
Map<String, S2Program> _family(
  S2ShaderIndex index,
  int effect,
  String crc,
  int quality,
) {
  final all = _families[index] ??= () {
    final m = <String, Map<String, S2Program>>{};
    for (final p in index.programs.values) {
      final k = p.key;
      (m['${k.effect}/${s2Hex64(k.crc)}/${k.quality}'] ??=
              {})['${k.staticBits}/${k.dynamicBits}'] =
          p;
    }
    return m;
  }();
  return all['$effect/$crc/$quality'] ?? const {};
}

/// The draw state a mesh draw of [effect] takes (formats/s2/shaders.md
/// "Draw states"), in Direct3D 11 terms with the exe's reversed depth:
/// the main pass tests equal against the pre-Z depth when opaque and
/// greater-equal when translucent, writing none; pre-Z and G-buffer write
/// depth with greater-equal; shadow maps with less-equal. A double-sided
/// draw (the material's `Material - Double Sided`, or its batch's usage bit
/// 4) draws without culling, a [mirrored] one (a negative render scale)
/// culls front faces. A translucent draw blends target 0 by its blend mode
/// and, when its material glows, target 1 by the same with alpha masked
/// off, and an add (5) blends all of target 1 as it does target 0, alpha
/// one/one in both; an opaque glowing draw writes target 1 whole; the main
/// pass tests depth only with [depthTest]. [ORACLE2 ep201 Treasure Room Intro]
S2DrawState s2MeshDrawState(
  int effect, {
  int blendMode = 0,
  bool translucent = false,
  bool doubleSided = false,
  bool mirrored = false,
  bool glows = false,
  bool depthTest = true,
  S2Stencil? stencil,
}) {
  final cull = doubleSided
      ? 'none'
      : mirrored
      ? 'front'
      : 'back';
  switch (effect) {
    case 0:
      if (!translucent) {
        return S2DrawState(
          cull: cull,
          depthTest: depthTest,
          depthWrite: false,
          depthFunc: 'equal',
          stencil: stencil,
          blends: [
            const S2Blend(),
            S2Blend(writeMask: glows ? 0xf : 0),
          ],
        );
      }
      final f = _blendFactors(blendMode);
      // An add blends alpha one/one too; the other modes leave alpha zero.
      final a = blendMode == 5 ? f : _alphaZero;
      return S2DrawState(
        cull: cull,
        depthTest: depthTest,
        depthWrite: false,
        depthFunc: 'greaterEqual',
        stencil: stencil,
        blends: [
          S2Blend(enabled: true, color: f, alpha: a),
          blendMode == 5
              ? S2Blend(enabled: true, color: f, alpha: a)
              : glows
              ? S2Blend(
                  enabled: true,
                  color: f,
                  alpha: _alphaZero,
                  writeMask: 7,
                )
              : const S2Blend(writeMask: 0),
        ],
      );
    case 12:
      return S2DrawState(cull: cull, depthFunc: 'lessEqual', stencil: stencil);
    default:
      return S2DrawState(
        cull: cull,
        depthFunc: 'greaterEqual',
        blends: effect == 13 ? const [S2Blend()] : const [],
        stencil: stencil,
      );
  }
}

const _alphaZero = ['zero', 'zero', 'add'];

/// The colour blend factors of blend mode [mode] (a particle bucket's too).
List<String> s2BlendFactors(int mode) => _blendFactors(mode);

/// Colour blend of a translucent blend mode: S1's table (formats/telltale/
/// visual/materials.md "Blend states") but for add (5), which the oracle
/// draws one/one.
List<String> _blendFactors(int mode) => switch (mode) {
  5 => const ['one', 'one', 'add'],
  8 || 11 || 12 => const ['srcAlpha', 'one', 'add'],
  6 || 13 || 14 => const ['dstColor', 'zero', 'add'],
  7 => const ['zero', 'invSrcColor', 'add'],
  9 => const ['srcAlpha', 'one', 'revSubtract'],
  _ => const ['srcAlpha', 'invSrcAlpha', 'add'],
};
