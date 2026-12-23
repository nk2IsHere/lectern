// The bounce light of the look. An isolate cuts the shown scene into cells
// that line up with its blocks. Compute passes gather the light that comes to
// the open sides of the cells and to probes between them, and the surfaces of
// the scene read it (SurfaceLight.bounce). The passes rest once the light has
// settled and start again when a lamp or the sky changes.
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_gi/prismarine_gi.dart';

import 'bounce_grid.dart';
import 'bounce_values.dart';
import 'bounce_volume.dart';
import 'vibrant_values.dart';

/// The option of the bounce light, `medium` or `high`. Off by default, which
/// keeps Enlighten and the ambient colours.
const vibrantBounceKey = 'Vibrant - Bounce Light';

/// The cells and the probes of a scene at most, the sides of an update with
/// their rays, and the rounds over all sides until the light has settled.
typedef BounceQuality = ({
  int cells,
  int probes,
  int sides,
  int rays,
  int rounds,
});

/// The light of the surroundings of the shown scene in one builder.
class VibrantBounce {
  VibrantBounce(this._folder);
  final String _folder;

  static const BounceQuality medium = (
    cells: 10000000,
    probes: 6000,
    sides: 16384,
    rays: 16,
    rounds: 40,
  );
  static const BounceQuality high = (
    cells: 18000000,
    probes: 8192,
    sides: 32768,
    rays: 24,
    rounds: 64,
  );

  /// The rays and the probes of an update of the probes.
  static const _probeRays = 128, _probes = 256;

  /// The texels of a row in the textures of the sides, as
  /// `bodies/look_sides.glsl` has them.
  static const sideRow = 2048;

  /// The updates of the sides in a frame while a scene has no light yet, and
  /// the rounds that they last.
  static const _rush = 6, _rushRounds = 4;

  BounceQuality? _quality;
  BounceValues _values = BounceValues();
  String? _scene, _loading;
  String? problem;

  BounceCopy? _copy;
  GiProbes? _p;
  BounceLight? _light;

  /// The next side of the updates, the rounds over all sides since the light
  /// changed, and those of the whole scene.
  int _first = 0, _round = 0, _turn = 0;

  /// The rounds of the probes since the light changed.
  double _probeStart = 0;

  /// The frames that still write the cells into their volume. A frame that never
  /// reached the GPU would leave it empty.
  int _cellFrames = 0;

  final _updates = <_Update>[];
  final _groups = <int>[1, 1, 1], _rows = <int>[1, 1, 1];
  final _cellGroups = <int>[1, 1, 1];
  final _bounce = Float32List((7 + LookLight.mostLamps * 4) * 4);
  late final _bounceBytes = Uint8List.sublistView(_bounce);
  late final _bounceWords = Uint32List.sublistView(_bounce);

  /// The strength of each lamp as the passes last took it, which follows a
  /// flicker slowly, and the light that the last change left.
  final _lamps = Float64List(LookLight.mostLamps * 3);
  final _settled = Float64List(LookLight.mostLamps * 3 + 9);
  int _lampCount = -1;

  final _sideTextures = <String, TextureRef>{};
  final _sideStorage = <String, StorageRef>{};
  final _copyTextures = <String, TextureRef>{};
  final _copyStorage = <String, StorageRef>{};
  final _cellStorage = <String, StorageRef>{};
  final _cellBlocks = <String, Uint8List>{};
  final _traceTextures = <String, TextureRef>{};
  final _traceStorage = <String, StorageRef>{};
  final _blendTextures = <String, TextureRef>{};
  final _blendStorage = <String, StorageRef>{};
  final _blendCopies = <String, TextureRef>{};
  final _blendCopyStorage = <String, StorageRef>{};
  final _view = Float32List(16);
  late final _viewBytes = Uint8List.sublistView(_view);
  final _viewBlocks = <String, Uint8List>{};
  final _viewTextures = <String, TextureRef>{};
  final _depthTextures = <String, TextureRef>{};
  final _sceneTextures = <String, TextureRef>{};
  final _sceneStorage = <String, StorageRef>{};

