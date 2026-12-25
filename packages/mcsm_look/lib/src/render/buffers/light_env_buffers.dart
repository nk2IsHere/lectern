import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../builder/lamp_budget.dart' show LampShare;
import '../constant_block.dart';
import '../lighting/light_env.dart';
import '../lighting/light_env_model.dart';

/// A point or spot light's shadow as the frame's shadow pass places it
/// (formats/s2/lighting.md "BufferLightEnvData"): its layer in the moment
/// array (0xff none), its atlas viewport (scale, offset) and its shadow
/// matrices, row-vector 4 × 4 row-major: one for a spot, four tetrahedral
/// faces for a point ([spotShadowMatrix], [pointShadowMatrices]).
class LightShadow {
  const LightShadow({
    required this.layer,
    required this.scale,
    required this.offsetX,
    required this.offsetY,
    required this.matrices,
    this.gobo = -1,
  });
  final int layer;
  final double scale, offsetX, offsetY;
  final List<double> matrices;

  /// The gobo's layer in the gobo array, -1 for none.
  final int gobo;
}

/// The key light's shadow cascades (formats/s2/lighting.md
/// "BufferLightEnv"): per cascade a row-vector 4 × 4 matrix (row-major),
/// the atlas viewport (offset x, offset y, scale) and the moment-array
/// layer; and the fade and range distances, which the exe divides by a
/// camera distance ([distanceUnit]).
class KeyShadow {
  const KeyShadow({
    required this.matrices,
    required this.viewports,
    required this.layers,
    this.fadeDistance = 0,
    this.maxDistance = 0,
    this.distanceUnit = 1,
  });

  /// Cascades the frame has not fitted: identity matrices, full viewports,
  /// layers 0…n − 1 and no range, as the treasure room's key light has them
  /// under `LightEnv Shadow Max Distance` 0. [ORACLE2]
  /// One per count, unmodifiable (perf: eleven lists per frame).
  factory KeyShadow.unfitted([int cascades = 4]) =>
      _unfitted[cascades] ??= KeyShadow(
        matrices: List.unmodifiable([
          for (var j = 0; j < cascades; j++)
            List<double>.unmodifiable(<double>[
              1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, //
            ]),
        ]),
        viewports: List.unmodifiable([
          for (var j = 0; j < cascades; j++)
            List<double>.unmodifiable(<double>[0, 0, 1]),
        ]),
        layers: List.unmodifiable([for (var j = 0; j < cascades; j++) j]),
      );

  static final _unfitted = <int, KeyShadow>{};

  final List<List<double>> matrices, viewports;
  final List<int> layers;
  final double fadeDistance, maxDistance, distanceUnit;
}

