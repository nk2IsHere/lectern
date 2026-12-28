import 'dart:typed_data';

import 'frame_source.dart' show GamePrefs;

/// One key's value on a property set, by its name or, for keys whose names
/// the game does not ship, by its symbol as 16 lowercase hex digits (as
/// PropertyView reads them); null when the set has no such key.
typedef KeyValue = Object? Function(String key);

/// An exe constant-buffer member: value type, array count (0 for one
/// value) and offset in scalars (ShaderIndex.members).
typedef BufferMember = ({int type, int count, int offset});

/// One constant buffer as the exe lays it out, written member by member by
/// name (formats/s2/frame.md "Frame constant buffers"). Scalars no member
/// covers, and members a fill leaves alone, stay zero: the exe leaves its
/// previous frame's bytes there, which no shader reads.
class ConstantBlock {
  ConstantBlock(this.members) : scalars = Float32List(blockSize(members));

  /// The scratch block of [members], zeroed, one per member table: it
  /// holds only until the next scratch block of the same table, so a
  /// caller copies what it keeps (perf: a new block to compare with the
  /// kept one each frame, and its byte and bit views with it).
  factory ConstantBlock.scratch(Map<String, BufferMember> members) {
    final b = _scratch[members] ??= ConstantBlock(members);
    final s = b.scalars;
    return b..scalars.fillRange(0, s.length, 0);
  }

  static final _scratch = Expando<ConstantBlock>('constant block scratch');

  final Map<String, BufferMember> members;
  final Float32List scalars;
  late final Uint32List _bits = scalars.buffer.asUint32List();

  /// The block's bytes (a view: later writes show through), made once.
  late final Uint8List bytes = scalars.buffer.asUint8List();