  /// The samplers of the programs, s5 as the parts of prismarine_gi name it.
  static const _samplers = {5: LookInputs.linear};
  static const _format = 'R16G16B16A16_FLOAT';

  /// Returns the light of [scene], or null until it has one.
  BounceLight? lightOf(String scene) => scene == _scene ? _light : null;

  /// A number that changes when the light of the shown scene comes or goes.
  int version = 0;

  /// The copies by scene, kept for the last scenes.
  static final _copies = <String, BounceCopy?>{};
  static const _kept = 2;

  // alloc-cold: a change of an option.
  void optionsChanged(Map<String, Object?> prefs) {
    _quality = switch (prefs[vibrantBounceKey]) {
      'medium' => medium,
      'high' => high,
      _ => null,
    };
    _scene = null;
    if (_quality == null) _drop();
  }

  // alloc-cold: a change of the scene or of an option.
  void _drop() {
    _p = null;
    _copy = null;
    if (_light != null) version++;
    _light = null;
  }

  // alloc-cold: as above.
  void _enter(LookInputs f) {
    _scene = f.scene;
    _drop();
    problem = null;
    final file = '$_folder/bounce.yml';
    try {
      _values = BounceValues.read(File(file).readAsStringSync(), f.scene);
    } on FormatException catch (e) {
      problem = 'vibrant: ${e.message} The bounce light keeps its values.';
    } on FileSystemException catch (e) {
      problem = 'vibrant: $file cannot be read, ${e.message}.';
    }
  }

  String _keyOf(String scene) => '$scene ${_quality!.cells} ${_values.box}';

  // alloc-cold: once per scene.
  BounceSet _setOf(LookInputs f) => (
    folder: f.folder,
    meshes: f.meshes(),
    materials: '$_folder/materials.yml',
    box:
        _values.box ??
        playedBox([
          for (final a in f.source?.agents ?? const <SceneAgent>[]) a.position,
        ]),
    cells: _quality!.cells,
    probes: _quality!.probes,
  );

  // alloc-cold: once per scene.
  void _load(LookInputs f) {
    final key = _keyOf(f.scene);
    if (_copies.containsKey(key)) return _take(_copies[key]);
    if (_loading != null) return;
    _loading = key;
    final set = _setOf(f);
    Isolate.run(() => buildBounceCopy(set)).then(
      (v) => _keep(key, v),
      onError: (Object e) {
        problem = 'vibrant: the bounce light of ${f.scene} failed, $e';
        _keep(key, null);
      },
    );
  }

  // alloc-cold: once per scene.
  void _keep(String key, BounceCopy? copy) {
    if (_loading == key) _loading = null;
    _copies[key] = copy;
    while (_copies.length > _kept) {
      _copies.remove(_copies.keys.first);
    }
  }

  // alloc-cold: once per scene, for a tool that cannot wait for an isolate.
  /// Builds the copy of the scene of [f] at once.
  void loadNow(LookInputs f) {
    if (_quality == null) return;
    if (f.scene != _scene) _enter(f);
    final key = _keyOf(f.scene);
    if (!_copies.containsKey(key)) _keep(key, buildBounceCopy(_setOf(f)));
  }

  // alloc-cold: once per scene.
  void _take(BounceCopy? copy) {
    if (copy == null) return;
    _copy = copy;
    final p = _p = GiProbes(copy.probes)
      ..raysPerProbe = _probeRays
      ..probesPerUpdate = _probes
      ..hysteresis = 0.95;
    p.host
      ..[0] = _values.strength
      ..[1] = _values.mood
      ..[2] = _values.ambient;
    p.advance();
    final block = Uint8List.fromList(p.block.bytes);
    _light = BounceLight(
      block: block,
      probes: BufferTexture(p.probeBytes, 'R32G32B32A32_FLOAT'),
      irradiance: const TargetTexture('look.giIrradiance'),
      distance: const TargetTexture('look.giDistance'),
      cells: const TargetTexture('look.giCells', layers: 0),
      sides: const TargetTexture('look.giSides'),
      sidesLamps: const TargetTexture('look.giSidesLamps'),
    );
    _restart();
    version++;
  }

  void _restart() {
    _p!.restart();
    _first = _round = _turn = 0;
    _probeStart = 0;
    _lampCount = -1;
    _cellFrames = 4;
  }

