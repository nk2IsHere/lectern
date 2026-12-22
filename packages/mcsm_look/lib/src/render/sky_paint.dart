// The sky of a build-time mod's look. The meshes of the dome, the clouds, the
// disc and the stars draw with programs that read these values
// (shaders/effects/bodies/look_sky.glsl).
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart' show FrameRole;

/// What a material of the sky draws. The order is the one of the numbers that
/// the shaders read.
enum SkyPart { none, dome, clouds, disc, stars }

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
  }) : _halo = haloStrength,
       _haze = haze {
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
    final side = 0.3 * warmShare;
    for (var i = 0; i < 3; i++) {
      final c = horizon[i] + (warm[i] - horizon[i]) * side;
      // alloc: once per mood, the argument of dart:math's functions is a num
      fog[i] = math.pow(c < 0 ? 0 : c, 1 / 2.2).toDouble();
    }
    fog[3] = share;
  }

  /// The colour around the horizon in display values, which the scene's own fog
  /// takes by the share in the last number.
  final fog = Float64List(4);

  /// Returns component [i] of the scene's fog colour [own] in this sky.
  double fogOf(int i, double own) => own + (fog[i] - own) * fog[3];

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

  /// Whether the dome draws with the look's sky, and whether things far away
  /// take its colour.
  bool get draws => values[7] > 0 || _halo > 0;
  bool get hazes => _haze > 0;

  /// Whether nothing of the shipped sky is left.
  bool get covers => values[7] >= 1;

  /// Takes the unit direction towards the disc of the sun or the moon, which
  /// has a halo while the scene has it [shown]. Without a disc it is the one
  /// towards the scene's sun, or zeros. [fades] is true in a frame whose clouds
  /// take the haze by themselves, since no pass of the look reaches them.
  void aim(
    double x,
    double y,
    double z, {
    required bool shown,
    required bool fades,
  }) {
    values
      ..[16] = x
      ..[17] = y
      ..[18] = z
      ..[19] = shown ? _halo : 0
      ..[35] = fades && _haze > 0 ? 1 : 0;
  }

  /// Whether a material draws [part] in the look's sky.
  bool paints(SkyPart part) => switch (part) {
    SkyPart.none => false,
    SkyPart.clouds => clouds,
    // A mood without colours of its own keeps the shipped disc.
    SkyPart.dome => draws,
    _ => values[7] > 0,
  };
}
