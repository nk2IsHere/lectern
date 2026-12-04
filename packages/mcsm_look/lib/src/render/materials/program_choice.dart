import 'package:prismarine_frame/prismarine_frame.dart';

import '../shader_index.dart';
import 't3_material.dart';

part '../tables/program_tables.g.dart';

/// Static feature bits (formats/s2/shaders.md "Features").
const skinningOn = 1 << 1;
const skinningCompute = 1 << 3;
const lgtTexture = 1 << 4;
const allowHbao = 1 << 8;

/// Dynamic feature bits (bit 52 + n of a program's features is bit n here).
const rimLight = 1 << 0;
const envLighting = 1 << 3;
const cinLighting = 1 << 4;
const envKeyLight = 1 << 5;
const envKeyLightShadow = 1 << 6;
const enlTexture = 1 << 9;
const glowOutput = 1 << 10;
const meshShadowCascade = 1 << 14;
const alphaTest = 1 << 17;
const programVarAlpha = 1 << 18;
const lineDepthAlphaTest = 1 << 28;
const _fetches = 0x7 << 21;

/// The level the exe's renderer runs at (its render-feature level is 9,
/// which it maps to 1) and the PC platform bit. [formats/s2/shaders.md]
const renderLevel = 1;
const pcPlatformBit = 2;

