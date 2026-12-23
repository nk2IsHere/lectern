// The fog of the look with the beams of the key light and the glow of the
// lamps in the air. A compute pass fills a grid of froxels along the view, a
// second one sums it from near to far and a full-screen draw lays the sum
// over the scene.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

import 'fog_values.dart';

/// The glass of a frame that has none.
// alloc: once
final _noGlass = ConstantTexture(
  'R8G8B8A8_UNORM',
  Uint8List.fromList(const [255, 255, 255, 255]),
);

/// The option of the fog, `off` or `high`. Medium by default.
const vibrantShaftsKey = 'Vibrant - Light Shafts';

/// The fog's passes in one builder. They run before the blended surfaces and
/// the particles draw, which take the fog at their own depth.
class VibrantFog {
  // The near end of the grid of LookInputs.air.
  static const _near = 0.5;

  /// The froxels along x, y and depth at medium and at high.
  static const medium = (160, 90, 64), high = (240, 135, 96);

  (int, int, int)? _size = medium;
  bool _writable = true;

  /// False until a frame has filled the grid, which holds the froxels of
  /// that frame from then on.
  bool _filled = false;

  /// The inputs of the frame that filled it. The listing of a scene's passes
  /// has inputs of its own.
  LookInputs? _inputs;
  int _frame = 0;

  /// The game's time for the moving rays, which starts anew after an hour to
  /// keep its precision.
  double _time = 0;

  /// The lowest height of the camera in the scene so far, which is close to
  /// the ground.
  double _lowest = 0;
  String? _scene;

  final _block = Float32List(36 * 4);
  late final _bytes = _block.buffer.asUint8List();
  late final _bits = _block.buffer.asUint32List();
  final _last = Float64List(12);

  final _groups = <int>[1, 1, 1], _columns = <int>[1, 1, 1];
  final _blocks = <String, Uint8List>{}, _injectBlocks = <String, Uint8List>{};
  final _injectTextures = <String, TextureRef>{};
  final _mapBlocks = <String, Uint8List>{};
  final _mapTextures = <String, TextureRef>{};
  final _injectStorage = <String, StorageRef>{};
  final _wideGroups = <int>[1, 1, 1];
  final _wideTextures = <String, TextureRef>{};
  final _wideStorage = <String, StorageRef>{};
  final _shaftTextures = <String, TextureRef>{};
  final _shaftStorage = <String, StorageRef>{};
  final _integrateTextures = <String, TextureRef>{};
  final _integrateStorage = <String, StorageRef>{};
  final _applyTextures = <String, TextureRef>{};

  /// Takes the player's options [prefs].
  void optionsChanged(Map<String, Object?> prefs) {
    final size = switch (prefs[vibrantShaftsKey]) {
      'off' => null,
      'high' => high,
      _ => medium,
    };
    _writable = '${prefs[FrameLooks.noVolumesKey]}' != '1';
    // Another option keeps the light that the last frames have gathered.
    if (!identical(size, _size)) _filled = false;
    _size = size;
  }

  /// Whether the frames have the fog.
  bool get enabled => _size != null && _writable;