  /// Whether [o] is over the same members and holds the same bits.
  bool sameAs(ConstantBlock o) {
    if (!identical(members, o.members)) return false;
    final a = _bits, b = o._bits;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  int _at(String name, int element) {
    final m = members[name];
    if (m == null) throw ArgumentError('no member $name');
    return m.offset + element * (m.type == 7 ? 16 : 4);
  }

  /// Writes [v] from the start of [name] (array element [element]).
  void set(String name, List<double> v, {int element = 0}) =>
      scalars.setAll(_at(name, element), v);

  /// Writes [v] from the start of [name], read typed (`set` reads a list
  /// through `List<double>`, a box per element of a typed list).
  void setFloat64(String name, Float64List v) {
    final at = _at(name, 0);
    final s = scalars;
    for (var i = 0; i < v.length; i++) {
      s[at + i] = v[i];
    }
  }

  /// Writes four floats from the start of [name] (array element
  /// [element]): `set` without a list.
  void put4(
    String name,
    double a,
    double b,
    double c,
    double d, {
    int element = 0,
  }) {
    final at = _at(name, element);
    scalars
      ..[at] = a
      ..[at + 1] = b
      ..[at + 2] = c
      ..[at + 3] = d;
  }

  /// Writes three floats from the start of [name].
  void put3(String name, double a, double b, double c, {int element = 0}) {
    final at = _at(name, element);
    scalars
      ..[at] = a
      ..[at + 1] = b
      ..[at + 2] = c;
  }

  /// Writes two floats from the start of [name].
  void put2(String name, double a, double b) {
    final at = _at(name, 0);
    scalars
      ..[at] = a
      ..[at + 1] = b;
  }

  /// Writes four unsigned integers (raw bits) from the start of [name].
  void putBits4(String name, int a, int b, int c, int d) {
    final at = _at(name, 0);
    _bits
      ..[at] = a
      ..[at + 1] = b
      ..[at + 2] = c
      ..[at + 3] = d;
  }

  /// Writes one unsigned integer (raw bits) at the start of [name].
  void putBits(String name, int v) => _bits[_at(name, 0)] = v;

  /// Writes one float.
  void put(String name, double v, {int element = 0}) =>
      scalars[_at(name, element)] = v;

  /// Writes unsigned integers from the start of [name].
  void setUint(String name, List<int> v, {int element = 0}) =>
      _bits.setAll(_at(name, element), v);

  /// Writes raw float bits from the start of [name].
  void setBits(String name, List<int> v, {int element = 0}) =>
      _bits.setAll(_at(name, element), v);
}

/// Scalars a member of value [type] spans (one element).
int memberWidth(int type) => switch (type) {
  3 || 8 || 12 => 1,
  4 || 13 => 2,
  5 => 3,
  7 => 16,
  _ => 4,
};

/// A buffer's size in scalars: past its last member, rounded up to a
/// register of four (the exe's parameter sizes, e.g. BufferScene 100).
/// Once per member table (perf: a walk of the table per block made).
int blockSize(Map<String, BufferMember> members) =>
    _blockSizes[members] ??= _blockSizeOf(members);

final _blockSizes = Expando<int>('constant block sizes');

int _blockSizeOf(Map<String, BufferMember> members) {
  var end = 0;
  for (final m in members.values) {
    final span = m.count > 0
        ? m.count * (m.type == 7 ? 16 : 4)
        : memberWidth(m.type);
    if (m.offset + span > end) end = m.offset + span;
  }
  return (end + 3) & ~3;
}

/// [key]'s number, or [fallback] when absent or not a number.
double keyFloat(KeyValue keys, String key, double fallback) =>
    switch (keys(key)) {
      final num v => v.toDouble(),
      _ => fallback,
    };

/// [key]'s bool, or [fallback].
bool keyBool(KeyValue keys, String key, bool fallback) => switch (keys(key)) {
  final bool v => v,
  _ => fallback,
};

/// [key]'s enum value (an EnumBase map's mVal, or a plain number).
int keyEnum(KeyValue keys, String key, int fallback) => switch (keys(key)) {
  final num v => v.toInt(),
  {'mVal': final num v} => v.toInt(),
  _ => fallback,
};

/// [key]'s vector or colour as [n] numbers, missing ones from [fallback].
List<double> keyVector(
  KeyValue keys,
  String key,
  List<double> fallback, {
  int? n,
}) {
  final len = n ?? fallback.length;
  final v = keys(key);
  return [
    for (var i = 0; i < len; i++)
      v is List && i < v.length && v[i] is num
          ? (v[i] as num).toDouble()
          : fallback[i],
  ];
}

/// The render settings the frame's buffers read: the game's prefs
/// ("Render - DOF Quality" and kin, which S2's Options menu sets) and the
/// hidden "Render - …" settings, whose values are the exe's static defaults
/// unless the prefs name them (formats/s2/frame.md "Render settings").
class RenderPrefs {
  const RenderPrefs({
    this.dofQuality = auto,
    this.bokehQuality = 3,
    this.bokehOcclusion = 3,
    this.glowQuality = 0,
    this.hbaoPreset = 5,
    this.hbaoDeinterleaving = 2,
    this.hbaoBlurQuality = 2,
    this.hbaoQuality = 3,
    this.hbaoResolution = 1,
    this.hbaoNormals = 0,
    this.hbaoBlurDownsampled = 0,
    this.hbaoIntensityScale = 1,
    this.hbaoWork = auto,
    this.renderScale = 100,
    this.dofNearGauss = const [0.1, 0.05, 0.025],
    this.dofFarGauss = const [0.1, 0.05, 0.025],
    this.dofMaxBlur = const [24, 32, 48],
    this.dofClampRescale = true,
    this.levelBlack = 0,
    this.levelWhite = 1,
    this.levelIntensity = 1,
    this.extendedRange = false,
    this.particleGain = 1,
    this.shadowEdges = shadowEdgesSmooth,
    this.smoothFar = auto,
    this.given = const {},
  });

  /// The prefs these were made from by [RenderPrefs.fromPrefs] (the run's
  /// own `--render-pref` choices), which the frame builder puts over the
  /// game's prefs.
  final Map<String, Object?> given;

  /// "Render - DOF Quality": 0 off, 1–3 low to high, or [auto].
  final int dofQuality;
  final int bokehQuality, bokehOcclusion, glowQuality;
  final int hbaoPreset, hbaoDeinterleaving, hbaoBlurQuality, hbaoQuality;
  final int hbaoResolution, hbaoNormals, hbaoBlurDownsampled;
  final double hbaoIntensityScale;

  /// "Render - HBAO Work Size", the player's own setting: the divisor of
  /// the size the AO is worked out at (1 the view's, 2 half of it), or
  /// [auto].
  final int hbaoWork;

  /// "Render - Scale", the player's own setting: the size the 3D view is
  /// worked out at, in percent of the view's ([scaled]); the UI scenes and
  /// the back buffer keep the window's pixels.
  final int renderScale;

  /// The least and the full [renderScale].
  static const renderScaleLeast = 25, renderScaleFull = 100;

  /// [size] (a view's width or height) at [renderScale], never under 16.
  int scaled(int size) => scaledBy(size, renderScale);