/// The effect whose programs draw a material pass of [passType]; pass types
/// 1, 2 and 5 share one CRC across pre-Z, shadow map and G-buffer, matched
/// to them in that order. Types 11 and 12 have no programs.
int? passEffect(int passType) => switch (passType) {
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
int staticRequest({
  bool skinned = false,
  bool lightmapped = false,
  bool hbao = true,
}) =>
    (skinned ? skinningOn | skinningCompute : 0) |
    (lightmapped ? lgtTexture : 0) |
    (hbao ? allowHbao : 0);

/// The dynamic features a draw asks for before the effect's rules trim
/// them: what the agent's light environment grants ([lightBits]: env
/// lighting, key light and its shadow, 2× and 3× environments), what the
/// pass adds ([passBits], e.g. MESH_SHADOW_CASCADE), the blend mode's alpha
/// test and variable alpha, and the line depth alpha test of translucent
/// draws while NPR lines are on.
/// [formats/s2/frame.md] [ORACLE2 ep201 Treasure Room Intro]
int dynamicRequest({
  int lightBits = 0,
  int passBits = 0,
  int blendMode = 0,
  bool translucent = false,
  bool lines = true,
}) =>
    lightBits |
    passBits |
    (_alphaTestModes.contains(blendMode) ? alphaTest : 0) |
    (_varAlphaModes.contains(blendMode) ? programVarAlpha : 0) |
    (translucent && lines ? lineDepthAlphaTest : 0);

const _alphaTestModes = {2, 3, 4, 10, 11, 12, 13, 14};
const _varAlphaModes = {1, 2, 8, 9, 10};

/// Whether a draw is translucent: a blend mode other than opaque (0) and
/// alpha test (3), a set `Render Constant Alpha`, or `Render Force As
/// Alpha`. [formats/s2/frame.md]
bool drawsTranslucent(
  int blendMode, {
  bool constantAlpha = false,
  bool forceAlpha = false,
}) => (blendMode != 0 && blendMode != 3) || constantAlpha || forceAlpha;

/// The dynamic features a material instance allows: all but those its light
/// model excludes, the rim light unless `Material - Light Rim Enable`, the
/// buffer fetches unless its shader inputs ask for them (bit 16), and glow
/// output unless it glows ([glows], else the slot's). Light models 0–11 are
/// Unlit, VertexLit, Diffuse, Phong, PhongGloss, Toon, two PBS, Cloth, Hair,
/// Skin, Hybrid Cloth. [formats/s2/shaders.md]
int materialAllowedDynamic(
  MaterialSlot slot, {
  int lightModel = 3,
  bool rimEnabled = false,
  bool? glows,
}) {
  var m = ~_lightModelExcluded[lightModel.clamp(0, 11)] & 0xffffffff;
  if (!rimEnabled) m &= ~rimLight;
  if (slot.shaderInputs[0] & 0x10000 == 0) m &= ~_fetches;
  if (!(glows ?? slot.glows)) m &= ~glowOutput;
  return m;
}

const _lightModelExcluded = [3, 3, 3, 3, 0, 3, 1, 1, 1, 1, 1, 1];

/// Trims [dynamicBits] as the exe's program lookup does before it hashes
/// them: each static and requested dynamic feature adds the dynamic bits it
/// implies, the effect's mask for the quality applies, then each remaining
/// bit drops whose feature the quality, the platform or the level excludes,
/// or whose required static bits are missing or excluded ones present.
/// [formats/s2/shaders.md]
int normalizeDynamic(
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
int normalizeStatic(int effect, int staticBits, {int quality = 0}) {
  var s = staticBits & _effects[effect].$1[quality];
  for (var b = 0; b < 52; b++) {
    if (s >> b & 1 != 0 && !_featureOk(b, s, quality)) s &= ~(1 << b);
  }
  return s;
}

bool _featureOk(int f, int staticBits, int quality) {
  final (req, exc, _, q, plat, lo, hi) = _features[f];
  if (q >> quality & 1 != 0 || plat >> pcPlatformBit & 1 != 0) return false;
  if (staticBits & req != req || staticBits & exc != 0) return false;
  if (lo >= 0 && renderLevel < lo) return false;
  if (hi >= 0 && renderLevel > hi) return false;
  return true;
}

/// A draw's program: its key, the program (null when the slice has none in
/// the family) and whether the exact key exists.
class ProgramChoice {
  const ProgramChoice(this.key, this.program, this.exact);
  final ProgramKey key;
  final Program? program;
  final bool exact;
}

/// The program a material pass draws with: the pass's effect and CRC, the
/// trimmed static and dynamic bits, quality [quality]. When the slice lacks
/// that exact key (the exe would skip the draw), the family member with the
/// most of the asked dynamic bits and no others stands in, so a draw never
/// goes without a program while its family has one.
ProgramChoice? chooseProgram(
  ShaderIndex index,
  MaterialSlot slot,
  int passType, {
  required int staticRequest,
  required int dynamicRequest,
  int allowedDynamic = 0xffffffff,
  int quality = 0,
  int blendMode = 0,
}) {
  final effect = passEffect(passType);
  final pass = slot.pass(passType, blendMode: blendMode);
  if (effect == null || pass == null) return null;
  final s = normalizeStatic(effect, staticRequest, quality: quality);
  final d = normalizeDynamic(
    effect,
    s,
    dynamicRequest & allowedDynamic,
    quality: quality,
  );
  final family = _family(index, effect, pass.crc, quality);
  final key = ProgramKey(effect, s, d, pass.crc, quality);
  final exact = family['$s/$d'];
  if (exact != null) return ProgramChoice(key, exact, true);
  Program? best;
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
  return ProgramChoice(key, best, false);
}

int _bits(int v) {
  var n = 0;
  for (var x = v; x != 0; x &= x - 1) {
    n++;
  }
  return n;
}

final _families = Expando<Map<String, Map<String, Program>>>();

/// The programs of one (effect, CRC, quality) by "static/dynamic".
Map<String, Program> _family(
  ShaderIndex index,
  int effect,
  String crc,
  int quality,
) {
  final all = _families[index] ??= () {
    final m = <String, Map<String, Program>>{};
    for (final p in index.programs.values) {
      final k = p.key;
      (m['${k.effect}/${symbolHex(k.crc)}/${k.quality}'] ??=
              {})['${k.staticBits}/${k.dynamicBits}'] =
          p;
    }
    return m;
  }();
  return all['$effect/$crc/$quality'] ?? const {};
}

/// The draw state a mesh draw of [effect] takes (formats/s2/shaders.md
/// "Draw states"), in Direct3D 11 terms with the exe's reversed depth: the
/// main pass tests equal against the pre-Z depth when opaque and
/// greater-equal when translucent, writing depth only with
/// [blendDepthWrite] (formats/s2/frame.md "Render 3D Alpha's depth
/// pre-draw"); pre-Z and G-buffer write it with greater-equal, shadow maps
/// with less-equal. A double-sided draw (`Material - Double Sided` or the
/// batch's usage bit 4) culls nothing, a [mirrored] one front faces. A
/// translucent draw blends target 0 by its blend mode and a glowing one
/// target 1 alike with alpha masked off, an add (5) all of target 1, alpha
/// one/one in both; an opaque glowing draw writes target 1 whole; the main
/// pass tests depth only with [depthTest]. [ORACLE2 ep201 Treasure Room]
DrawState meshDrawState(
  int effect, {
  int blendMode = 0,
  bool translucent = false,
  bool blendDepthWrite = false,
  bool doubleSided = false,
  bool mirrored = false,
  bool glows = false,
  bool depthTest = true,
  Stencil? stencil,
}) {
  final cull = doubleSided
      ? 'none'
      : mirrored
      ? 'front'
      : 'back';
  switch (effect) {
    case 0:
      if (!translucent) {
        return DrawState(
          cull: cull,
          depthTest: depthTest,
          depthWrite: false,
          depthFunc: 'equal',
          stencil: stencil,
          blends: [
            const Blend(),
            Blend(writeMask: glows ? 0xf : 0),
          ],
        );
      }
      final f = _blendFactors(blendMode);
      // An add blends alpha one/one too; the other modes leave alpha zero.
      final a = blendMode == 5 ? f : _alphaZero;
      return DrawState(
        cull: cull,
        depthTest: depthTest,
        // Direct3D 11 writes no depth with the test off.
        depthWrite: blendDepthWrite && depthTest,
        depthFunc: 'greaterEqual',
        stencil: stencil,
        blends: [
          Blend(enabled: true, color: f, alpha: a),
          blendMode == 5
              ? Blend(enabled: true, color: f, alpha: a)
              : glows
              ? Blend(enabled: true, color: f, alpha: _alphaZero, writeMask: 7)
              : const Blend(writeMask: 0),
        ],
      );
    case 12:
      return DrawState(cull: cull, depthFunc: 'lessEqual', stencil: stencil);
    case 11:
      // SceneForceLinearDepth: untested, writing its target whole.
      // [ORACLE2 ep204 Admin Cabin, the windows' draw: depth off, no blend]
      // alloc: once per culling
      return _forceDepthStates[cull] ??= DrawState(
        cull: cull,
        depthTest: false,
        depthWrite: false,
        depthFunc: 'always',
        blends: const [Blend()],
      );
    default:
      return DrawState(
        cull: cull,
        depthFunc: 'greaterEqual',
        blends: effect == 13 ? const [Blend()] : const [],
        stencil: stencil,
      );
  }
}

const _alphaZero = ['zero', 'zero', 'add'];

/// SceneForceLinearDepth's states by culling, one object each.
// alloc: once per culling
final _forceDepthStates = <String, DrawState>{};

/// The state of `Render 3D Alpha`'s depth pre-draw in the main pass: the
/// translucent draw's culling and depth test, writing depth (reversed,
/// greater-equal) and no colour (formats/s2/frame.md "Render 3D Alpha's
/// depth pre-draw"); one object per form, as kept draws compare states by
/// identity.
DrawState depthPreDrawState({
  bool doubleSided = false,
  bool mirrored = false,
  bool depthTest = true,
}) {
  final cull = doubleSided
      ? 0
      : mirrored
      ? 1
      : 2;
  // alloc: once per form
  return _preDrawStates[cull * 2 + (depthTest ? 1 : 0)] ??= DrawState(
    cull: const ['none', 'front', 'back'][cull],
    depthTest: depthTest,
    depthWrite: depthTest,
    depthFunc: 'greaterEqual',
    blends: const [Blend(writeMask: 0), Blend(writeMask: 0)],
  );
}

final _preDrawStates = List<DrawState?>.filled(6, null);

/// The colour blend factors of blend mode [mode] (a particle bucket's too).
List<String> blendFactors(int mode) => _blendFactors(mode);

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