  /// Adds the fog of [v] over the scene of [f] with the factors [tint] of the
  /// light from all sides in the air. A scene without a light grid
  /// and without a sun of the look's own has none.
  void add(LookInputs f, FogValues v, [List<double> tint = const [1, 1, 1]]) {
    final size = _size, list = f.light.list, maps = f.light.sunMaps;
    final target = f[FrameInput.sceneColour];
    if (size == null ||
        !_writable ||
        list == null && maps == null ||
        target is! TargetTexture) {
      _filled = false;
      return;
    }
    final density = v.scatteringOf(
      f.light.fogDensity,
      f.light.fogStart,
      f.light.fogOpacity,
    );
    final (w, h, d) = size;
    const format = 'R16G16B16A16_FLOAT';
    final scatter = f.volume('fogScatter', w, h, d, format);
    final history = f.volume('fogHistory', w, h, d, format);
    final integrated = f.volume(LookInputs.air, w, h, d, format);
    final shapes = v.shafts > 0;
    if (shapes) f.volume('fogSum', w, h, d, format);
    _fill(f, v, density, w, h, d, tint);
    final block = _blocks['Fog'] = f.block('vibrant fog', _bytes);
    _groups
      ..[0] = _columns[0] = (w + 7) ~/ 8
      ..[1] = _columns[1] = (h + 7) ~/ 8
      ..[2] = d;
    if (list == null) {
      f.dispatch(
        'fogInject',
        'Vibrant/fog_inject_maps.comp',
        _groups,
        blocks: _mapBlocks
          ..['Fog'] = block
          ..['SunMaps'] = f.block('vibrant sun maps', _bytesOf(maps!))
          ..['Lamps'] = f.light.lamps!,
        textures: _mapTextures
          ..['history'] = history
          ..['sunNear'] = f[FrameInput.sunNear]!
          ..['sunFar'] = f[FrameInput.sunFar]!
          ..['lampShadows'] = f[FrameInput.lampShadows]!
          ..['glassColour'] = f[FrameInput.glassShadow] ?? _noGlass,
        storage: _injectStorage..['scatter'] = f.image('fogScatter'),
      );
    } else {
      f.dispatch(
        'fogInject',
        'Vibrant/fog_inject.comp',
        _groups,
        blocks: _injectBlocks
          ..['Fog'] = block
          ..['LightList'] = list,
        textures: _injectTextures
          ..['history'] = history
          ..['shadowMaps'] = f[FrameInput.shadowMaps]!
          ..['shadowCascades'] = f[FrameInput.shadowCascades]!
          ..['lightGrid'] = f[FrameInput.lightGrid]!
          ..['lightGridSlices'] = f[FrameInput.lightGridSlices]!
          ..['glassColour'] = f[FrameInput.glassShadow] ?? _noGlass,
        storage: _injectStorage..['scatter'] = f.image('fogScatter'),
      );
    }
    f.dispatch(
      'fogIntegrate',
      'Vibrant/fog_integrate.comp',
      _columns,
      blocks: _blocks,
      textures: _integrateTextures..['scatter'] = scatter,
      storage: _integrateStorage
        ..['integrated'] = f.image(shapes ? 'fogSum' : LookInputs.air)
        ..['history'] = f.image('fogHistory'),
    );
    if (shapes) _shape(f, w, h, d, format);
    f.draw(
      'fogApply',
      'Vibrant/fog_apply.frag',
      target: target,
      blocks: _blocks,
      textures: _applyTextures
        ..['integrated'] = integrated
        ..['depth'] = f[FrameInput.depth]!,
      over: true,
    );
  }

  /// Raises the contrast of the beams in the sum `fogSum` on its way to the
  /// volume that the draws read.
  void _shape(LookInputs f, int w, int h, int d, String format) {
    final across = (w + 7) ~/ 8, down = (h + 7) ~/ 8;
    final sum = f.volume('fogSum', w, h, d, format);
    final wide = f.volume('fogWide', across, down, d, format);
    _wideGroups
      ..[0] = (across + 7) ~/ 8
      ..[1] = (down + 7) ~/ 8
      ..[2] = d;
    f
      ..dispatch(
        'fogWide',
        'Vibrant/fog_wide.comp',
        _wideGroups,
        blocks: _blocks,
        textures: _wideTextures..['summed'] = sum,
        storage: _wideStorage..['wide'] = f.image('fogWide'),
      )
      ..dispatch(
        'fogShafts',
        'Vibrant/fog_shafts.comp',
        _groups,
        blocks: _blocks,
        textures: _shaftTextures
          ..['summed'] = sum
          ..['wide'] = wide,
        storage: _shaftStorage..['integrated'] = f.image(LookInputs.air),
      );
  }

  /// The bytes of [rows], one view while they are the same object.
  Uint8List _bytesOf(Float32List rows) {
    if (!identical(rows, _rows)) {
      _rows = rows;
      // alloc: once per scene
      _rowBytes = rows.buffer.asUint8List();
    }
    return _rowBytes;
  }

  Float32List? _rows;
  Uint8List _rowBytes = Uint8List(0);

