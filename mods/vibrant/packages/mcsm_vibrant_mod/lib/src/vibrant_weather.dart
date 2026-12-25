// The embers, the dust and the rain in the air. One instanced draw lays all of
// them over the scene and a second one adds the embers to the bloom. The vertex
// stage finds the place of each particle from its number and the time
// (shaders/Vibrant/bodies/weather.glsl).
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

import 'vibrant_air.dart';
import 'vibrant_values.dart';
import 'weather_values.dart';

/// The particles of one builder.
class VibrantWeather {
  /// The most particles of a kind. A camera sees a seventh to a quarter of them.
  static const mostEmbers = 1200, mostDust = 1200, mostRain = 1600;

  /// The sides of the boxes of the kinds in metres.
  static const embersSide = 24.0, dustSide = 20.0, rainSide = 28.0;

  /// The metres per second with which a drop falls, and the share of the wind
  /// that an ember follows.
  static const falls = 13.0, follows = 0.7;

  /// The seconds after which the waves of the shader start again.
  static const _round = 64.0;

  /// The rows of the block `Weather`.
  static const rows = 15;

  /// The seconds of the game that the scene has run.
  double _time = 0;
  String? _scene;

  final _cover = Float32List(rows * 4), _glow = Float32List(rows * 4);
  late final _coverBytes = _cover.buffer.asUint8List();
  late final _glowBytes = _glow.buffer.asUint8List();
  final _vertexBlocks = <String, Uint8List>{}, _blocks = <String, Uint8List>{};
  final _vertexTextures = <String, TextureRef>{};
  final _textures = <String, TextureRef>{};

  /// Moves the time on by the step of the frame [f]. It holds with the game.
  void step(LookInputs f) {
    if (f.listing) return;
    if (f.scene != _scene) {
      _scene = f.scene;
      _time = 0;
    }
    _time += f.step;
  }

  /// Lays the particles of [v] over the scene of [f] behind the air of [air].
  void add(LookInputs f, VibrantValues v, VibrantAir air) {
    final w = v.weather, scene = f[FrameInput.sceneColour];
    if (!w.any || scene is! TargetTexture || f[FrameInput.depth] == null) {
      return;
    }
    _fill(f, v);
    _draw(f, 'weather', scene, _coverBytes, _count(w, all: true), air);
  }

  /// Adds the embers of [v] to the bloom's first level [target], which has
  /// [height] pixels. [add] has run in this frame.
  void addGlow(
    LookInputs f,
    VibrantValues v,
    VibrantAir air,
    TargetTexture target,
    int height,
  ) {
    if (v.weather.embers <= 0 || f[FrameInput.depth] == null) return;
    final ratio = f.height / height;
    _glow
      ..setAll(0, _cover)
      ..[16] = _cover[16] * ratio
      ..[17] = ratio
      ..[18] = v.glow
      ..[19] = 0
      ..[58] = 0;
    final count = _count(v.weather, all: false);
    _draw(f, 'weatherGlow', target, _glowBytes, count, air, add: true);
  }

  void _draw(
    LookInputs f,
    String name,
    TargetTexture target,
    Uint8List bytes,
    int count,
    VibrantAir air, {
    bool add = false,
  }) {
    final block = f.block(name, bytes), fog = air.fog;
    _vertexBlocks
      ..clear()
      ..['Weather'] = block;
    _vertexTextures.clear();
    if (fog != null) {
      _vertexBlocks['Fog'] = fog;
      _vertexTextures['integrated'] = air.volumeOf(f);
    }
    f.drawInstances(
      name,
      fog != null ? 'Vibrant/weather_fog.vert' : 'Vibrant/weather.vert',
      'Vibrant/weather.frag',
      count,
      target: target,
      vertexBlocks: _vertexBlocks,
      vertexTextures: _vertexTextures,
      blocks: _blocks..['Weather'] = block,
      textures: _textures..['depth'] = f[FrameInput.depth]!,
      add: add,
    );
  }

