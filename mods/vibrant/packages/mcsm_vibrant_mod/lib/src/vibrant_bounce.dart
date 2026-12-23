// The bounce light of the look. An isolate builds the voxel copy of the shown
// scene, compute passes trace the probes over it and the surfaces of the
// scene read their light (SurfaceLight.bounce).
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_gi/prismarine_gi.dart';

import 'bounce_values.dart';
import 'bounce_volume.dart';

/// The option of the bounce light, `medium` or `high`. Off by default, which
/// keeps the lightmaps, Enlighten and the ambient colours.
const vibrantBounceKey = 'Vibrant - Bounce Light';

/// The probes of the shown scene in one builder.
class VibrantBounce {
  VibrantBounce(this._folder);
  final String _folder;

  /// The cells, the probes, the rays of an update and its probes at medium
  /// and at high.
  static const medium = (2000000, 8192, 96, 256);
  static const high = (4000000, 8192, 160, 512);

  /// The rounds over all probes that settle the light of a new scene. Each
  /// one adds a bounce.
  static const _rounds = 6;

  (int, int, int, int)? _quality;
  BounceValues _values = BounceValues();
  String? _scene, _loading;
  String? problem;

  GiProbes? _probes;
  BounceLight? _light;

  /// The updates of a frame.
  final _updates = <_Update>[];
  final _groups = <int>[1, 1, 1], _rows = <int>[1, 1, 1];
  final _bounce = Float32List((4 + LookLight.mostLamps * 4) * 4);
  late final _bounceBytes = Uint8List.sublistView(_bounce);
  final _traceTextures = <String, TextureRef>{};
  final _traceStorage = <String, StorageRef>{};
  final _blendTextures = <String, TextureRef>{};
  final _blendStorage = <String, StorageRef>{};
  final _copyTextures = <String, TextureRef>{};
  final _copyStorage = <String, StorageRef>{};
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

  /// Returns the light of the probes of [scene], or null until it has them.
  BounceLight? lightOf(String scene) => scene == _scene ? _light : null;

  /// A number that changes when the light of the shown scene comes or goes.
  int version = 0;

  /// The builds of volumes by scene, kept for the last scenes.
  static final _volumes = <String, GiVolume?>{};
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
    _probes = null;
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

  String _keyOf(String scene) => '$scene ${_quality!.$1} ${_values.box}';

  // alloc-cold: once per scene.
  BounceSet _setOf(LookInputs f) => (
    folder: f.folder,
    meshes: f.meshes(),
    materials: '$_folder/materials.yml',
    box: _values.box,
    cells: _quality!.$1,
    probes: _quality!.$2,
  );

  // alloc-cold: once per scene.
  void _load(LookInputs f) {
    final key = _keyOf(f.scene);
    if (_volumes.containsKey(key)) return _take(_volumes[key]);
    if (_loading != null) return;
    _loading = key;
    final set = _setOf(f);
    Isolate.run(() => buildBounceVolume(set)).then(
      (v) => _keep(key, v),
      onError: (Object e) {
        problem = 'vibrant: the bounce light of ${f.scene} failed, $e';
        _keep(key, null);
      },
    );
  }

  // alloc-cold: once per scene.
  void _keep(String key, GiVolume? volume) {
    if (_loading == key) _loading = null;
    _volumes[key] = volume;
    while (_volumes.length > _kept) {
      _volumes.remove(_volumes.keys.first);
    }
  }

  // alloc-cold: once per scene, for a tool that cannot wait for an isolate.
  /// Builds the volume of the scene of [f] at once.
  void loadNow(LookInputs f) {
    if (_quality == null) return;
    if (f.scene != _scene) _enter(f);
    final key = _keyOf(f.scene);
    if (!_volumes.containsKey(key)) _keep(key, buildBounceVolume(_setOf(f)));
  }

  // alloc-cold: once per scene.
  void _take(GiVolume? volume) {
    if (volume == null || volume.activeCount == 0) return;
    final (_, _, rays, probes) = _quality!;
    final p = _probes = GiProbes(volume)
      ..raysPerProbe = rays
      ..probesPerUpdate = probes;
    p.host
      ..[0] = _values.strength
      ..[1] = _values.saturation
      ..[2] = _values.ambient;
    p.advance();
    final block = Uint8List.fromList(p.block.bytes);
    p.restart();
    _light = BounceLight(
      block: block,
      probes: BufferTexture(p.probeBytes, 'R32G32B32A32_FLOAT'),
      irradiance: const TargetTexture('look.giIrradiance'),
      distance: const TargetTexture('look.giDistance'),
    );
    version++;
  }

