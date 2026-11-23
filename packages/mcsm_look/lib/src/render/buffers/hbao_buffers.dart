import 'package:mcsm_math/ucrt.dart' as ucrt;
import 'package:prismarine_kept/prismarine_kept.dart';

import '../constant_block.dart';

double _f(double x) => ucrt.r32(x);

/// The HBAO settings the frame runs with: "Render - HBAO Platform Preset"
/// 1–2 and 4–7 replace the individual "Render - HBAO …" settings with fixed
/// sets, 3 turns HBAO off, other values keep them (formats/s2/frame.md
/// "HBAO").
class HbaoSettings {
  const HbaoSettings({
    required this.quality,
    required this.deinterleaving,
    required this.resolution,
    required this.normals,
    required this.blurQuality,
    required this.blurDownsampled,
  });

  /// FX_HBAOLowest… to Highest… (0–4); 3, 4, 6, 8, 8 directions.
  final int quality;

  /// 0 none, 1 2×2 layers, 2 4×4 layers.
  final int deinterleaving;

  /// 0 full, 1 half, 2 quarter size.
  final int resolution;
  final int normals, blurQuality;
  final bool blurDownsampled;

  /// The settings [prefs] give, or null when the preset turns HBAO off.
  static HbaoSettings? of(RenderPrefs prefs) => switch (prefs.hbaoPreset) {
    3 => null,
    1 || 2 => const HbaoSettings(
      quality: 2,
      deinterleaving: 0,
      resolution: 1,
      normals: 0,
      blurQuality: 2,
      blurDownsampled: true,
    ),
    4 => const HbaoSettings(
      quality: 1,
      deinterleaving: 1,
      resolution: 2,
      normals: 1,
      blurQuality: 2,
      blurDownsampled: true,
    ),
    5 => const HbaoSettings(
      quality: 2,
      deinterleaving: 2,
      resolution: 1,
      normals: 0,
      blurQuality: 2,
      blurDownsampled: false,
    ),
    6 => const HbaoSettings(
      quality: 3,
      deinterleaving: 2,
      resolution: 1,
      normals: 0,
      blurQuality: 3,
      blurDownsampled: false,
    ),
    7 => const HbaoSettings(
      quality: 4,
      deinterleaving: 2,
      resolution: 0,
      normals: 0,
      blurQuality: 3,
      blurDownsampled: false,
    ),
    _ => HbaoSettings(
      quality: prefs.hbaoQuality,
      deinterleaving: prefs.hbaoDeinterleaving,
      resolution: prefs.hbaoResolution,
      normals: prefs.hbaoNormals,
      blurQuality: prefs.hbaoBlurQuality,
      blurDownsampled: prefs.hbaoBlurDownsampled != 0,
    ),
  };

  /// BufferCamera's sHBAOBufferParams scale of the render size, by which
  /// the main pass finds its texel in the AO result: the inverse of the
  /// AO resolution's divisor [prefs] run with (full size at preset 7, half
  /// at 5 and 6, as the exe's main pass reads it; 0.5 with HBAO off, the
  /// cleared target's half size), over the size the AO works at
  /// (RenderPrefs.hbaoWork). Reads the preset's resolution without making
  /// settings (per frame). (formats/s2/frame.md "HBAO")
  static double scaleOf(RenderPrefs prefs) =>
      _scaleOf(prefs) / prefs.hbaoWorkDivisor;

  static double _scaleOf(RenderPrefs prefs) =>
      switch (switch (prefs.hbaoPreset) {
        3 || 1 || 2 || 5 || 6 => 1,
        4 => 2,
        7 => 0,
        _ => prefs.hbaoResolution,
      }) {
        1 => 0.5,
        2 => 0.25,
        _ => 1.0,
      };

  /// The divisor of the AO target's size.
  int get resolutionDivisor => switch (resolution) {
    1 => 2,
    2 => 4,
    _ => 1,
  };