/// BufferLightEnvData_High: the listed lights' records at their slots
/// (position and radius, direction and cone, colour, shadow placement,
/// shadow matrices). [shadows] gives a light's shadow by name; scalars the
/// exe leaves alone (unused slots, a point light's direction) stay zero. A look
/// gives the scene's own lamps a [tint],
/// the roots of its factors.
Uint8List lightEnvDataHigh(
  Map<String, BufferMember> members,
  LightFrame frame, {
  Map<String, LightShadow> shadows = const {},
  Uint32List? into,
  List<double>? tint,
}) {
  // Into [into] when it fits (zeroed first), the caller's scratch.
  final n = blockSize(members);
  final out = into != null && into.length == n
      ? (into..fillRange(0, n, 0))
      : Uint32List(n);
  final f = Float32List.view(out.buffer);
  final pos = members['sLightEnvPositionData']!.offset;
  final dir = members['sLightEnvDirectionData']!.offset;
  final col = members['sLightEnvColorData']!.offset;
  final vp = members['sLightEnvShadowViewportData']!.offset;
  final mat = members['sLightEnvShadowMatrixData']!.offset;
  for (final rec in frame.records) {
    final l = rec.light, s = rec.slot * 4;
    final spot = l.type == LightType.spot;
    final sign = spot && frame.mode == 0 ? -1.0 : 1.0;
    f.setAll(pos + s, l.position);
    out[pos + s + 3] =
        floatToHalf(ucrt.r32(ucrt.r32(1 / l.radius) * sign)) |
        floatToHalf(l.falloff) << 16;
    final gamma = ucrt.r32(1.1);
    var r = ucrt.powf(l.colour[0], gamma);
    var g = ucrt.powf(l.colour[1], gamma);
    var b = ucrt.powf(l.colour[2], gamma);
    var lit = ucrt.r32(l.intensity * l.dimmer);
    if (tint != null && l is! LampShare && l.groups & 1 != 0) {
      // The shader squares the colour, whose bytes end at 1. What is above that
      // goes into the strength.
      r *= tint[0];
      g *= tint[1];
      b *= tint[2];
      var most = r > g ? r : g;
      if (b > most) most = b;
      if (most > 1) {
        r /= most;
        g /= most;
        b /= most;
        lit *= most * most;
      }
    }
    out[col + s] =
        _byte(r) |
        _byte(g) << 8 |
        _byte(b) << 16 |
        _byte(ucrt.r32(l.opacity * l.dimmer)) << 24;
    out[col + s + 1] =
        _byte(l.nprThresholds[0]) |
        _byte(l.nprThresholds[1]) << 8 |
        _byte(l.nprThresholds[2]) << 16 |
        _byte(l.nprBanding) << 24;
    out[col + s + 2] =
        floatToHalf(ucrt.r32(lit * l.diffuse)) |
        floatToHalf(ucrt.r32(lit * l.specular)) << 16;
    final a = ucrt.r32(1 / ucrt.r32(l.wrap + 1));
    out[col + s + 3] = floatToHalf(a) | floatToHalf(ucrt.r32(a * l.wrap)) << 16;
    if (spot) {
      final d = lightDirection(l.axisZ);
      f.setAll(dir + s, d);
      final cosInner = ucrt.cosf(ucrt.r32(l.innerAngle * 0.5));
      final cosOuter = ucrt.cosf(ucrt.r32(l.outerAngle * 0.5));
      var edge = ucrt.r32(cosInner - _epsilon);
      if (!(ucrt.r32(cosOuter - edge) >= 0)) edge = cosOuter;
      out[dir + s + 3] =
          floatToHalf(edge) |
          floatToHalf(ucrt.r32(1 / ucrt.r32(cosInner - edge))) << 16;
    } else if (l.column case final way?) {
      // A column's own values are where a spot light has its cone. Its colour
      // has no strength, which leaves it out for every other program.
      f.setAll(dir + s, way);
      out[dir + s + 3] =
          floatToHalf(ucrt.r32(1 / l.columnReach)) | floatToHalf(lit) << 16;
      out[col + s + 2] = 0;
      out[pos + s + 3] = floatToHalf(ucrt.r32(1 / l.radius));
    }
    _shadow(out, vp + s, mat + rec.slot * 8, l, frame, shadows[l.name]);
  }
  return out.buffer.asUint8List(0, n * 4);
}

/// One light's shadow placement word row and, for a shadowed or gobo
/// light, its matrices packed as halves.
void _shadow(
  Uint32List out,
  int at,
  int m,
  EnvLight l,
  LightFrame frame,
  LightShadow? s,
) {
  final modulated = lightShadowed(l, false)
      ? ucrt.r32(
          (frame.mode - 2 >= 0 && frame.mode - 2 <= 1 ? 2.0 : 10.0) *
              l.shadowModulated,
        )
      : 0.0;
  final shadowed = s != null && s.layer & 0xff != 0xff;
  final gobo = s?.gobo ?? -1;
  final layer = l.mobility == LightMobility.stationary
      ? l.shadowLayers[frame.quality] & 0xff
      : 0xff;
  int hbao;
  if (shadowed) {
    final sc = _u16(s.scale);
    out[at] = sc | sc << 16;
    out[at + 1] = _u16(s.offsetX) | _u16(s.offsetY) << 16;
    hbao = l.hbao == 1 ? 1 : 0;
  } else {
    hbao = l.hbao != 2 ? 1 : 0;
  }
  if (s != null && (shadowed || gobo >= 0)) {
    final x = s.matrices;
    if (l.type == LightType.spot) {
      _rows(out, m, x, 0, 0, 0, 1);
      _rows(out, m + 4, x, 0, 2, 0, 3);
    } else {
      _rows(out, m, x, 0, 2, 16, 2);
      _rows(out, m + 4, x, 32, 2, 48, 2);
    }
  }
  final open = shadowed ? (l.shadowOpen * 255).round() & 0xff : 0;
  out[at + 2] =
      (shadowed ? s.layer & 0xff : 0xff) | (gobo & 0xff) << 8 | open << 16;
  out[at + 3] = layer | hbao << 8 | floatToHalf(modulated) << 16;
}