  /// Adds the updates of the light to the frame [f] in the mood [mood], before
  /// its surfaces draw.
  void update(LookInputs f, VibrantValues mood) {
    final q = _quality;
    if (q == null) return;
    if (f.scene != _scene) _enter(f);
    // Display values have no surfaces that read the light. Only the views show
    // it there.
    if (f.displayValues && _values.view == 0) return;
    if (_p == null) {
      _load(f);
      if (_p == null) return;
    }
    final p = _p!, grid = _copy!.grid;
    _fillLights(f, p, mood);
    _targets(f, p, grid, q);
    if (_cellFrames > 0) _writeCells(f, grid, p);
    final rush = _values.rush, fresh = rush != null || _turn < _rushRounds;
    final all = fresh ? rush ?? _rush : 1;
    var u = 0;
    for (; u < all && _round < q.rounds; u++) {
      _updateSides(f, grid, q, p, u);
    }
    // The probes follow the sides and rest a few rounds after them.
    if (p.cycles - _probeStart < q.rounds * 0.5 + 4 || _round < q.rounds) {
      for (var i = 0; i < (fresh ? all : 1); i++) {
        _updateProbes(f, p, i);
      }
    }
  }

  /// Declares the textures. They keep their texels while the passes rest.
  void _targets(LookInputs f, GiProbes p, BounceGrid g, BounceQuality q) {
    final rows = (g.sides + sideRow - 1) ~/ sideRow;
    f.volume('giCells', g.nx, g.ny, g.nz, 'R32_UINT');
    final sides = f.storage('giSides', sideRow, rows, _format);
    final lamps = f.storage('giSidesLamps', sideRow, rows, _format);
    final sidesOut = f.storage('giSidesOut', sideRow, rows, _format);
    final lampsOut = f.storage('giSidesLampsOut', sideRow, rows, _format);
    final next = f.storage(
      'giSidesNew',
      256,
      (q.sides + 255) ~/ 256 * 4,
      _format,
    );
    _sideTextures
      ..['giSides'] = sides
      ..['giSidesLamps'] = lamps
      ..['giSidesOut'] = sidesOut
      ..['giSidesLampsOut'] = lampsOut;
    _sideStorage
      ..['RawVoxels'] = _wordsOf(g)
      ..['giSidesNew'] = f.image('giSidesNew');
    _copyTextures['giSidesNew'] = next;
    _copyStorage
      ..['giSides'] = f.image('giSides')
      ..['giSidesLamps'] = f.image('giSidesLamps')
      ..['giSidesOut'] = f.image('giSidesOut')
      ..['giSidesLampsOut'] = f.image('giSidesLampsOut');
    final wide = p.tiles * GiProbes.irradianceTile;
    final high = p.rows * GiProbes.irradianceTile;
    final farWide = p.tiles * GiProbes.distanceTile;
    final farHigh = p.rows * GiProbes.distanceTile;
    final irradiance = f.storage('giIrradiance', wide, high, _format);
    final distance = f.storage('giDistance', farWide, farHigh, _format);
    final nextLight = f.storage('giIrradianceNext', wide, high, _format);
    final nextFar = f.storage('giDistanceNext', farWide, farHigh, _format);
    // The widest rays, as the lamps of a scene go on and off.
    final rays = f.storage(
      'giRays',
      p.raysPerProbe + 2 * LookLight.mostLamps,
      p.rayHeight,
      _format,
    );
    final probes = _light!.probes;
    _traceTextures
      ..['giProbes'] = probes
      ..['giSidesOut'] = sidesOut
      ..['giSidesLampsOut'] = lampsOut;
    _traceStorage
      ..['RawVoxels'] = _wordsOf(g)
      ..['giRays'] = f.image('giRays');
    _blendTextures
      ..['giProbes'] = probes
      ..['giRays'] = rays
      ..['giIrradiance'] = irradiance
      ..['giDistance'] = distance;
    _blendStorage
      ..['giIrradianceNext'] = f.image('giIrradianceNext')
      ..['giDistanceNext'] = f.image('giDistanceNext');
    _blendCopies
      ..['giProbes'] = probes
      ..['giIrradianceNext'] = nextLight
      ..['giDistanceNext'] = nextFar;
    _blendCopyStorage
      ..['giIrradiance'] = f.image('giIrradiance')
      ..['giDistance'] = f.image('giDistance');
  }

