// The look's passes. Fog with beams of light, bloom from the glowing pixels and
// the highlights and an exposure that adapts to the scene, before the grading.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

import 'look_layers.dart';
import 'look_shots.dart';
import 'material_table.dart';
import 'vibrant_air.dart';
import 'vibrant_bounce.dart';
import 'vibrant_values.dart';
import 'vibrant_weather.dart';

/// The look's name in the option [FrameLooks.key].
const vibrantId = 'vibrant';

/// The option of the bloom's strength in percent, 100 by default.
const vibrantBloomKey = 'Vibrant - Bloom';

/// The option of the exposure's adaptation, `0` for off. On by default.
const vibrantAdaptationKey = 'Vibrant - Adaptation';

/// The option of the light of glowing blocks, `off` or `high`. Medium by
/// default.
const vibrantBlocksKey = 'Vibrant - Block Lights';

/// The option of the reflections of the screen, `off` or `high`. Medium by
/// default.
const vibrantReflectionsKey = 'Vibrant - Reflections';

/// The option of the contact shadows, `off` for none. On by default.
const vibrantContactKey = 'Vibrant - Contact Shadows';

/// The look with its values in the files `scenes.yml` and `materials.yml` and
/// the folder `moods` of the folder [folder].
class VibrantLook extends FrameLook {
  VibrantLook(this.folder, {this.edits});
  final String folder;

  /// The file of the editor's values, which cover the ones of the folder. It
  /// does not have to exist.
  final String? edits;

  @override
  String get id => vibrantId;

  @override
  FrameLookPasses open() => VibrantPasses(folder, edits: edits);
}

/// The look's passes in one builder. The bloom chain has [levels] targets
/// from half the scene's size down.
class VibrantPasses extends FrameLookPasses {
  VibrantPasses(this._folder, {String? edits}) : _editsFile = edits;
  final String _folder;
  final String? _editsFile;
  String? _edits;

  static const levels = 6;

  /// The light of a glowing surface on a display that shows more than white,
  /// a torch's flame beside a wall in its light.
  static const _brightest = 6.0;

  /// The range of the histogram in log2 luminance.
  static const _least = -12.0, _most = 4.0;

  double _bloomShare = 1;
  bool _adapts = true;
  int _blockLights = 0, _blockShadows = 0, _reflections = 0;

  bool _contact = true;
  VibrantValues _values = VibrantValues();

  /// The values of the shown scene.
  VibrantValues get values => _values;

  /// The factors that the mood's sky gives the light in the air.
  List<double> _airTint = const [1, 1, 1];
  final _air = VibrantAir();
  final _weather = VibrantWeather();
  late final bounce = VibrantBounce(_folder);

  String? _scene;
  String? _problem;

  int _width = 0, _height = 0;
  bool _displayValues = false;
  final _steps = <_BloomStep>[];

  /// The pixels to a side of a cell of the bloom, 0 for a smooth bloom, and the
  /// size of the target with a texel for each.
  double _cell = 0;
  int _cellsAcross = 1, _cellsDown = 1;
  final _cellBlocks = <String, Uint8List>{};
  final _groups = <int>[1, 1, 1];

  final _bins = Uint8List(256 * 4);
  final _exposure = Float32List(16);
  late final _exposureBytes = _exposure.buffer.asUint8List();
  // The fourth row is the one of compose_glow.frag.
  final _compose = Float32List(16);
  late final _composeBytes = _compose.buffer.asUint8List(0, 48);
  late final _glowBytes = _compose.buffer.asUint8List();

  final _firstBlocks = <String, Uint8List>{};
  final _firstTextures = <String, TextureRef>{};
  final _exposureBlocks = <String, Uint8List>{};
  final _histogramTextures = <String, TextureRef>{};
  final _histogramStorage = <String, StorageRef>{};
  final _adaptStorage = <String, StorageRef>{};
  final _composeBlocks = <String, Uint8List>{};
  final _composeTextures = <String, TextureRef>{};
  final _glowBlocks = <String, Uint8List>{};
  final _glowTextures = <String, TextureRef>{};