/// Packs column [c0] of the matrix at [b0] and column [c1] of the one at
/// [b1] (row-major floats) as eight halves into four words.
void _rows(
  Uint32List out,
  int at,
  List<double> x,
  int b0,
  int c0,
  int b1,
  int c1,
) {
  for (var k = 0; k < 4; k++) {
    out[at + k] =
        floatToHalf(_rowValue(x, b0, c0, b1, c1, 2 * k)) |
        floatToHalf(_rowValue(x, b0, c0, b1, c1, 2 * k + 1)) << 16;
  }
}

/// The [i]th of the eight values that [_rows] packs. The first four are
/// column [c0] of the matrix at [b0], the last four column [c1] of the one at
/// [b1].
@pragma('vm:prefer-inline')
double _rowValue(List<double> x, int b0, int c0, int b1, int c1, int i) =>
    i < 4 ? x[b0 + i * 4 + c0] : x[b1 + (i - 4) * 4 + c1];

/// BufferLightEnv for light group [group] in light-env view [view]:
/// [variant] 1 or 2 with the group's key light and the mask of all listed
/// lights (1, flagged in the tile word) or of those not Static (2), 0 the
/// group's base buffer without a key light or lights. [cameraY] is the
/// camera's world height the fog's density is taken at; [keyShadow] the
/// key light's cascades, used when the key light casts a shadow (Shadow
/// Type not 0).
///
/// Members the exe leaves holding earlier bytes are written as zero: the
/// tile word's last three scalars; without a key light the modulated
/// intensity, the fade and range distances and the cascade viewports; with
/// a key light but no cascades the range distance and the viewports.
Uint8List lightEnvBuffer(
  Map<String, BufferMember> members,
  LightFrame frame, {
  required int group,
  int view = 0,
  int variant = 1,
  required double cameraY,
  KeyShadow? keyShadow,
  bool scratch = false,
}) {
  final b = scratch ? ConstantBlock.scratch(members) : ConstantBlock(members);
  final key = variant == 0 || group >= keyLightGroups
      ? -1
      : frame.keyOf[view][group];
  final l = key >= 0 ? frame.keyLights[key] : null;
  if (l != null && l.flags & 7 == 7) {
    final gamma = ucrt.r32(2.2);
    b.put3(
      'sLightEnvKeyColor',
      ucrt.powf(l.colour[0], gamma),
      ucrt.powf(l.colour[1], gamma),
      ucrt.powf(l.colour[2], gamma),
    );
    final lit = ucrt.r32(l.intensity * l.dimmer);
    b.put('sLightEnvKeyDiffuseIntensity', ucrt.r32(lit * l.diffuse));
    b.put('sLightEnvKeySpecularIntensity', ucrt.r32(lit * l.specular));
    final a = ucrt.r32(1 / ucrt.r32(l.wrap + 1));
    b.put2('sLightEnvKeyWrap', a, ucrt.r32(a * l.wrap));
    b.put('sLightEnvKeyOpacity', _unit(ucrt.r32(l.opacity * l.dimmer)));
    final dir = frame.keyDirections[key];
    b.put3('sLightEnvKeyDirection', -dir[0], -dir[1], -dir[2]);
    b.put(
      'sLightEnvKeyShadowModulatedIntensity',
      lightShadowed(l, false)
          ? ucrt.r32(
              (frame.mode - 2 >= 0 && frame.mode - 2 <= 1 ? 2.0 : 10.0) *
                  l.shadowModulated,
            )
          : 0.0,
    );
    b.set('sLightEnvKeyNPRBandThresholds', l.nprThresholds);
    b.put('sLightEnvKeyNPRBanding', _unit(l.nprBanding));
    if (keyShadow != null && l.shadowType != 0) {
      var layers = 0;
      for (var j = 0; j < keyShadow.matrices.length; j++) {
        final x = keyShadow.matrices[j];
        for (var c = 0; c < 3; c++) {
          b.put4(
            'sLightEnvKeyShadowMatrices',
            x[c],
            x[4 + c],
            x[8 + c],
            x[12 + c],
            element: j * 3 + c,
          );
        }
        final v = keyShadow.viewports[j];
        b.put4(
          'sLightEnvKeyShadowViewports',
          v[2],
          v[2],
          v[0],
          v[1],
          element: j,
        );
        layers |= (keyShadow.layers[j] & 0xff) << (6 * j);
      }
      final unit = ucrt.r32(1 / keyShadow.distanceUnit);
      final fade = ucrt.r32(unit * keyShadow.fadeDistance);
      final start = ucrt.r32(fade * _fadeStart);
      final scale = ucrt.r32(1 / ucrt.r32(fade - start));
      b.put('sLightEnvKeyShadowFadeScale', scale);
      b.putBits('sLightEnvKeyShadowFadeBias', _negMul(scale, start));
      b.put(
        'sLightEnvKeyShadowMaxDistance',
        ucrt.r32(unit * keyShadow.maxDistance),
      );
      b.putBits('sLightEnvKeyShadowArrayIndices', layers | 0x80000000);
      b.put('sKeyLightHBAOParam', l.hbao == 1 ? 1.0 : 0.0);
    } else {
      b.put('sKeyLightHBAOParam', l.hbao != 2 ? 1.0 : 0.0);
    }
  }
  final env = group < lightGroupCount ? frame.environment[group] : null;
  if (env != null && env.flags & 2 != 0) {
    final gamma = ucrt.r32(2.2);
    b.put3(
      'sLightEnvFogColor',
      ucrt.powf(env.fogColour[0], gamma),
      ucrt.powf(env.fogColour[1], gamma),
      ucrt.powf(env.fogColour[2], gamma),
    );
    b.put('sLightEnvFogStartDistance', env.fogStart);
    b.put('sLightEnvFogMinOpacity', _unit(ucrt.r32(1 - env.fogMaxOpacity)));
    final falloff = ucrt.r32(_percent * env.fogHeightFalloff);
    b.put('sLightEnvFogHeightFalloff', falloff);
    var e = -ucrt.r32(ucrt.r32(cameraY - env.fogHeight) * falloff);
    if (!(e - -110 >= 0)) e = -110;
    if (e - 110 >= 0) e = 110;
    b.put(
      'sLightEnvFogDensity',
      ucrt.r32(ucrt.powf(2, e) * ucrt.r32(_percent * env.fogDensity)),
    );
  } else {
    b.put('sLightEnvFogMinOpacity', 1);
    b.put('sLightEnvFogHeightFalloff', _noFalloff);
  }
  b.put(
    'sLightEnvEnlightenIntensity',
    group < lightGroupCount ? frame.lightGroup[group]?.enlighten ?? 1.0 : 1.0,
  );
  final v = variant == 0 ? 0 : view;
  final tile = ((v * 8 + 8) & 0x78) | group | (variant == 1 ? 0x80 : 0);
  b.put('sLightGroupTileIndices', ucrt.r32(tile.toDouble() * _inv255));
  if (variant != 0 && group < keyLightGroups) {
    final mask = (variant == 1 ? frame.maskAll : frame.maskMoving)[view][group];
    b.setBits('sLightEnvValidLightMask', mask);
  }
  b.putBits('sLightEnvCount', frame.records.length);
  b.putBits('sLightEnvGridDepthSliceCount', 16);
  b.putBits('sLightEnvGridLog2TileSize', 5);
  return b.bytes;
}

