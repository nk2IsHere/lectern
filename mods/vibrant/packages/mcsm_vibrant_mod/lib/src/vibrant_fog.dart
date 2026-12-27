// The fog of the look with the beams of the key light and the glow of the
// lamps in the air. A compute pass fills a grid of froxels along the view, a
// second one sums it from near to far. The draw of vibrant_air.dart lays the
// sum over the scene.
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

/// The fog's volume in one builder.
class VibrantFog {
  // The near end of the grid of LookInputs.air.
  static const _near = 0.5;

  /// The froxels along x, y and depth at medium and at high.
  static const medium = (160, 90, 64), high = (240, 135, 96);

  /// The width of a view in pixels from which on the grid has its full size. A
  /// froxel as small as a few pixels shows nothing more.
  static const _fullWidth = 1920;

  (int, int, int)? _size = medium, _grid;
  bool _writable = true;

  /// The frames after a cut that light each slice of the grid.
  static const _settling = 12;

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

  /// The factor of the light from all sides in the last frame.
  double _lit = 1;

  final _block = Float32List(37 * 4);
  late final _bytes = _block.buffer.asUint8List();
  late final _bits = _block.buffer.asUint32List();
  final _last = Float64List(12);

  final _groups = <int>[1, 1, 1], _columns = <int>[1, 1, 1];
  final _blocks = <String, Uint8List>{}, _injectBlocks = <String, Uint8List>{};
  final _mapBlocks = <String, Uint8List>{};
  final _integrateStorage = <String, StorageRef>{};