  /// Layers per side (1, 2 or 4).
  int get layersPerSide => switch (deinterleaving) {
    0 => 1,
    1 => 2,
    _ => 4,
  };
}

/// What BufferHBAO (parameter 25) is built from: the scene agent's HBAO
/// keys, the camera's field of view keys and clip planes, the render
/// settings and the size the AO works at: the 3D target's, or half of it
/// with [halved].
class HbaoFrame {
  const HbaoFrame({
    required this.scene,
    required this.camera,
    required this.near,
    required this.far,
    this.width = 1280,
    this.height = 720,
    this.defaultAspect = 16 / 9,
    this.prefs = const RenderPrefs(),
    this.halved = false,
  });

  final KeyValue scene, camera;
  final double near, far;
  final int width, height;

  /// The aspect a camera whose "Aspect Ratio" is not positive takes.
  final double defaultAspect;
  final RenderPrefs prefs;

  /// Whether [width] and [height] are half the linear depth's and the
  /// G-buffer's: the deinterleave then takes every second pixel of every
  /// second row.
  final bool halved;
}

/// One HBAO pass's BufferHBAO: the effect it draws with and its index
/// within that effect's run (layer or atlas draw).
typedef HbaoPass = ({String effect, int index, ConstantBlock block});

/// The directions per quality the jitter divides the circle by.
const _directions = [3, 4, 6, 8, 8, 0];

/// The exe's 16 jitter pairs (an angle fraction and a step offset), bits.
const _jitter = [
  0x3eed8927, 0x3eae19fc, 0x3e646349, 0x3eefdaa5, 0x3ea4fa8b, 0x3f7ab160, //
  0x3d023e9f, 0x3f793038, 0x3f473f85, 0x3ee98eda, 0x3e84664d, 0x3ea900a4,
  0x3ec65061, 0x3ec29eb2, 0x3e382880, 0x3f69273d, 0x3f02f9ba, 0x3dbe53a8,
  0x3e392210, 0x3f1ec259, 0x3dcf8f8a, 0x3f0e6c6e, 0x3f247981, 0x3ee24edf,
  0x3e5c471b, 0x3ef34fc6, 0x3e212232, 0x3f11a155, 0x3f005155, 0x3f211527,
  0x3f32fff3, 0x3f352dfd,
];