/// BufferLightAmbient for light group [group]: its ambient light's first
/// four coefficients per colour channel, band 0 then x, y, z.
/// [scratch]: into [ConstantBlock.scratch].
Uint8List lightAmbientBuffer(
  Map<String, BufferMember> members,
  LightFrame frame,
  int group, {
  bool scratch = false,
}) {
  final b = scratch ? ConstantBlock.scratch(members) : ConstantBlock(members);
  final sh = frame.ambient[group];
  for (var i = 0; i < 3; i++) {
    b.put4(_ambientNames[i], sh[i], sh[12 + i], sh[4 + i], sh[8 + i]);
  }
  return b.bytes;
}

const _ambientNames = [
  'sLightAmbientSHR',
  'sLightAmbientSHG',
  'sLightAmbientSHB',
];

/// Converts [v] to a half as the exe packs its halves. Rounds to nearest
/// even, overflows to infinity, gives a NaN 0x7fff with the NaN's sign and
/// takes the hardware's five-bit shift count for the smallest values.
int floatToHalf(double v) {
  final bits = ucrt.f32Bits(v);
  final sign = (bits >> 16) & 0x8000;
  final abs = bits & 0x7fffffff;
  if (abs > 0x477fe000) {
    final nan = abs & 0x7f800000 == 0x7f800000 && abs & 0x7fffff != 0;
    return (nan ? 0x7fff : 0x7c00) | sign;
  }
  int e;
  if (abs < 0x38800000) {
    final shift = (0x71 - (abs >> 23)) & 31;
    e = ((abs & 0x7fffff) | 0x800000) >> shift;
  } else {
    e = (abs + 0xc8000000) & 0xffffffff;
  }
  return ((((e + 0xfff) & 0xffffffff) + ((e >> 13) & 1)) >> 13) & 0x7fff | sign;
}