  void _fill(
    LookInputs f,
    FogValues v,
    double density,
    int w,
    int h,
    int d,
    List<double> tint,
  ) {
    final c = f.view, l = f.light, b = _block, last = _last;
    final fresh = f.reset || !_filled || !identical(f, _inputs);
    _filled = true;
    _inputs = f;
    _frame = fresh ? 0 : _frame + 1;
    _time = _time < 3600 ? _time + f.step : 0;
    if (f.scene != _scene || c.position[1] < _lowest) {
      _scene = f.scene;
      _lowest = c.position[1];
    }
    for (var i = 0; i < 3; i++) {
      b
        ..[i] = c.position[i]
        ..[4 + i] = c.right[i] * c.tanX
        ..[8 + i] = c.up[i] * c.tanY
        ..[12 + i] = c.forward[i];
      if (fresh) _keepCamera(c, i);
      for (var k = 0; k < 4; k++) {
        b[16 + 4 * k + i] = last[3 * k + i];
      }
      _keepCamera(c, i);
    }
    final far = v.distance < c.far ? v.distance : c.far;
    // The history fades over the same time at each frame rate. A game that
    // stands still keeps more of it.
    // alloc: the argument of dart:math's functions is a num, as below
    var keep = f.step > 0 ? math.exp(-f.step * 11) : 0.94;
    if (keep > 0.94) keep = 0.94;
    if (keep < 0.6) keep = 0.6;
    if (fresh) keep = 0;
    final sun = v.sun * 0.25, air = v.ambient;
    final key = l.keyColour, sky = l.fogDensity > 0 ? l.fogColour : l.ambient;
    final grey = 0.3 * key[0] + 0.59 * key[1] + 0.11 * key[2];
    b
      ..[3] = c.near
      ..[7] = c.far
      ..[15] = fresh ? 6 : 2
      ..[19] = keep
      ..[32] = w.toDouble()
      ..[33] = h.toDouble()
      ..[34] = d.toDouble()
      ..[35] = fresh ? 0.5 : _offsets[_frame & 7]
      ..[36] = _near
      ..[37] = far
      // alloc: as above
      ..[38] = math.log(far / _near)
      ..[39] = _time
      ..[40] = density
      ..[41] = v.heightFalloff
      ..[42] = v.base ?? _lowest
      ..[43] = v.rays
      ..[47] = v.sun > 0 ? l.cascades.toDouble() : 0
      ..[51] = v.clear
      ..[56] = v.anisotropy
      ..[57] = v.lamps * 0.25
      ..[58] = v.largest
      ..[59] = v.sky
      // alloc: as above
      ..[63] = math.exp(f.exposureStops * math.ln2)
      ..[64] = f.width.toDouble()
      ..[65] = f.height.toDouble()
      ..[66] = sun
      ..[67] = 1 / v.rayWidth
      ..[136] = v.shafts
      ..[137] = v.start
      ..[138] = v.even
      ..[139] = v.cells
      ..[143] = v.hides;
    // The level axis across the light, any one below a light from straight
    // above.
    final x = l.keyDirection[2], z = -l.keyDirection[0];
    // alloc: as above
    final long = math.sqrt(x * x + z * z);
    b
      ..[140] = long > 1e-4 ? x / long : 1
      ..[141] = 0
      ..[142] = long > 1e-4 ? z / long : 0;
    for (var i = 0; i < 3; i++) {
      b
        ..[44 + i] = sun * v.sunTint[i] * (key[i] + (grey - key[i]) * v.whiten)
        ..[48 + i] = l.keyDirection[i]
        ..[52 + i] = air * sky[i] * tint[i]
        ..[128 + i] = v.beam[i] * 0.25
        ..[132 + i] = v.beamFrom[i]
        ..[60 + i] = l.shadowBias[i];
    }
    for (var i = 0; i < 4; i++) {
      b[68 + i] = l.tint[i];
      _bits[76 + i] = l.mask[i];
    }
    _bits[72] = l.cascadeLayers;
    b.setAll(80, l.faces);
  }

  /// Keeps component [i] of the camera [c] for the next frame.
  void _keepCamera(LookCamera c, int i) {
    _last
      ..[i] = c.position[i]
      ..[3 + i] = c.right[i] / c.tanX
      ..[6 + i] = c.up[i] / c.tanY
      ..[9 + i] = c.forward[i];
  }

  /// The depth offsets of the froxels in eight frames, the Halton sequence
  /// in base 2.
  static const _offsets = [
    0.5, 0.25, 0.75, 0.125, 0.625, 0.375, 0.875, 0.0625, //
  ];
}