/// The values every HBAO pass starts from (the exe's setup), with the
/// per-pass members still at its default −1.
(int, int)? _base(HbaoFrame f, HbaoSettings hs, ConstantBlock b) {
  final s = f.scene, c = f.camera;
  final w = f.width, h = f.height;
  final fw = _f(w.toDouble()), fh = _f(h.toDouble());
  var aspect = _f(keyFloat(c, 'Aspect Ratio', 0));
  if (!(aspect > 0)) aspect = _f(f.defaultAspect);
  final fov = _f(
    _f(
          _f(keyFloat(c, 'Field of View Scale', 1)) *
              _f(keyFloat(c, 'Field of View', 60)),
        ) *
        ucrt.f32FromBits(0x3c567750),
  );
  final tan = ucrt.tanf(_f(fov * 0.5));
  final invTan = _f(1 / tan);
  final rw = _f(1 / fw);
  final tanY = _f(1 / invTan);
  final tanX = _f(1 / _f(_f(rw * fh) * invTan));
  final n = hs.layersPerSide;
  // The 1× and 2× paths are not taken by presets 5–7.
  if (n != 4) return null;
  final pw = w + (w % n == 0 ? 0 : n - w % n);
  final ph = h + (h % n == 0 ? 0 : n - h % n);
  final lw = pw ~/ n, lh = ph ~/ n;
  {
    final fpw = _f(pw.toDouble()), fph = _f(ph.toDouble());
    final sx = _f(fpw / fw), sy = _f(fph / fh);
    b
      ..put4('sFullRes_TexelSize', _f(1 / fpw), _f(1 / fph), fpw, fph)
      ..put4(
        'sLayerRes_TexelSize',
        _f(1 / _f(lw.toDouble())),
        _f(1 / _f(lh.toDouble())),
        _f(lw.toDouble()),
        _f(lh.toDouble()),
      )
      ..put4('sTargetScale', sx, sy, _f(1 / sx), _f(1 / sy));
  }
  b.put4('sUVToView', _f(tanX * 2), _f(tanY * -2), _f(tanX * -1), tanY);
  final perPixel = _f(fh / _f(tan * 2));
  final inv = _f(1 / _f(n.toDouble()));
  final r = _f(keyFloat(s, 'HBAO Radius', 1));
  final bias = _f(keyFloat(s, 'HBAO Hemisphere Bias', 0));
  b.put('sNegInvRadius2', _f(-1 / _f(r * r)));
  b.put('sRadius', _f(_f(perPixel * _f(r * 0.5)) * inv));
  b.put(
    'sMaxRadiusPixels',
    _f(inv * _f(fw * _f(keyFloat(s, 'HBAO Max Radius Percent', 0.1)))),
  );
  b.put('sAOmultiplier', _f(2 / _f(1 - bias)));
  b.put('sAngleBias', bias);
  b.put('sNoiseTexSize', 4);
  b.put(
    'sIntensity',
    _f(_f(f.prefs.hbaoIntensityScale) * _f(keyFloat(s, 'HBAO Intensity', 1))),
  );
  b.put('sMaxDistance', _f(keyFloat(s, 'HBAO Max Distance', 0)));
  b.put('sDistanceFalloff', _f(keyFloat(s, 'HBAO Distance Falloff', 0)));
  b.put('sLuminanceInfluence', _f(keyFloat(s, 'HBAO Luminance Scale', 0)));
  b.put('sBlurSharpness', _f(keyFloat(s, 'HBAO Blur Sharpness', 0)));
  b.put('sAlbedoMultiplier', 1);
  final near = _f(f.near), far = _f(f.far);
  b.put('sHBAODepthRange', _f(far - near));
  b.put4('sProjectionParams', 1, near, far, _f(1 / far));
  final d = hs.resolutionDivisor, down = hs.blurDownsampled ? 2 : 1;
  final aw = w ~/ d, ah = h ~/ d;
  _screen(b, 'sHBAOScreenParams', aw, ah);
  _screen(b, 'sBlurScreenParams', aw ~/ down, ah ~/ down);
  return (lw, lh);
}

void _screen(ConstantBlock b, String name, int x, int y) {
  final fx = _f(x.toDouble()), fy = _f(y.toDouble());
  b.put4(name, fx, fy, _f(_f(1 / fx) + 1), _f(_f(1 / fy) + 1));
}

ConstantBlock _copy(ConstantBlock from) =>
    ConstantBlock(from.members)..scalars.setAll(0, from.scalars);

/// Writes a deinterleave pass's layer offsets; the exe uploads its
/// Offset01 into Offset11 too (its copy reads the same field twice).
///
/// At half size a tap's place, (pixel + 0.5) of the half-size picture, is
/// the corner between four of the source's texels; [shift] of -0.25 moves
/// it to the centre of the first of them, so the tap is that texel's value
/// whatever the sampler.
void _offsets(ConstantBlock b, int i, double shift) {
  final x = (i & 1) * 2 + shift, y = (i & ~1) + shift;
  b
    ..put2('sDeinterleaving_Offset00', x, y)
    ..put2('sDeinterleaving_Offset10', x + 1, y)
    ..put2('sDeinterleaving_Offset01', x, y + 1)
    ..put2('sDeinterleaving_Offset11', x, y + 1);
}

