import 'dart:typed_data';

import 'frame/frame_source.dart' show S2Prefs;

/// One key's value on a property set, by its name or, for keys whose names
/// the game does not ship, by its symbol as 16 lowercase hex digits (as
/// PropertyView reads them); null when the set has no such key.
typedef S2KeyValue = Object? Function(String key);

/// An exe constant-buffer member: value type, array count (0 for one
/// value) and offset in scalars (S2ShaderIndex.members).
typedef S2Member = ({int type, int count, int offset});

/// One constant buffer as the exe lays it out, written member by member by
/// name (formats/s2/frame.md "Frame constant buffers"). Scalars no member
/// covers, and members a fill leaves alone, stay zero: the exe leaves its
/// previous frame's bytes there, which no shader reads.
class S2ConstantBlock {
  S2ConstantBlock(this.members) : scalars = Float32List(s2BlockSize(members));

  final Map<String, S2Member> members;
  final Float32List scalars;
  late final Uint32List _bits = scalars.buffer.asUint32List();

  /// The block's bytes (a view: later writes show through).
  Uint8List get bytes => scalars.buffer.asUint8List();

  int _at(String name, int element) {
    final m = members[name];
    if (m == null) throw ArgumentError('no member $name');
    return m.offset + element * (m.type == 7 ? 16 : 4);
  }

  /// Writes [v] from the start of [name] (array element [element]).
  void set(String name, List<double> v, {int element = 0}) =>
      scalars.setAll(_at(name, element), v);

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
int s2MemberWidth(int type) => switch (type) {
  3 || 8 || 12 => 1,
  4 || 13 => 2,
  5 => 3,
  7 => 16,
  _ => 4,
};

/// A buffer's size in scalars: past its last member, rounded up to a
/// register of four (the exe's parameter sizes, e.g. BufferScene 100).
int s2BlockSize(Map<String, S2Member> members) {
  var end = 0;
  for (final m in members.values) {
    final span = m.count > 0
        ? m.count * (m.type == 7 ? 16 : 4)
        : s2MemberWidth(m.type);
    if (m.offset + span > end) end = m.offset + span;
  }
  return (end + 3) & ~3;
}

/// [key]'s number, or [fallback] when absent or not a number.
double s2Float(S2KeyValue keys, String key, double fallback) =>
    switch (keys(key)) {
      final num v => v.toDouble(),
      _ => fallback,
    };

/// [key]'s bool, or [fallback].
bool s2Bool(S2KeyValue keys, String key, bool fallback) => switch (keys(key)) {
  final bool v => v,
  _ => fallback,
};

/// [key]'s enum value (an EnumBase map's mVal, or a plain number).
int s2Enum(S2KeyValue keys, String key, int fallback) => switch (keys(key)) {
  final num v => v.toInt(),
  {'mVal': final num v} => v.toInt(),
  _ => fallback,
};

/// [key]'s vector or colour as [n] numbers, missing ones from [fallback].
List<double> s2Vector(
  S2KeyValue keys,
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
class S2RenderPrefs {
  const S2RenderPrefs({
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
    this.dofNearGauss = const [0.1, 0.05, 0.025],
    this.dofFarGauss = const [0.1, 0.05, 0.025],
    this.dofMaxBlur = const [24, 32, 48],
    this.dofClampRescale = true,
    this.levelBlack = 0,
    this.levelWhite = 1,
    this.levelIntensity = 1,
    this.given = const {},
  });

  /// The prefs these were made from by [S2RenderPrefs.fromPrefs] (the run's
  /// own `--render-pref` choices), which the frame builder puts over the
  /// game's prefs.
  final Map<String, Object?> given;

  /// "Render - DOF Quality": 0 off, 1–3 low to high, or [auto].
  final int dofQuality;
  final int bokehQuality, bokehOcclusion, glowQuality;
  final int hbaoPreset, hbaoDeinterleaving, hbaoBlurQuality, hbaoQuality;
  final int hbaoResolution, hbaoNormals, hbaoBlurDownsampled;
  final double hbaoIntensityScale;

  /// "Render - DOF Near/Far Gauss Width LQ, MQ, HQ" and "Render - Max New
  /// DoF Blur Radius Low, Medium, High", by quality 1–3.
  final List<double> dofNearGauss, dofFarGauss, dofMaxBlur;

  /// "Render - New DoF Blur Clamp Rescale".
  final bool dofClampRescale;

  /// "Render - Level Black Point", "… White Point", "… Intensity".
  final double levelBlack, levelWhite, levelIntensity;

  /// A setting the player leaves to the render size ([atHeight]).
  static const auto = -1;

  /// The render height from which the size defaults turn to high-resolution
  /// values ([atHeight]).
  static const highHeight = 1440;

  /// These prefs at a render [height] (the 3D view's): a setting left
  /// [auto] takes its default for that size (decisions: quality settings
  /// tuned for high resolutions). At the exe's own sizes the defaults are
  /// its desktop values; from [highHeight] the depth of field runs at low
  /// quality, its quarter-size blur as wide in pixels as the exe's
  /// half-size one at 1080p (and 1.7 ms less GPU work at 3600 x 2074).
  S2RenderPrefs atHeight(int height) => dofQuality != auto
      ? this
      : S2RenderPrefs(
          dofQuality: height >= highHeight ? 1 : 2,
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
          dofNearGauss: dofNearGauss,
          dofFarGauss: dofFarGauss,
          dofMaxBlur: dofMaxBlur,
          dofClampRescale: dofClampRescale,
          levelBlack: levelBlack,
          levelWhite: levelWhite,
          levelIntensity: levelIntensity,
        );

  /// From a map of prefs (the command line's and the launcher's `--render-pref`
  /// strings); keys it lacks keep the defaults.
  factory S2RenderPrefs.fromPrefs(Map<String, Object?> prefs) =>
      S2RenderPrefs.fromKeys((k) => prefs[k], given: prefs);

  /// These prefs' [given] keys over the [game]'s: each key is the run's own
  /// choice, else the value the prefs file holds itself (one the player
  /// set), else the static default. The prefs' inherited values don't
  /// count: the exe overrides its static settings only where the prefs file
  /// names them (formats/s2/frame.md "Render settings"), and
  /// `project_render_system.prop` ships HBAO preset 0 and DOF 1.
  S2RenderPrefs overGame(S2Prefs game) => S2RenderPrefs.fromKeys(
    (k) => given[k] ?? game.value(k, own: true),
    given: given,
  );

  /// From [read]: a pref's value as the game's prefs hold it (a number, an
  /// enum's `{mVal: n}`, a bool) or as a string; null keeps the default.
  factory S2RenderPrefs.fromKeys(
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
    return S2RenderPrefs(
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
      given: given,
    );
  }
}