  void _writeCells(LookInputs f, BounceGrid g, GiProbes p) {
    _cellFrames--;
    _cellGroups
      ..[0] = (g.nx + 7) ~/ 8
      ..[1] = (g.ny + 7) ~/ 8
      ..[2] = (g.nz + 3) ~/ 4;
    _aim(g, 0, 0, 0);
    f.dispatch(
      'giCells',
      'Vibrant/gi_cells.comp',
      _cellGroups,
      blocks: _cellBlocks
        ..['Probes'] = _light!.block
        ..['Bounce'] = f.block('vibrant bounce cells', _bounceBytes),
      storage: _cellStorage
        ..['RawVoxels'] = _wordsOf(g)
        ..['giCells'] = f.image('giCells'),
    );
  }

  /// Writes the cells and the update of [count] sides with [rays] rays and the
  /// weight [weight] of their light.
  void _aim(BounceGrid g, int count, int rays, double weight) {
    _bounceWords
      ..[16] = g.marksAt
      ..[17] = g.sidesAt
      ..[18] = g.sides
      ..[19] = sideRow;
    _bounce
      ..[20] = _first.toDouble()
      ..[21] = count.toDouble()
      ..[22] = rays.toDouble()
      ..[23] = weight
      ..[24] = _turn.toDouble();
  }

  void _updateSides(
    LookInputs f,
    BounceGrid g,
    BounceQuality q,
    GiProbes p,
    int i,
  ) {
    final u = _updateAt(i), count = math.min(q.sides, g.sides);
    // A mean that gives the later rounds more weight, as each of them holds one
    // bounce more than the last.
    _aim(g, count, q.rays, 2 / (_round + 2));
    final lights = f.block(u.role, _bounceBytes);
    u.sides
      ..['Probes'] = _light!.block
      ..['Bounce'] = lights;
    u.copies['Bounce'] = lights;
    _groups
      ..[0] = (count + 31) ~/ 32
      ..[1] = 1;
    f
      ..dispatch(
        u.sidesName,
        'Vibrant/gi_sides.comp',
        _groups,
        blocks: u.sides,
        textures: _sideTextures,
        storage: _sideStorage,
      )
      ..dispatch(
        u.copyName,
        'Vibrant/gi_sides_copy.comp',
        _groups,
        blocks: u.copies,
        textures: _copyTextures,
        storage: _copyStorage,
      );
    _first += count;
    if (_first >= g.sides) {
      _first = 0;
      _round++;
      _turn++;
    }
  }

  void _updateProbes(LookInputs f, GiProbes p, int i) {
    final u = _updateAt(i);
    p.advance();
    final block = f.block(u.probeRole, p.block.bytes);
    _groups
      ..[0] = p.traceGroups
      ..[1] = p.rayHeight;
    _rows[0] = p.rayHeight;
    u.probes
      ..['Probes'] = block
      ..['Bounce'] = f.block('vibrant bounce probes', _bounceBytes);
    u.blends['Probes'] = block;
    f
      ..dispatch(
        u.traceName,
        'Vibrant/gi_trace.comp',
        _groups,
        blocks: u.probes,
        textures: _traceTextures,
        samplers: _samplers,
        storage: _traceStorage,
      )
      ..dispatch(
        u.blendName,
        'Vibrant/gi_blend.comp',
        _rows,
        blocks: u.blends,
        textures: _blendTextures,
        samplers: _samplers,
        storage: _blendStorage,
      )
      ..dispatch(
        u.blendCopyName,
        'Vibrant/gi_copy.comp',
        _rows,
        blocks: u.blends,
        textures: _blendCopies,
        samplers: _samplers,
        storage: _blendCopyStorage,
      );
  }

  _Update _updateAt(int i) {
    while (_updates.length <= i) {
      // alloc: once per update of a frame
      _updates.add(_Update(_updates.length));
    }
    return _updates[i];
  }