/// A spot light's shadow matrix as the treasure room's records show it:
/// the light's axes with the cone's cotangent and 0.5 offsets to atlas
/// space, depth from the shadow near clip (at least 0.2) to the radius,
/// relative to the light's position. The exe builds it through its camera
/// code, which is not traced. [INF]
List<double> spotShadowMatrix(EnvLight l) {
  final x = lightDirection(l.axisX), y = lightDirection(l.axisY);
  final z = lightDirection(l.axisZ);
  final cot = 1 / _tan(l.outerAngle * 0.5);
  final near = l.shadowNearClip - 0.2 >= 0 ? l.shadowNearClip : 0.2;
  final far = l.radius;
  final a = far / (far - near), b = -near * far / (far - near);
  return [
    for (var i = 0; i < 3; i++) ...[
      -0.5 * cot * x[i] + 0.5 * z[i],
      -0.5 * cot * y[i] + 0.5 * z[i],
      a * z[i],
      z[i],
    ],
    0,
    0,
    b,
    0,
  ];
}

/// A point light's four tetrahedral face matrices as far as the shader
/// reads them (the depth column): each face's axis, 27.37° off the
/// horizontal, turned about the vertical by 0, π, −π/2 and π/2 with the
/// float sine and cosine (whose cos(π/2) leaves the halves' subnormal
/// residues the exe's have), scaled to the shadow near clip (at least 0.2)
/// and radius. The exe builds them through its camera code. [INF]
List<double> pointShadowMatrices(EnvLight l) {
  final near = l.shadowNearClip - 0.2 >= 0 ? l.shadowNearClip : 0.2;
  final far = l.radius;
  final a = ucrt.r32(far / ucrt.r32(far - near)),
      b = ucrt.r32(-ucrt.r32(near * far) / ucrt.r32(far - near));
  final tilt = ucrt.r32(27.36780516 * 0.017453292519943295);
  final s = ucrt.sinf(tilt), c = ucrt.cosf(tilt);
  final pi = ucrt.r32(3.141592653589793), halfPi = ucrt.r32(1.5707963267948966);
  final out = <double>[];
  for (final (y, turn) in [(-s, 0.0), (-s, pi), (s, -halfPi), (s, halfPi)]) {
    final sin = ucrt.sinf(turn), cos = ucrt.cosf(turn);
    final d = [
      ucrt.r32(ucrt.r32(0 * cos) + ucrt.r32(c * sin)),
      y,
      ucrt.r32(ucrt.r32(-0.0 * sin) + ucrt.r32(c * cos)),
    ];
    final m = List<double>.filled(16, 0);
    for (var i = 0; i < 3; i++) {
      m[i * 4 + 2] = ucrt.r32(a * d[i]);
    }
    m[14] = b;
    out.addAll(m);
  }
  return out;
}

double _tan(double x) => ucrt.tanf(ucrt.r32(x));

/// v × 255 clamped to [0, 255] and truncated, as a byte.
int _byte(double v) {
  var x = ucrt.r32(v * 255);
  if (!(x >= 0)) x = 0;
  if (x - 255 >= 0) x = 255;
  return x.toInt();
}

/// v clamped to [0, 1] × 65535, truncated.
int _u16(double v) {
  var x = v >= 0 ? v : 0.0;
  if (x - 1 >= 0) x = 1;
  return ucrt.r32(x * 65535).toInt();
}

double _unit(double v) {
  var x = v >= 0 ? v : 0.0;
  if (x - 1 >= 0) x = 1;
  return x;
}

/// −(a × b) as the exe's SSE computes it: an invalid product (∞ × 0) is
/// the x86 default NaN, negative, so its negation is the positive quiet NaN.
int _negMul(double a, double b) {
  final p = ucrt.r32(a * b);
  final bits = p.isNaN && !a.isNaN && !b.isNaN ? 0xffc00000 : ucrt.f32Bits(p);
  return bits ^ 0x80000000;
}

const _epsilon = 9.999999974752427e-07;
final _fadeStart = ucrt.r32(0.9);
final _percent = ucrt.r32(0.01);
final _noFalloff = ucrt.f32FromBits(0x38d1b717); // 1e-4
final _inv255 = ucrt.f32FromBits(0x3b808081);