/// BufferHBAO for each HBAO pass of the frame in draw order, as the exe's
/// HBAO setup and its 4×4-layer path write it (formats/s2/frame.md
/// "HBAO"); empty when the scene's "HBAO Enabled" is off or the settings
/// turn HBAO off. [members] is ShaderIndex.members[25]. Only the
/// deinterleaved 4×4 path (presets 5–7) is built; others give an empty
/// list.
List<HbaoPass> buildBufferHbao(
  HbaoFrame frame,
  Map<String, BufferMember> members,
) {
  final hs = HbaoSettings.of(frame.prefs);
  if (hs == null || !keyBool(frame.scene, 'HBAO Enabled', false)) return [];
  // In scratch: the passes copy what they keep (_add).
  final b = ConstantBlock.scratch(members);
  b.scalars.fillRange(0, b.scalars.length, -1);
  final layer = _base(frame, hs, b);
  if (layer == null) return [];
  final (lw, lh) = layer;
  final out = _passes..clear();
  for (final effect in const [
    'FX_HBAO_DeinterleaveDepth',
    'FX_HBAO_DeinterleaveNormals',
  ]) {
    for (var i = 0; i < 4; i++) {
      _offsets(b, i, frame.halved ? -0.25 : 0);
      _add(out, effect, i, b);
    }
  }
  final quality = const [
    'FX_HBAOLowestQuality',
    'FX_HBAOLowQuality',
    'FX_HBAOMediumQuality',
    'FX_HBAOHighQuality',
    'FX_HBAOHighestQuality',
  ][hs.quality.clamp(0, 4)];
  final step = _f(1 / _f(_directions[hs.quality.clamp(0, 5)].toDouble()));
  for (var k = 0; k < 16; k++) {
    final a = _f(
      _f(ucrt.f32FromBits(_jitter[2 * k]) * ucrt.f32FromBits(0x40c90fdb)) *
          step,
    );
    b.put4(
      'sJitter',
      ucrt.cosf(a),
      ucrt.sinf(a),
      ucrt.f32FromBits(_jitter[2 * k + 1]),
      0,
    );
    _add(out, quality, k, b);
  }
  for (var i = 0; i < 16; i++) {
    final x = (i & 1) + ((i >> 1) & 2), y = ((i >> 2) & ~1) + ((i >> 1) & 1);
    b.put2('sLayerOffset', _f((x * lw).toDouble()), _f((y * lh).toDouble()));
    _add(out, 'FX_HBAO_Atlas', i, b);
  }
  // The blur's pair by quality, names made once.
  final blur = switch (hs.blurQuality) {
    1 => 0,
    3 => 2,
    4 => 3,
    _ => 1,
  };
  _add(out, 'FX_HBAO_Reinterleave', 0, b);
  _add(out, _blurH[blur], 0, b);
  _add(out, _blurV[blur], 0, b);
  // Last frame's list again while every pass is last frame's.
  final last = _last;
  if (last != null && last.length == out.length) {
    var same = true;
    for (var i = 0; i < out.length && same; i++) {
      same = identical(last[i], out[i]);
    }
    if (same) return last;
  }
  return _last = out.toList(growable: false);
}

/// The passes as last made, and this call's while it makes them: a pass
/// whose block holds last frame's bits is last frame's (perf: ~40 blocks
/// and records a frame, the same while the view's size and settings hold).
List<HbaoPass>? _last;
final _passes = KeptList<HbaoPass>();

const _blurH = [
  'FX_HBAOBlurHorizontalNarrow',
  'FX_HBAOBlurHorizontalMedium',
  'FX_HBAOBlurHorizontalWide',
  'FX_HBAOBlurHorizontalExtraWide',
];
const _blurV = [
  'FX_HBAOBlurVerticalNarrow',
  'FX_HBAOBlurVerticalMedium',
  'FX_HBAOBlurVerticalWide',
  'FX_HBAOBlurVerticalExtraWide',
];

void _add(List<HbaoPass> out, String effect, int index, ConstantBlock b) {
  final last = _last;
  final k = out.length;
  if (last != null && k < last.length) {
    final p = last[k];
    if (p.index == index && p.effect == effect && p.block.sameAs(b)) {
      out.add(p);
      return;
    }
  }
  out.add((effect: effect, index: index, block: _copy(b)));
}
