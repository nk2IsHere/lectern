// The sky of a build-time mod's look. The meshes of the dome, the clouds, the
// disc and the stars draw with programs that read these values
// (shaders/effects/bodies/look_sky.glsl).
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lectern_mod/look.dart' show SkyColours, SkyPart;
import 'package:prismarine_frame/prismarine_frame.dart' show FrameRole;

export 'package:lectern_mod/look.dart' show SkyColours, SkyPart;

/// The sky of a scene in a look, as the block `LookSky`. The colours are linear
/// light before the camera's exposure. A builder turns it to the disc of the
/// frame with [aim].
final class SkyPaint {
  SkyPaint({
    required List<double> zenith,
    required List<double> horizon,
    required double blend,
    required double share,
    List<double> warm = const [0, 0, 0],
    double warmShare = 0,
    double warmPower = 1,
    double warmHeight = 0.2,
    double haze = 0,
    double hazeFrom = 0,
    List<double> halo = const [0, 0, 0],
    double haloStrength = 0,
    double haloSize = 1,
    List<double> disc = const [1, 1, 1],
    double stars = 1,
    this.clouds = false,
    List<double> cloudSun = const [1, 1, 1],
    List<double> cloudShade = const [1, 1, 1],
    this.scene = '',
    this.sceneLight = 0,
  }) : _halo = haloStrength,
       _haze = haze,
       _discless = disc.every((v) => v <= 0) {
    void row(int at, List<double> colour, double w) => values
      ..setRange(at * 4, at * 4 + 3, colour)
      ..[at * 4 + 3] = w;
    row(0, zenith, blend);
    row(1, horizon, share);
    row(2, warm, warmShare);
    row(3, [warmPower, warmHeight, haze], hazeFrom);
    row(5, halo, haloSize);
    row(6, disc, stars);
    row(7, cloudSun, clouds ? 1 : 0);
    row(8, cloudShade, 0);
    _own.setAll(0, values);
    final side = 0.3 * warmShare;
    for (var i = 0; i < 3; i++) {
      final c = horizon[i] + (warm[i] - horizon[i]) * side;
      // alloc: once per mood, the argument of dart:math's functions is a num
      _fog[i] = math.pow(c < 0 ? 0 : c, 1 / 2.2).toDouble();
    }
    final grey = _grey(_fog[0], _fog[1], _fog[2]);
    for (var i = 0; i < 3; i++) {
      _fog[i] = grey > 0 ? _fog[i] / grey : 1;
    }
    _bright =
        0.5 *
        (_grey(zenith[0], zenith[1], zenith[2]) +
            _grey(horizon[0], horizon[1], horizon[2]));
  }

  /// The sky of [c].
  SkyPaint.of(SkyColours c)
    : this(
        zenith: c.zenith,
        horizon: c.horizon,
        blend: c.blend,
        share: c.share,
        warm: c.warm,
        warmShare: c.warmShare,
        warmPower: c.warmPower,
        warmHeight: c.warmHeight,
        haze: c.haze,
        hazeFrom: c.hazeFrom,
        halo: c.halo,
        haloStrength: c.haloStrength,
        haloSize: c.haloSize,
        disc: c.disc,
        stars: c.stars,
        clouds: c.clouds,
        cloudSun: c.cloudSun,
        cloudShade: c.cloudShade,
        scene: c.scene,
        sceneLight: c.sceneLight,
      );

  /// The scene that the sky is for, whose light on its own dome dims or
  /// brightens this one ([takeLight]).
  final String scene;

  /// The brightness of the scene's light on its own dome for which this sky was
  /// made, or 0 for the one at the scene's opening. A scene that changes its
  /// light needs it, as it opens at another one from a save in its middle.
  final double sceneLight;

  static double _grey(double r, double g, double b) =>
      0.3 * r + 0.59 * g + 0.11 * b;

  /// The hue around the horizon in display values with a brightness of 1.
  final _fog = Float64List(3);
  double _bright = 0;

  /// Gives the colour [rgb] of the scene's own fog in display values the hue of
  /// the horizon by the share of this sky. Its brightness stays, thus a scene
  /// that darkens its fog darkens it here too.
  void tintFog(List<double> rgb) {
    final grey = _grey(rgb[0], rgb[1], rgb[2]), share = _own[7];
    for (var i = 0; i < 3; i++) {
      final to = _fog[i] * grey;
      // alloc: a colour of the scene's keys, once per change of it
      rgb[i] += ((to > 1 ? 1 : to) - rgb[i]) * share;
    }
  }

  /// The block's values in the light that the mood was made for, and the
  /// factors of the frame's light.
  final _own = Float32List(members.length * 4);
  final _factor = Float64List(3)..fillRange(0, 3, 1);
  static const _lit = [0, 1, 2, 5, 7, 8];

  /// What each scene had on its dome when it opened, in red, green and blue,
  /// and the seconds that it has been open.
  static final _openings = <String, Float64List>{};

  // alloc-cold: a scene's first frame.
  static Float64List _open(String scene) => _openings[scene] = Float64List(4);

  /// The seconds in which a scene brings its sky to its light, such as by its
  /// idle animations.
  static const _settles = 0.5;