  @override
  void optionsChanged(Map<String, Object?> prefs) {
    final percent = num.tryParse('${prefs[vibrantBloomKey]}') ?? 100;
    _bloomShare = percent.clamp(0, 200) / 100;
    _adapts = '${prefs[vibrantAdaptationKey]}' != '0';
    final (lights, shadows) = switch (prefs[vibrantBlocksKey]) {
      'off' => (0, 0),
      'high' => (48, 8),
      _ => (16, 3),
    };
    _blockLights = lights;
    _blockShadows = shadows;
    _reflections = switch (prefs[vibrantReflectionsKey]) {
      'off' => 0,
      'high' => 2,
      _ => 1,
    };
    _contact = prefs[vibrantContactKey] != 'off';
    _air.optionsChanged(prefs);
    bounce.optionsChanged(prefs);
    // The next frame reads the values again.
    _scene = null;
    _shotsOf = null;
    _edits = _readEdits();
    _surfacesProblem = null;
    final last = _surfaces;
    _surfaces = _readSurfaces('$_folder/materials.yml', last);
  }

  // alloc-cold: a change of an option.
  String? _readEdits() {
    final file = _editsFile;
    if (file == null) return null;
    try {
      return File(file).readAsStringSync();
    } on FileSystemException {
      // Nobody has edited anything.
      return null;
    }
  }

  /// The cameras of the scenes drawn so far. A scene that is made ready ahead
  /// comes between two frames of the shown one, whose shot goes on.
  final _watches = <String, ShotWatch>{};

  /// The scene whose shots [_shots] are, and the shot on the screen.
  String? _shotsOf, _shot;
  var _shots = const <String, ShotStart>{};
  var _cases = const <String, LookCase>{};

  /// Whether the camera of the last frame was that of a free fight.
  bool _fight = false;

  @override
  String? get entry => _shot;

  @override
  void beforeFrame(String scene, CameraState camera, FrameSource source) {
    // alloc: once per scene
    final watch = _watches[scene] ??= ShotWatch();
    final own = camera.game ?? camera;
    final cut = watch.nextOf(scene, own);
    // A fight can begin and end within a shot.
    final fight = keyFloat(own.keys, LookCase.fightKey, 0) > 0;
    final turned = fight != _fight;
    _fight = fight;
    if (cut || turned || scene != _shotsOf) _findShot(scene, watch, source);
  }

  // alloc-cold: a cut, another scene or a change of an option.
  void _findShot(String scene, ShotWatch watch, FrameSource source) {
    if (scene != _shotsOf) {
      _shotsOf = scene;
      try {
        _shots = LookLayers.shotsOf(_text, scene, edits: _edits);
        _cases = LookLayers.casesOf(_text, scene);
      } on FormatException {
        // The passes report the file's problem.
        _shots = const {};
        _cases = const {};
      } on FileSystemException {
        // As above.
        _shots = const {};
        _cases = const {};
      }
    }
    final start = watch.start;
    var shot = _shots.isEmpty || start == null
        ? null
        : LookShots.find(_shots, start.camera, [...start.at, ...start.toward]);
    if (_cases.isNotEmpty) {
      shot ??= LookShots.caseOf(
        _cases,
        source.agents,
        start?.at,
        fight: _fight,
      );
    }
    if (shot == _shot) return;
    _shot = shot;
    _scene = null;
    // Another object makes the builder take the light of the scene again.
    _surfaces = _surfaces?.renewed();
  }

  TableSurfaces? _surfaces;
  String? _surfacesProblem;

  int _bounceVersion = 0;

  /// The materials, another object when the probes of a scene came or went.
  @override
  SurfaceLook? get surfaces {
    if (bounce.version != _bounceVersion) {
      _bounceVersion = bounce.version;
      _surfaces = _surfaces?.renewed();
    }
    return _surfaces;
  }