  InlineBuffer _wordsOf(BounceGrid g) {
    final had = _words;
    if (had != null && identical(_wordsFrom, g.words)) return had;
    _wordsFrom = g.words;
    // alloc: once per scene
    final bytes = Uint8List.sublistView(g.words);
    // alloc: as above
    return _words = InlineBuffer(bytes, constant: true);
  }

  InlineBuffer? _words;
  Uint32List? _wordsFrom;

  /// The seconds in which the light follows a lamp that flickers.
  static const _follows = 1.5;

  /// The share by which the light must change to start the passes again, and
  /// the one that counts as another light.
  static const _changes = 0.04, _other = 0.4;

  /// Packs the lamps of [f], those of the lightmaps first, and the sky of
  /// [mood]. Starts new rounds when they have changed.
  void _fillLights(LookInputs f, GiProbes p, VibrantValues mood) {
    final l = f.light, from = l.sources, to = _bounce, v = _values;
    const n = LookLight.lampFloats, first = 28;
    var count = 0, held = 0, day = 0.0;
    final same = l.lampCount == _lampCount;
    final follow = same && f.step < _follows ? f.step / _follows : 1.0;
    for (var pass = 0; pass < 2; pass++) {
      for (var i = 0; i < l.lampCount; i++) {
        final at = i * n;
        if (from[at + 14] != 1 - pass) continue;
        final into = first + count * n, own = count * 3;
        for (var k = 0; k < n; k++) {
          to[into + k] = from[at + k];
        }
        for (var k = 0; k < 3; k++) {
          _lamps[own + k] += (from[at + 4 + k] - _lamps[own + k]) * follow;
          to[into + 4 + k] = _lamps[own + k];
        }
        count++;
        if (pass == 0) held++;
        if (from[at + 11] == LookLamp.sun) {
          for (var k = 0; k < 3; k++) {
            to[into + 4 + k] *= mood.sunTint[k];
          }
          day = 0.3 * to[into + 4] + 0.59 * to[into + 5] + 0.11 * to[into + 6];
          for (var k = 4; k < 7; k++) {
            to[into + k] += (day - to[into + k]) * v.whiten;
          }
        }
      }
    }
    _lampCount = l.lampCount;
    if (v.day > 0) day = v.day;
    _sky(f, day);
    to
      ..[3] = count.toDouble()
      ..[12] = v.sun * mood.sun
      ..[13] = v.lamps * mood.lamps
      ..[14] = v.baked
      ..[15] = v.glow;
    p.lamps = held;
    _changed(count);
  }

  /// Writes the radiance of the sky, whose brightness follows the sun [day].
  /// Its hues are those of the painted sky.
  void _sky(LookInputs f, double day) {
    final v = _values, to = _bounce, sky = f.light.sky;
    final paint = sky != null && sky.covers ? sky.values : null;
    for (var row = 0; row < 3; row++) {
      final own = row == 0
          ? v.zenith
          : row == 1
          ? v.horizon
          : v.ground;
      final bright = 0.3 * own[0] + 0.59 * own[1] + 0.11 * own[2];
      var grey = 0.0;
      if (paint != null && row < 2) {
        grey =
            0.3 * paint[row * 4] +
            0.59 * paint[row * 4 + 1] +
            0.11 * paint[row * 4 + 2];
      }
      for (var k = 0; k < 3; k++) {
        // Half of the hue, as the light of the whole sky is paler than its top.
        final c = grey > 0
            ? bright * (0.5 + 0.5 * paint![row * 4 + k] / grey)
            : own[k];
        to[row * 4 + k] = c * day;
      }
    }
  }