  /// Takes the light [r], [g] and [b] that the scene has on its own dome in this
  /// frame, [step] seconds after the last one. The scene's opening counts as
  /// the light that the mood was made for. Nightfall, lightning and a scene that
  /// turns off its lights thus change this sky as they change the original one.
  /// A scene that opens nearly black in the mood of a day has its mood's sky
  /// only as its light rises to a hundredth of [scale], and dimmer moods sooner.
  /// [power] is that of the sky's brightness over the light's.
  void takeLight(
    double r,
    double g,
    double b, {
    required double step,
    double scale = 1,
    double power = 1,
  }) {
    if (sceneLight > 0) {
      final by = _grey(r, g, b) / sceneLight;
      for (var i = 0; i < 3; i++) {
        _factor[i] = by > _most ? _most : by;
      }
      return;
    }
    final o = _openings[scene] ?? _open(scene);
    if (o[3] < _settles) {
      o
        ..[0] = r
        ..[1] = g
        ..[2] = b
        ..[3] += step;
    }
    final now = _grey(r, g, b), opened = _grey(o[0], o[1], o[2]);
    _lightless = opened < _nothing && now < _nothing && _bright >= _night;
    // A brighter mood does not ask for more light, as it would dim itself.
    final least = scale * (_bright < 0.1 ? 0.1 * _bright : 0.01);
    final full = opened > least ? opened : least;
    var by = full > 0 ? now / full : 1.0;
    if (by != 1 && power != 1) {
      // alloc: the argument of dart:math's functions is a num
      by = math.pow(by, power).toDouble();
    }
    // Some nights of the original game have a black sky, which a mood for the
    // night makes blue.
    if (opened <= least && _bright < _night && by < 1) by = 1;
    if (by > _most) by = _most;
    for (var i = 0; i < 3; i++) {
      final c = i == 0
          ? r
          : i == 1
          ? g
          : b;
      // The change of the hue, by half of it.
      var hue = 1.0;
      if (now > 0 && opened > 0 && o[i] > 0) {
        hue = c / now / (o[i] / opened);
        hue = 0.5 + 0.5 * (hue > 2 ? 2 : hue);
      }
      _factor[i] = by * hue;
    }
  }

  /// The brightness of the scene's light on its own dome in this frame as a
  /// factor of the one for which this sky was made. Lightning raises it.
  double get light => _grey(_factor[0], _factor[1], _factor[2]);

  /// Whether the scene has given its dome no light since it opened, in the mood
  /// of a day. What lights the original sky is unknown then, and the look leaves
  /// that sky alone. A night's mood paints a black sky blue.
  bool get lightless => _lightless;
  bool _lightless = false;
  static const _nothing = 1e-5;

  /// Half the side of a disc's square, as the tangent of its angle.
  static const _half = 0.03;

  /// The greatest factor, and the brightness below which a mood's sky is that
  /// of a night.
  static const _most = 30.0, _night = 0.15;

  /// The members of the block in the order of its rows.
  static const members = [
    'zenith', 'horizon', 'warm', 'band', 'disc', 'halo', 'square', //
    'cloudSun', 'cloudShade',
  ];

  /// The floats of the block.
  final values = Float32List(members.length * 4);
  late final Uint8List bytes = values.buffer.asUint8List();

  /// The block's role in a frame's plan.
  static final role = FrameRole('LookSky');

  /// Whether the look draws the clouds.
  final bool clouds;
  final double _halo, _haze;

  /// Whether the mood has no disc, such as an evening after the sun has set, and
  /// whether the scene's own disc is left out of the frame. The dome then draws
  /// one in its new place, or none.
  final bool _discless;
  bool get hidesDisc => _placed || _discless;
  bool _placed = false;

  /// Whether the dome draws with the look's sky, and whether things far away
  /// take its colour.
  bool get draws => values[7] > 0 || _halo > 0;
  bool get hazes => _haze > 0;

  /// Whether nothing of the shipped sky is left.
  bool get covers => values[7] >= 1;

  /// Whether the dome has a halo of its own in the place of the shipped one,
  /// which is a card in the colour of the sky that it was made for.
  bool get haloes => covers && _halo > 0;

  /// Takes the unit direction towards the disc of the sun or the moon, which
  /// has a halo while the scene has it [shown]. Without a disc it is the one
  /// towards the scene's sun, or zeros. The dome draws the disc of a sun that is
  /// [placed] away from the scene's own.
  void aim(
    double x,
    double y,
    double z, {
    required bool shown,
    bool placed = false,
  }) {
    for (var k = 0; k < _lit.length; k++) {
      final at = _lit[k] * 4;
      for (var i = 0; i < 3; i++) {
        values[at + i] = _own[at + i] * _factor[i];
      }
    }
    _placed = placed;
    values
      ..[16] = x
      ..[17] = y
      ..[18] = z
      ..[19] = shown && !_discless ? _halo : 0
      ..[35] = placed && !_discless ? _half : 0;
  }

  /// Whether a material draws [part] in the look's sky.
  bool paints(SkyPart part) => switch (part) {
    SkyPart.none => false,
    SkyPart.clouds => clouds,
    // A mood without colours of its own keeps the shipped disc.
    SkyPart.dome => draws,
    SkyPart.halo => haloes,
    _ => values[7] > 0,
  };
}