  /// [size] at [percent] of it (clamped to the scale's range), never
  /// under 16.
  static int scaledBy(int size, int percent) {
    final s = percent.clamp(renderScaleLeast, renderScaleFull);
    if (s == renderScaleFull) return size;
    final n = (size * s + 50) ~/ 100;
    return n < 16 ? (size < 16 ? size : 16) : n;
  }

  /// "Render - DOF Near/Far Gauss Width LQ, MQ, HQ" and "Render - Max New
  /// DoF Blur Radius Low, Medium, High", by quality 1–3.
  final List<double> dofNearGauss, dofFarGauss, dofMaxBlur;

  /// "Render - New DoF Blur Clamp Rescale".
  final bool dofClampRescale;

  /// "Render - Level Black Point", "… White Point", "… Intensity".
  final double levelBlack, levelWhite, levelIntensity;

  /// [extendedRangeKey], set by the player for an output pass that shows
  /// the range above 1 (FrameOutput). The targets after the grading then
  /// hold half floats, the grading keeps the range above 1 and the back
  /// buffer holds linear light in S2 and display values in S1.
  final bool extendedRange;

  /// [extendedRange]'s pref.
  static const extendedRangeKey = 'Render - Extended Range';

  /// [particleGainKey], the factor on the colour of glowing particles in
  /// the [extendedRange] (particle_glow.dart). 1 leaves them as they are.
  final double particleGain;

  /// [particleGain]'s pref.
  static const particleGainKey = 'Render - Particle Gain';

  /// [shadowEdgesKey], the player's own setting: the filter on the edges
  /// of S1's shadows, [shadowEdgesSmooth] or [shadowEdgesExe].
  final int shadowEdges;

  /// [shadowEdges]'s pref.
  static const shadowEdgesKey = 'Render - Shadow Edges';

  /// The [shadowEdges] values. The smooth filter weights the 3 × 3 map
  /// texels around a pixel and blurs the occlusion along the edges. The exe's
  /// filter takes 4 taps rotated by a noise texture.
  static const shadowEdgesSmooth = 0, shadowEdgesExe = 1;

  /// [smoothFarKey], the player's own setting: 1 when the textures of the
  /// world take the mean of their texels in the distance ([farSampler]), 0
  /// when not. At [auto] a look has them ([PassSet.smoothFar]).
  final int smoothFar;

  /// [smoothFar]'s pref.
  static const smoothFarKey = 'Render - Distant Textures';

  /// A setting the player leaves to the render size ([atHeight]).
  static const auto = -1;

  /// [renderScale]'s pref.
  static const renderScaleKey = 'Render - Scale';

  /// These prefs at a render [height] (the 3D view's): a setting left
  /// [auto] takes its default for that size (decisions: quality settings
  /// tuned for high resolutions). The depth of field keeps the exe's
  /// desktop default (medium, a half-size blur) at every size: its low
  /// quality's quarter-size blur, scaled up over a 3600 × 2025 view, drew
  /// out-of-focus leaves as coarse blocks with stepped edges, where the
  /// exe's medium blurs them smoothly. The AO is worked out at half the
  /// view's size from [hbaoHalfFrom] lines up: its result is a blurred
  /// half-size picture either way, and at 3600 × 2025 the full-size work
  /// was 3.3 of a frame's 13 ms of GPU.
  RenderPrefs atHeight(int height) {
    if (dofQuality != auto && hbaoWork != auto) return this;
    // The last answer again (perf: a RenderPrefs a frame).
    if (identical(_resolvedFrom, this) && _resolvedAt == height) {
      return _resolved!;
    }
    _resolvedFrom = this;
    _resolvedAt = height;
    return _resolved = _atHeight(height);
  }

  static RenderPrefs? _resolvedFrom, _resolved;
  static int _resolvedAt = -1;

  // alloc: once per prefs and size
  RenderPrefs _atHeight(int height) => RenderPrefs(
    dofQuality: dofQuality == auto ? 2 : dofQuality,
    bokehQuality: bokehQuality,
    bokehOcclusion: bokehOcclusion,
    glowQuality: glowQuality,
    hbaoPreset: hbaoPreset,
    hbaoDeinterleaving: hbaoDeinterleaving,
    hbaoBlurQuality: hbaoBlurQuality,
    hbaoQuality: hbaoQuality,
    hbaoResolution: hbaoResolution,
    hbaoNormals: hbaoNormals,
    hbaoBlurDownsampled: hbaoBlurDownsampled,
    hbaoIntensityScale: hbaoIntensityScale,
    hbaoWork: hbaoWork != auto
        ? hbaoWork
        : height >= hbaoHalfFrom
        ? 2
        : 1,
    renderScale: renderScale,
    dofNearGauss: dofNearGauss,
    dofFarGauss: dofFarGauss,
    dofMaxBlur: dofMaxBlur,
    dofClampRescale: dofClampRescale,
    levelBlack: levelBlack,
    levelWhite: levelWhite,
    levelIntensity: levelIntensity,
    extendedRange: extendedRange,
    particleGain: particleGain,
    shadowEdges: shadowEdges,
    smoothFar: smoothFar,
  );