  static int _count(WeatherValues w, {required bool all}) {
    final embers = (w.embers * mostEmbers).ceil();
    return all
        ? embers + (w.dust * mostDust).ceil() + (w.rain * mostRain).ceil()
        : embers;
  }

  /// The metres that wind of 1 metre per second has blown after [t] seconds and
  /// its speed then, with the [gusts] of three swells.
  static double blown(double t, double gusts) =>
      t +
      gusts *
          // alloc: the arguments of dart:math's functions are nums
          (0.5 / 0.47 * math.sin(0.47 * t) +
              // alloc: as above
              0.3 / 1.13 * math.sin(1.13 * t) +
              // alloc: as above
              0.2 / 2.39 * math.sin(2.39 * t));
  static double speedAt(double t, double gusts) =>
      1 +
      gusts *
          // alloc: as above
          (0.5 * math.cos(0.47 * t) +
              // alloc: as above
              0.3 * math.cos(1.13 * t) +
              // alloc: as above
              0.2 * math.cos(2.39 * t));

  void _fill(LookInputs f, VibrantValues v) {
    final w = v.weather, c = f.view, l = f.light, b = _cover;
    for (var i = 0; i < 3; i++) {
      b
        ..[i] = c.position[i]
        ..[4 + i] = c.right[i] / c.tanX
        ..[8 + i] = c.up[i] / c.tanY
        ..[12 + i] = c.forward[i]
        ..[52 + i] = l.fogColour[i];
    }
    // The camera's exposure is a factor of display values where a scene has
    // these.
    final stops = f.displayValues ? 2.2 * f.exposureStops : f.exposureStops;
    // alloc: the arguments of dart:math's functions are nums, as below
    final exposed = math.exp(stops * math.ln2);
    final angle = w.windDirection * math.pi / 180;
    // alloc: as above
    final x = math.sin(angle), z = math.cos(angle);
    final way = w.windSpeed * blown(_time, w.gusts);
    final now = w.windSpeed * speedAt(_time, w.gusts);
    // alloc: as above
    final long = math.sqrt(now * now + falls * falls);
    b
      ..[3] = c.near
      ..[7] = c.far
      ..[11] = exposed
      ..[15] = f.displayOutput ? 1 : 0
      ..[16] = 2 * c.tanY / f.height
      ..[17] = 1
      ..[18] = 1
      ..[19] = f.displayValues ? 1 : 0
      ..[20] = embersSide
      ..[21] = dustSide
      ..[22] = rainSide
      ..[23] = _time % _round
      ..[24] = now * x / long
      ..[25] = -falls / long
      ..[26] = now * z / long
      ..[27] = w.rainLength
      ..[43] = w.embersSize
      ..[47] = w.dustSize
      ..[55] = l.fogDensity
      ..[56] = l.fogStart
      ..[57] = l.fogOpacity
      ..[58] = 1;
    _kind(
      0,
      embersSide,
      way * follows,
      w.embersRise,
      x,
      z,
      w.embers * mostEmbers,
    );
    _kind(1, dustSide, way, -w.dustFall, x, z, w.dust * mostDust);
    _kind(2, rainSide, way, -falls, x, z, w.rain * mostRain);
    // The light of the sky falls on the dust and on the rain as on the fog.
    final lit = v.fog.lit(l.sky?.light ?? 1);
    for (var i = 0; i < 3; i++) {
      b
        ..[40 + i] = w.embersColour[i]
        ..[44 + i] = w.dustColour[i] * lit
        ..[48 + i] = w.rainColour[i] * lit;
    }
  }

  /// Sets the row `drift` of the kind [k], which has gone [way] metres along
  /// [x] and [z] and rises by [up] metres per second.
  void _kind(
    int k,
    double side,
    double way,
    double up,
    double x,
    double z,
    double count,
  ) => _cover
    ..[28 + 4 * k] = way * x / side % 8
    ..[29 + 4 * k] = up * _time / side % 8
    ..[30 + 4 * k] = way * z / side % 8
    ..[31 + 4 * k] = count.ceilToDouble();
}