  /// Adds the updates of the probes to the frame [f], before its surfaces
  /// draw.
  void update(LookInputs f) {
    if (_quality == null) return;
    if (f.scene != _scene) _enter(f);
    // Display values have no surfaces that read the probes. Only the view of
    // the probes shows them there.
    if (f.displayValues && _values.view == 0) return;
    if (_probes == null) {
      _load(f);
      if (_probes == null) return;
    }
    final p = _probes!;
    _fillLights(f, p);
    final irradiance = f.storage(
      'giIrradiance',
      p.tiles * GiProbes.irradianceTile,
      p.rows * GiProbes.irradianceTile,
      _format,
    );
    final distance = f.storage(
      'giDistance',
      p.tiles * GiProbes.distanceTile,
      p.rows * GiProbes.distanceTile,
      _format,
    );
    final nextIrradiance = f.storage(
      'giIrradianceNext',
      p.tiles * GiProbes.irradianceTile,
      p.rows * GiProbes.irradianceTile,
      _format,
    );
    final nextDistance = f.storage(
      'giDistanceNext',
      p.tiles * GiProbes.distanceTile,
      p.rows * GiProbes.distanceTile,
      _format,
    );
    // The widest rays, as the lamps of a scene go on and off.
    final rays = f.storage(
      'giRays',
      p.raysPerProbe + 2 * LookLight.mostLamps,
      p.rayHeight,
      _format,
    );
    final probes = _light!.probes,
        lights = f.block('vibrant bounce', _bounceBytes);
    _groups
      ..[0] = p.traceGroups
      ..[1] = p.rayHeight;
    _rows[0] = p.rayHeight;
    _traceTextures
      ..['giProbes'] = probes
      ..['giIrradiance'] = irradiance
      ..['giDistance'] = distance;
    _traceStorage
      ..['RawVoxels'] = _voxelsOf(p)
      ..['giRays'] = f.image('giRays');
    _blendTextures
      ..['giProbes'] = probes
      ..['giRays'] = rays
      ..['giIrradiance'] = irradiance
      ..['giDistance'] = distance;
    _blendStorage
      ..['giIrradianceNext'] = f.image('giIrradianceNext')
      ..['giDistanceNext'] = f.image('giDistanceNext');
    _copyTextures
      ..['giProbes'] = probes
      ..['giIrradianceNext'] = nextIrradiance
      ..['giDistanceNext'] = nextDistance;
    _copyStorage
      ..['giIrradiance'] = f.image('giIrradiance')
      ..['giDistance'] = f.image('giDistance');
    final updates = p.cycles < _rounds ? _values.settle : 1;
    for (var i = 0; i < updates; i++) {
      final u = _updateAt(i);
      p.advance();
      final block = f.block(u.role, p.block.bytes);
      u.trace
        ..['Probes'] = block
        ..['Bounce'] = lights;
      u.blend['Probes'] = block;
      f
        ..dispatch(
          u.traceName,
          'Vibrant/gi_trace.comp',
          _groups,
          blocks: u.trace,
          textures: _traceTextures,
          samplers: _samplers,
          storage: _traceStorage,
        )
        ..dispatch(
          u.blendName,
          'Vibrant/gi_blend.comp',
          _rows,
          blocks: u.blend,
          textures: _blendTextures,
          samplers: _samplers,
          storage: _blendStorage,
        )
        ..dispatch(
          u.copyName,
          'Vibrant/gi_copy.comp',
          _rows,
          blocks: u.blend,
          textures: _copyTextures,
          samplers: _samplers,
          storage: _copyStorage,
        );
    }
  }

  _Update _updateAt(int i) {
    while (_updates.length <= i) {
      // alloc: once per update of a frame
      _updates.add(_Update(_updates.length));
    }
    return _updates[i];
  }

  InlineBuffer _voxelsOf(GiProbes p) {
    final had = _voxels;
    if (had != null && identical(had.bytes, p.voxelBytes)) return had;
    // alloc: once per scene
    return _voxels = InlineBuffer(p.voxelBytes, constant: true);
  }

  InlineBuffer? _voxels;

  /// Packs the lamps of [f], those of the lightmaps first, which the probes
  /// hold themselves.
  void _fillLights(LookInputs f, GiProbes p) {
    final l = f.light, from = l.sources, to = _bounce, v = _values;
    const n = LookLight.lampFloats;
    var count = 0, held = 0;
    var day = 0.0;
    for (var pass = 0; pass < 2; pass++) {
      for (var i = 0; i < l.lampCount; i++) {
        final at = i * n;
        if (from[at + 14] != 1 - pass) continue;
        final into = 16 + count++ * n;
        for (var k = 0; k < n; k++) {
          to[into + k] = from[at + k];
        }
        if (pass == 0) held++;
        if (from[at + 11] == LookLamp.sun) {
          day = 0.3 * from[at + 4] + 0.59 * from[at + 5] + 0.11 * from[at + 6];
          for (var k = 4; k < 7; k++) {
            to[into + k] += (day - to[into + k]) * v.whiten;
          }
        }
      }
    }
    if (v.day > 0) day = v.day;
    for (var k = 0; k < 3; k++) {
      to
        ..[k] = v.zenith[k] * day
        ..[4 + k] = v.horizon[k] * day
        ..[8 + k] = v.ground[k] * day;
    }
    to
      ..[3] = count.toDouble()
      ..[12] = v.sun
      ..[13] = v.lamps
      ..[14] = v.baked;
    p.lamps = held;
  }

  /// Lets the light settle again from nothing, with [updates] in each frame.
  void settleAgain(int updates) {
    _values.settle = updates;
    _probes?.restart();
  }

  /// Draws the probes or the voxel copy over the scene of [f] when the
  /// values ask for it.
  void view(LookInputs f) {
    final light = _light, target = f[FrameInput.sceneColour];
    final p = _probes, shown = _values.view;
    if (light == null || p == null || shown == 0) return;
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
    _viewTextures
      ..['giIrradiance'] = light.irradiance
      ..['giDistance'] = light.distance
      ..['giProbes'] = light.probes;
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
          blocks: _viewBlocks,
          textures: _viewTextures,
          samplers: _samplers,
          storage: _sceneStorage
            ..['RawVoxels'] = _voxelsOf(p)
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
      blocks: _viewBlocks,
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
    : role = 'vibrant probes $i',
      traceName = 'giTrace$i',
      blendName = 'giBlend$i',
      copyName = 'giCopy$i';
  final String role, traceName, blendName, copyName;
  final trace = <String, Uint8List>{}, blend = <String, Uint8List>{};
}