  /// The froxels are in two volumes that change places in every frame. The one
  /// of the last frame is the history of this one.
  final _turns = [_FogTurn('A'), _FogTurn('B')];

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
    _grid = null;
  }

  /// Whether the frames have the fog.
  bool get enabled => _size != null && _writable;

  /// Adds the passes that fill the volume [LookInputs.air] of [f] with the fog
  /// of [v] and the factors [tint] of the light from all sides in the air.
  /// Returns the block `Fog`, or null for a scene without a light grid and
  /// without a sun of the look's own, which has no fog.
  Uint8List? add(LookInputs f, FogValues v, List<double> tint) {
    final size = _size, list = f.light.list, maps = f.light.sunMaps;
    if (size == null || !_writable || list == null && maps == null) {
      _filled = false;
      return null;
    }
    final density = v.scatteringOf(
      f.light.fogDensity,
      f.light.fogStart,
      f.light.fogOpacity,
    );
    final (w, h, d) = _gridOf(f);
    _fill(f, v, density, w, h, d, tint);
    final now = _turns[_frame & 1], before = _turns[1 - (_frame & 1)];
    final scatter = f.volume(now.volume, w, h, d, format);
    final history = f.volume(before.volume, w, h, d, format);
    volumeOf(f);
    final block = _blocks['Fog'] = f.block('vibrant fog', _bytes);
    _groups
      ..[0] = _columns[0] = (w + 7) ~/ 8
      ..[1] = _columns[1] = (h + 7) ~/ 8
      ..[2] = d;
    _reachOf(f, w, h);
    if (list == null) {
      f.dispatch(
        now.inject,
        'Vibrant/fog_inject_maps.comp',
        _groups,
        blocks: _mapBlocks
          ..['Fog'] = block
          ..['SunMaps'] = f.block('vibrant sun maps', _bytesOf(maps!))
          ..['Lamps'] = f.light.lamps!,
        textures: now.mapTextures
          ..['history'] = history
          ..['sunNear'] = f[FrameInput.sunNear]!
          ..['sunFar'] = f[FrameInput.sunFar]!
          ..['lampShadows'] = f[FrameInput.lampShadows]!
          ..['glassColour'] = f[FrameInput.glassShadow] ?? _noGlass
          ..['fogReach'] = _reach,
        storage: now.storage..['scatter'] = f.image(now.volume),
      );
    } else {
      f.dispatch(
        now.inject,
        'Vibrant/fog_inject.comp',
        _groups,
        blocks: _injectBlocks
          ..['Fog'] = block
          ..['LightList'] = list,
        textures: now.injectTextures
          ..['history'] = history
          ..['shadowMaps'] = f[FrameInput.shadowMaps]!
          ..['shadowCascades'] = f[FrameInput.shadowCascades]!
          ..['lightGrid'] = f[FrameInput.lightGrid]!
          ..['lightGridSlices'] = f[FrameInput.lightGridSlices]!
          ..['glassColour'] = f[FrameInput.glassShadow] ?? _noGlass
          ..['fogReach'] = _reach,
        storage: now.storage..['scatter'] = f.image(now.volume),
      );
    }
    f.dispatch(
      now.integrate,
      'Vibrant/fog_integrate.comp',
      _columns,
      blocks: _blocks,
      textures: now.integrateTextures
        ..['scatter'] = scatter
        ..['fogReach'] = _reach,
      storage: _integrateStorage..['integrated'] = f.image(LookInputs.air),
    );
    return block;
  }

  static const format = 'R16G16B16A16_FLOAT';

  /// The volume with the sum of the air that [add] fills.
  TargetTexture volumeOf(LookInputs f) {
    final (w, h, d) = _gridOf(f);
    return f.volume(LookInputs.air, w, h, d, format);
  }

  /// The froxels of the grid for the view of [f].
  (int, int, int) _gridOf(LookInputs f) {
    final (w, h, d) = _size!;
    final had = _grid;
    final width = f.width < _fullWidth ? f.width * w ~/ _fullWidth : w;
    if (had != null && had.$1 == width) return had;
    _filled = false;
    // alloc: a change of the view's size or of the option
    return _grid = (width, (width * h / w).ceil(), d);
  }

  /// Adds the passes that find how far the view shows the air of each of the [w]
  /// by [h] columns.
  void _reachOf(LookInputs f, int w, int h) {
    final columns = f.storage('fogColumns', w, h, 'R32_FLOAT');
    _reach = f.storage('fogReach', w, h, 'R32_FLOAT');
    f
      ..dispatch(
        'fogReach',
        'Vibrant/fog_reach.comp',
        _columns,
        blocks: _blocks,
        textures: _reachTextures..['depth'] = f[FrameInput.depth]!,
        storage: _reachStorage..['fogColumns'] = f.image('fogColumns'),
      )
      ..dispatch(
        'fogReachWide',
        'Vibrant/fog_reach_wide.comp',
        _columns,
        blocks: _blocks,
        textures: _wideTextures..['fogColumns'] = columns,
        storage: _wideStorage..['fogReach'] = f.image('fogReach'),
      );
  }

  late TextureRef _reach;
  final _reachTextures = <String, TextureRef>{};
  final _wideTextures = <String, TextureRef>{};
  final _reachStorage = <String, StorageRef>{};
  final _wideStorage = <String, StorageRef>{};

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
    // The history fades over the same time at each frame rate, a fifth of a
    // second, which gathers enough places for a calm beam. A game that stands
    // still keeps more of it. After a cut each frame counts alike, the first
    // one three times for its more samples.
    // alloc: the argument of dart:math's functions is a num, as below
    var keep = f.step > 0 ? math.exp(-f.step * 5) : 0.97;
    if (keep > 0.97) keep = 0.97;
    if (keep < 0.8) keep = 0.8;
    final gathered = (_frame + 2) / (_frame + 3);
    if (keep > gathered) keep = gathered;
    if (fresh) keep = 0;
    // From there on each slice takes its turn every second frame, over the same
    // time.
    final turns = _frame >= _settling;
    if (turns) keep *= keep;
    final lit = v.lit(l.sky?.light ?? 1), flash = fresh ? 0.0 : lit - _lit;
    _lit = lit;
    final sun = v.sun * 0.25, air = v.ambient;
    final key = l.keyColour, sky = l.fogDensity > 0 ? l.fogColour : l.ambient;
    final grey = 0.3 * key[0] + 0.59 * key[1] + 0.11 * key[2];
    b
      ..[3] = c.near
      ..[7] = c.far
      ..[11] = turns ? 1.0 + (_frame & 1) : 0
      // The scenes without a light list are those of display values, which the
      // look has turned into linear light by now.
      ..[15] = l.list == null ? 1 : 0
      ..[19] = keep
      ..[32] = w.toDouble()
      ..[33] = h.toDouble()
      ..[34] = d.toDouble()
      ..[35] = (_frame & 1023).toDouble()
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
      ..[131] = v.lampShafts
      ..[135] = v.smoke
      ..[143] = v.hides
      ..[144] = v.far;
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
        ..[52 + i] = air * v.inLight(sky, i) * tint[i] * lit
        ..[23 + 4 * i] = air * v.inLight(sky, i) * tint[i] * flash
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
}

/// The names and the bindings of the fog's passes in every second frame, kept
/// from frame to frame.
class _FogTurn {
  // alloc-cold: twice per builder.
  _FogTurn(String name)
    : volume = 'fogScatter$name',
      inject = 'fogInject$name',
      integrate = 'fogIntegrate$name';
  final String volume, inject, integrate;
  final injectTextures = <String, TextureRef>{};
  final mapTextures = <String, TextureRef>{};
  final integrateTextures = <String, TextureRef>{};
  final storage = <String, StorageRef>{};
}