  @override
  void beforeOpaque(LookInputs f) {
    if (f.scene != _scene || f.displayOutput != _displayValues) _read(f);
    _air.begin();
    bounce.update(f, _values);
  }

  // alloc-cold: once per scene listing.
  @override
  void beforeScene(LookInputs f) {
    _read(f);
    bounce.prepare(f, _values);
  }

  // alloc-cold: a change of an option.
  TableSurfaces? _readSurfaces(String file, TableSurfaces? last) {
    try {
      return TableSurfaces(
        MaterialTable.read(File(file).readAsStringSync()),
        light: _lightOf,
        listed: (scene) => _lightOf(scene, shown: false),
        baked: _bakedOf,
        sky: _skyOf,
        blockLights: _blockLights,
        blockShadows: _blockShadows,
        reflections: _reflections,
      );
    } on FormatException catch (e) {
      _surfacesProblem =
          'vibrant: ${e.message} The surfaces keep their values.';
    } on FileSystemException catch (e) {
      _surfacesProblem =
          'vibrant: $file cannot be read, ${e.message}. The surfaces keep '
          'their values.';
    }
    return last;
  }

  // alloc-cold: a change of the shown scene.
  SurfaceLight _lightOf(String scene, {bool shown = true}) {
    try {
      final v = _valuesOf(scene, false);
      final light = surfaceLight(v);
      if (_air.fogs) {
        light
          ..airEnd = v.fog.distance
          ..airSky = v.fog.sky;
      }
      light.bounce = bounce.lightOf(scene, v.bounce, shown: shown);
      return light;
    } on FormatException {
      // The passes report the file's problem.
    } on FileSystemException {
      // As above.
    }
    return SurfaceLight();
  }

  // alloc-cold: a change of the shown scene.
  BakedSceneLight? _bakedOf(String scene) {
    try {
      final v = _valuesOf(scene, true);
      return bakedSceneLight(v, around: bounce.lightOf(scene, v.bounce));
    } on FormatException {
      // The passes report the file's problem.
    } on FileSystemException {
      // As above.
    }
    return null;
  }

  // alloc-cold: a change of the shown scene.
  SkyPaint? _skyOf(String scene, bool displayValues) {
    try {
      return _valuesOf(scene, displayValues).skyPaint.paintOf(scene);
    } on FormatException {
      // The passes report the file's problem.
    } on FileSystemException {
      // As above.
    }
    return null;
  }

  // alloc-cold: a change of the scene or of an option.
  VibrantValues _valuesOf(String scene, bool displayValues) {
    final v = VibrantValues.read(
      _text,
      scene == _shotsOf ? _shot ?? scene : scene,
      displayValues: displayValues,
      edits: _edits,
    );
    if (!_contact) v.occlusion = v.skinOcclusion = 0;
    return v;
  }

  // alloc-cold: as above.
  String _text(String file) => File('$_folder/$file').readAsStringSync();

  @override
  LookGrade? get grade => _values.grade;

  bool get _blooms => _bloomShare > 0 && _values.strength > 0;
  bool get _adapting => _adapts && _values.adaptation > 0;

  @override
  void afterOpaque(LookInputs f) {
    if (f.scene != _scene || f.displayOutput != _displayValues) _read(f);
    _air.add(f, _values.fog, _airTint);
    bounce.view(f);
  }

  @override
  void beforePost(LookInputs f) {
    if (f.scene != _scene || f.displayOutput != _displayValues) _read(f);
    if (f.width != _width || f.height != _height) _size(f);
    if (_problem case final p?) f.warn(p);
    if (_surfacesProblem case final p?) f.warn(p);
    if (bounce.problem case final p?) f.warn(p);
    if (f.displayValues) bounce.view(f);
    _weather
      ..step(f)
      ..add(f, _values, _air);
    if (_blooms) _bloom(f);
    if (_adapting) _adapt(f);
  }