  /// The view height from which the AO left to the size works at half of
  /// it: its work is then at least an 1600 × 900 window's.
  static const hbaoHalfFrom = 1800;

  /// The divisor the AO works at once resolved (1 or 2).
  int get hbaoWorkDivisor => hbaoWork == 2 ? 2 : 1;

  /// From a map of prefs (the command line's and the launcher's `--render-pref`
  /// strings); keys it lacks keep the defaults.
  factory RenderPrefs.fromPrefs(Map<String, Object?> prefs) =>
      RenderPrefs.fromKeys((k) => prefs[k], given: prefs);

  /// These prefs' [given] keys over the [game]'s: each key is the run's own
  /// choice, else the value the prefs file holds itself (one the player
  /// set), else the static default. The prefs' inherited values don't
  /// count: the exe overrides its static settings only where the prefs file
  /// names them (formats/s2/frame.md "Render settings"), and
  /// `project_render_system.prop` ships HBAO preset 0 and DOF 1.
  RenderPrefs overGame(GamePrefs game) => RenderPrefs.fromKeys(
    (k) => given[k] ?? game.value(k, own: true),
    given: given,
  );

  /// From [read]: a pref's value as the game's prefs hold it (a number, an
  /// enum's `{mVal: n}`, a bool) or as a string; null keeps the default.
  factory RenderPrefs.fromKeys(
    Object? Function(String key) read, {
    Map<String, Object?> given = const {},
  }) {
    num? n(String k) => switch (read(k)) {
      final num v => v,
      final bool v => v ? 1 : 0,
      {'mVal': final num v} => v,
      final String v => num.tryParse(v),
      _ => null,
    };
    int i(String k, int d) => n(k)?.toInt() ?? d;
    double f(String k, double d) => n(k)?.toDouble() ?? d;
    return RenderPrefs(
      dofQuality: i('Render - DOF Quality', auto),
      bokehQuality: i('Render - Bokeh Quality', 3),
      bokehOcclusion: i('Render - Bokeh Occlusion Type', 3),
      glowQuality: i('Render - Glow Quality', 0),
      hbaoPreset: i('Render - HBAO Platform Preset', 5),
      hbaoDeinterleaving: i('Render - HBAO Deinterleaving Type', 2),
      hbaoBlurQuality: i('Render - HBAO Blur Quality', 2),
      hbaoQuality: i('Render - HBAO Quality', 3),
      hbaoResolution: i('Render - HBAO Resolution', 1),
      hbaoNormals: i('Render - HBAO Normals Type', 0),
      hbaoBlurDownsampled: i('Render - HBAO Blur Downsampled', 0),
      hbaoIntensityScale: f('HBAO Intensity Scale', 1),
      hbaoWork: i('Render - HBAO Work Size', auto),
      renderScale: i(renderScaleKey, renderScaleFull),
      dofNearGauss: [
        f('Render - DOF Near Gauss Width LQ', 0.1),
        f('Render - DOF Near Gauss Width MQ', 0.05),
        f('Render - DOF Near Gauss Width HQ', 0.025),
      ],
      dofFarGauss: [
        f('Render - DOF Far Gauss Width LQ', 0.1),
        f('Render - DOF Far Gauss Width MQ', 0.05),
        f('Render - DOF Near Gauss Far HQ', 0.025),
      ],
      dofMaxBlur: [
        f('Render - Max New DoF Blur Radius Low', 24),
        f('Render - Max New DoF Blur Radius Medium', 32),
        f('Render - Max New DoF Blur Radius High', 48),
      ],
      dofClampRescale: i('Render - New DoF Blur Clamp Rescale', 1) != 0,
      levelBlack: f('Render - Level Black Point', 0),
      levelWhite: f('Render - Level White Point', 1),
      levelIntensity: f('Render - Level Intensity', 1),
      extendedRange: i(extendedRangeKey, 0) != 0,
      particleGain: f(particleGainKey, 1),
      shadowEdges: i(shadowEdgesKey, shadowEdgesSmooth),
      smoothFar: i(smoothFarKey, auto),
      given: given,
    );
  }
}
