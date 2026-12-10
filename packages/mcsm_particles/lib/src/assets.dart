import 'dart:typed_data';

/// One `.particle` animation: 1024 samples of 12 floats over normalised life
/// (offset xyz, unused, the 2×2 corner matrix, RGBA).
class CurveAnimation {
  CurveAnimation(this.name, this.samples)
    : assert(samples.length == _count * 12);

  /// The animation's name Symbol (16 hex).
  final String name;
  final Float32List samples;

  static const _count = 1024;

  /// Each of the 12 channels' least and greatest sample: every [sample] lies
  /// between them (it is linear between samples). Made on first use.
  late final Float32List range = () {
    final r = Float32List(24);
    for (var i = 0; i < 12; i++) {
      var lo = double.infinity, hi = double.negativeInfinity;
      for (var k = 0; k < _count; k++) {
        final v = samples[k * 12 + i];
        if (v < lo) lo = v;
        if (v > hi) hi = v;
      }
      r[i] = lo;
      r[12 + i] = hi;
    }
    return r;
  }();

  /// The 12 floats at normalised life [t] (0–1), linear between samples,
  /// into [out] from [at].
  void sample(double t, Float32List out, [int at = 0]) {
    // t.clamp(0.0, 1.0) in num.clamp's order: NaN and above 1 give 1, below
    // 0 and -0.0 give 0.
    final u = t < 0 || (t == 0 && t.isNegative)
        ? 0.0
        : (t > 1 || t.isNaN ? 1.0 : t);
    final x = u * (_count - 1);
    var k = x.floor();
    if (k > _count - 2) k = _count - 2;
    final f = x - k;
    final s = samples;
    final a0 = k * 12, b0 = a0 + 12;
    for (var i = 0; i < 12; i++) {
      final a = s[a0 + i], b = s[b0 + i];
      out[at + i] = a + (b - a) * f;
    }
  }
}

/// A `.particle`'s baked property curves (the slice's
/// `particles/<name>.json`).
class ParticleCurves {
  ParticleCurves(this.animations);

  /// `{name, animations: [{name, samples: [floats]}]}`.
  factory ParticleCurves.fromJson(Map<String, Object?> j) => ParticleCurves([
    for (final a in (j['animations'] as List? ?? const []).cast<Map>())
      CurveAnimation(
        a['name'] as String,
        Float32List.fromList([
          for (final v in a['samples'] as List) (v as num).toDouble(),
        ]),
      ),
  ]);

  final List<CurveAnimation> animations;
}

/// A `ParticleSprite::Animation`: a frame run in the atlas.
class SpriteAnimation {
  const SpriteAnimation(this.name, this.start, this.count);
  final String name;
  final int start, count;
}

/// A `.sprite` (`ParticleSprite`): the texture atlas grid, the quad size
/// multiplier, the blend mode the emitter's Alpha Mode −1 defers to, and the
/// frame runs.
class SpriteDef {
  const SpriteDef({
    required this.texture,
    required this.columns,
    required this.rows,
    required this.size,
    required this.blendMode,
    required this.animations,
  });

  /// The slice's typed-JSON mirror of the `.sprite`.
  factory SpriteDef.fromJson(Map<String, Object?> j) {
    final r = (j['root'] as Map?) ?? j;
    final tex = (r['mhTexture'] as List?)?.cast<Map>();
    final file = tex == null || tex.isEmpty ? null : tex.first['file'];
    final size = (r['mSpriteSize'] as List?) ?? const [1, 1];
    return SpriteDef(
      texture: file is String ? _stem(file) : null,
      columns: (r['mTextureX'] as num? ?? 1).toInt(),
      rows: (r['mTextureY'] as num? ?? 1).toInt(),
      size: ((size[0] as num).toDouble(), (size[1] as num).toDouble()),
      blendMode: switch (r['mBlendMode']) {
        {'mVal': final num n} => n.toInt(),
        _ => 0,
      },
      animations: [
        for (final a in (r['mAnimations'] as List? ?? const []).cast<Map>())
          SpriteAnimation(
            switch (a['mName']) {
              {r'$sym': final String s} => s,
              _ => '',
            },
            (a['mStartFrame'] as num? ?? 0).toInt(),
            (a['mFrameCount'] as num? ?? 1).toInt(),
          ),
      ],
    );
  }

  /// The stem of the atlas's texture, or null without one.
  final String? texture;
  final int columns, rows;
  final (double, double) size;
  final int blendMode;
  final List<SpriteAnimation> animations;

  static String _stem(String d3dtx) {
    final dot = d3dtx.lastIndexOf('.');
    return dot < 0 ? d3dtx : d3dtx.substring(0, dot);
  }
}