  // alloc-cold: a change of the scene or of an option.
  void _read(LookInputs f) {
    _scene = f.scene;
    _displayValues = f.displayOutput;
    _problem = null;
    try {
      _values = _valuesOf(f.scene, f.displayOutput);
    } on FormatException catch (e) {
      _problem = 'vibrant: ${e.message} The look keeps its last values.';
    } on FileSystemException catch (e) {
      _problem =
          'vibrant: ${e.path} cannot be read, ${e.message}. The look keeps '
          'its last values.';
    }
    _airTint = _values.skyPaint.tint;
    _width = 0;
  }

  // alloc-cold: a change of the view's size or of the values.
  void _size(LookInputs f) {
    _width = f.width;
    _height = f.height;
    _firstBlocks['BloomFirst'] = Float32List.fromList([
      1 / _width,
      1 / _height,
      f.displayValues ? 1 : 0,
      _values.bloomHighlights,
      _values.threshold,
      _values.knee,
      _values.glow,
      _values.bright,
      _values.white,
      0,
      0,
      0,
    ]).buffer.asUint8List();
    final cells = _values.bloomCells;
    _cell = cells > 0 ? math.max(1, _height / cells).roundToDouble() : 0;
    if (_cell > 0) {
      _cellsAcross = (_width / _cell).ceil();
      _cellsDown = (_height / _cell).ceil();
      _cellBlocks['Cells'] = Float32List.fromList([
        _cell,
        1 / _width,
        1 / _height,
        0,
      ]).buffer.asUint8List();
    }
    _steps.clear();
    var w = _width, h = _height;
    for (var i = 0; i < levels; i++) {
      w = math.max(1, w >> 1);
      h = math.max(1, h >> 1);
      _steps.add(_BloomStep(i, w, h));
    }
  }

  void _bloom(LookInputs f) {
    final first = _steps[0];
    final glow = f[FrameInput.glowMask];
    f.draw(
      first.downName,
      'Vibrant/bloom_first.frag',
      target: first.targetIn(f),
      blocks: _firstBlocks,
      textures: _firstTextures
        ..['scene'] = f[FrameInput.sceneColour]!
        ..['glow'] = glow ?? _black
        ..['glowOver'] = f[FrameInput.glowOver] ?? _black,
    );
    _weather.addGlow(f, _values, _air, first.targetIn(f), first.height);
    for (var i = 1; i < levels; i++) {
      final from = _steps[i - 1], to = _steps[i];
      f.draw(
        to.downName,
        'Vibrant/bloom_down.frag',
        target: to.targetIn(f),
        blocks: from.blocks,
        textures: from.texturesIn(f),
      );
    }
    for (var i = levels - 2; i >= 0; i--) {
      final from = _steps[i + 1], to = _steps[i];
      f.draw(
        to.upName,
        'Vibrant/bloom_up.frag',
        target: to.targetIn(f),
        blocks: from.blocks,
        textures: from.texturesIn(f),
        add: true,
      );
    }
    if (_cell > 0) {
      f.draw(
        'bloomCells',
        'Vibrant/bloom_cells.frag',
        target: _cellsIn(f),
        blocks: _cellBlocks,
        textures: _steps[0].texturesIn(f),
      );
    }
  }

  TargetTexture _cellsIn(LookInputs f) =>
      f.target('bloomCells', _cellsAcross, _cellsDown, 'R11G11B10_FLOAT');