  /// Starts new rounds when the light differs from the one that has settled.
  void _changed(int count) {
    final to = _bounce, had = _settled;
    var all = 0.0, off = 0.0;
    var at = 0;
    for (var k = 0; k < 9; k++) {
      final v = to[(k ~/ 3) * 4 + k % 3];
      all += v.abs();
      off += (v - had[at++]).abs();
    }
    for (var i = 0; i < LookLight.mostLamps; i++) {
      final lamp = 28 + i * LookLight.lampFloats;
      for (var k = 4; k < 7; k++) {
        final v = i < count ? to[lamp + k] : 0.0;
        all += v.abs();
        off += (v - had[at++]).abs();
      }
    }
    if (all <= 0 || off < all * _changes) return;
    // A small change keeps more of the old light, thus its noise stays low.
    final other = off > all * _other;
    final back = other ? 1 : 12;
    if (_round > back) {
      _round = back;
      _probeStart = _p!.cycles;
    }
    at = 0;
    for (var k = 0; k < 9; k++) {
      had[at++] = to[(k ~/ 3) * 4 + k % 3];
    }
    for (var i = 0; i < LookLight.mostLamps; i++) {
      final lamp = 28 + i * LookLight.lampFloats;
      for (var k = 4; k < 7; k++) {
        had[at++] = i < count ? to[lamp + k] : 0;
      }
    }
  }

  /// Lets the light settle again from nothing, with [updates] in each frame.
  void settleAgain(int updates) {
    _values.rush = updates;
    if (_p != null) _restart();
  }

  /// Draws the probes or the cells over the scene of [f] when the values ask
  /// for it.
  void view(LookInputs f) {
    final light = _light, target = f[FrameInput.sceneColour];
    final g = _copy?.grid, shown = _values.view;
    if (light == null || g == null || shown == 0) return;
    if (target is! TargetTexture) return;
    final c = f.view, depth = f[FrameInput.linearDepth];
    for (var i = 0; i < 3; i++) {
      _view
        ..[i] = c.position[i]
        ..[4 + i] = c.right[i] * c.tanX
        ..[8 + i] = c.up[i] * c.tanY
        ..[12 + i] = c.forward[i];
    }
    // The depth of a scene of display values is in metres, not in shares of
    // the far plane.
    _view[3] = depth == null ? 0 : (f.displayValues ? 1 : c.far);
    _view[7] = f.displayValues ? 1 : 0;
    _viewBlocks
      ..['Probes'] = light.block
      ..['View'] = f.block('vibrant bounce view', _viewBytes);
    if (shown == 2) {
      _groups
        ..[0] = (f.width + 7) ~/ 8
        ..[1] = (f.height + 7) ~/ 8;
      _sceneTextures['source'] = f.storage(
        'giScene',
        f.width,
        f.height,
        _format,
      );
      f
        ..dispatch(
          'giScene',
          'Vibrant/gi_scene.comp',
          _groups,
          blocks: _viewBlocks
            ..['Bounce'] = f.block('vibrant bounce seen', _bounceBytes),
          textures: _viewTextures
            ..['giSidesOut'] = const TargetTexture('look.giSidesOut')
            ..['giSidesLampsOut'] = const TargetTexture('look.giSidesLampsOut'),
          storage: _sceneStorage
            ..['RawVoxels'] = _wordsOf(g)
            ..['giScene'] = f.image('giScene'),
        )
        ..draw(
          'giSceneCopy',
          'post/scene_copy.frag',
          target: target,
          textures: _sceneTextures,
        );
      return;
    }
    f.draw(
      'giView',
      'Vibrant/gi_view.frag',
      target: target,
      blocks: _viewBlocks..remove('Bounce'),
      textures: _depthTextures
        ..['giIrradiance'] = light.irradiance
        ..['giDistance'] = light.distance
        ..['depth'] = depth ?? _noDepth
        ..['giProbes'] = light.probes,
      over: true,
    );
  }

  static final _noDepth = ConstantTexture('R32_FLOAT', Uint8List(4));
}

/// The names and the blocks of the update [i] of a frame, kept from frame to
/// frame.
class _Update {
  // alloc-cold: once per update of a frame.
  _Update(int i)
    : role = 'vibrant sides $i',
      probeRole = 'vibrant probes $i',
      sidesName = 'giSides$i',
      copyName = 'giSidesCopy$i',
      traceName = 'giTrace$i',
      blendName = 'giBlend$i',
      blendCopyName = 'giCopy$i';
  final String role, probeRole, sidesName, copyName;
  final String traceName, blendName, blendCopyName;
  final sides = <String, Uint8List>{}, copies = <String, Uint8List>{};
  final probes = <String, Uint8List>{}, blends = <String, Uint8List>{};
}