  void _adapt(LookInputs f) {
    final v = _values;
    // The samples keep the same share of the view at each size.
    final stride = f.height > 1440
        ? 4
        : f.height > 720
        ? 2
        : 1;
    _exposure
      ..[0] = _least
      ..[1] = 1 / (_most - _least)
      ..[2] = f.step
      ..[3] = f.reset ? 1 : 0
      ..[4] = _least
      ..[5] = _most
      ..[6] = v.brighter
      ..[7] = v.darker
      ..[8] = f.width.toDouble()
      ..[9] = f.height.toDouble()
      ..[10] = stride.toDouble()
      ..[11] = f.displayValues ? 1 : 0
      // The camera's factor is on the display values, about 2.2 times the
      // stops in linear light.
      ..[12] = f.displayValues ? f.exposureStops * 2.2 : f.exposureStops;
    _exposureBlocks['Exposure'] = f.block('vibrant exposure', _exposureBytes);
    final bins = f.buffer('exposureBins', _bins);
    final across = 16 * stride;
    _groups
      ..[0] = (f.width + across - 1) ~/ across
      ..[1] = (f.height + across - 1) ~/ across;
    f
      ..dispatch(
        'exposureHistogram',
        'Vibrant/exposure_histogram.comp',
        _groups,
        blocks: _exposureBlocks,
        textures: _histogramTextures..['scene'] = f[FrameInput.sceneColour]!,
        storage: _histogramStorage..['RawBins'] = bins,
      )
      ..dispatch(
        'exposureAdapt',
        'Vibrant/exposure_adapt.comp',
        const [1, 1, 1],
        blocks: _exposureBlocks,
        storage: _adaptStorage
          ..['RawBins'] = bins
          ..['exposure'] = f.exposureImage,
      );
  }

  @override
  void compose(LookInputs f, RenderPassPlan into) {
    final v = _values;
    _compose
      ..[0] = v.compensation
      ..[1] = _adapting ? v.adaptation : 0
      ..[2] = v.lowest
      ..[3] = v.highest
      ..[4] = v.key - f.gradingStops
      ..[5] = _blooms ? v.strength * _bloomShare / levels : 0
      ..[6] = f.displayValues ? 1 : 0
      ..[7] = f.displayOutput ? 1 : 0
      ..[8] = _cell;
    final glow = f[FrameInput.glowMask], over = f[FrameInput.glowOver];
    if (v.core > 0 && (glow != null || over != null)) {
      _compose
        ..[12] = v.core
        ..[13] = f.extendedRange ? _brightest : 1.1
        ..[14] = f.extendedRange ? 1 : 0
        ..[15] = v.white;
      f.draw(
        'compose',
        'Vibrant/compose_glow.frag',
        into: into,
        blocks: _glowBlocks
          ..['Compose'] = f.block('vibrant compose glow', _glowBytes),
        textures: _composed(f, _glowTextures)
          ..['glow'] = glow ?? _black
          ..['glowOver'] = over ?? _black,
      );
      return;
    }
    _composeBlocks['Compose'] = f.block('vibrant compose', _composeBytes);
    f.draw(
      'compose',
      'Vibrant/compose.frag',
      into: into,
      blocks: _composeBlocks,
      textures: _composed(f, _composeTextures),
    );
  }

  /// Puts what both forms of the step read into [textures].
  Map<String, TextureRef> _composed(
    LookInputs f,
    Map<String, TextureRef> textures,
  ) => textures
    ..['scene'] = f[FrameInput.sceneColour]!
    ..['bloom'] = !_blooms
        ? _black
        : _cell > 0
        ? _cellsIn(f)
        : _steps[0].targetIn(f)
    ..['exposure'] = _adapting ? f[FrameInput.exposure]! : _noExposure;
}

/// One level of the bloom chain, with the parts of its passes that hold from
/// frame to frame.
class _BloomStep {
  _BloomStep(int level, this.width, this.height)
    : name = 'bloom$level',
      downName = 'bloomDown$level',
      upName = 'bloomUp$level',
      blocks = {
        'Bloom': Float32List.fromList([
          1 / width,
          1 / height,
          0,
          0,
        ]).buffer.asUint8List(),
      };
  final int width, height;
  final String name, downName, upName;

  /// The block and the texture of a pass that reads the level.
  final Map<String, Uint8List> blocks;
  final _textures = <String, TextureRef>{};

  TargetTexture targetIn(LookInputs f) =>
      f.target(name, width, height, 'R11G11B10_FLOAT');

  Map<String, TextureRef> texturesIn(LookInputs f) =>
      _textures..['source'] = targetIn(f);
}

final _black = ConstantTexture('R8G8B8A8_UNORM', Uint8List(4));
final _noExposure = ConstantTexture('R32_FLOAT', Uint8List(4));
