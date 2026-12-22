// The look's passes. Bloom from the bright and the glowing pixels, an
// exposure that adapts to the scene and a filmic grading.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

import 'material_table.dart';
import 'vibrant_values.dart';

/// The look's name in the option [FrameLooks.key].
const vibrantId = 'vibrant';

/// The option of the bloom's strength in percent, 100 by default.
const vibrantBloomKey = 'Vibrant - Bloom';

/// The option of the exposure's adaptation, `0` for off. On by default.
const vibrantAdaptationKey = 'Vibrant - Adaptation';

/// The look with its values in the files `scenes.yml` and `materials.yml` of
/// the folder [folder].
class VibrantLook extends FrameLook {
  VibrantLook(this.folder);
  final String folder;

  @override
  String get id => vibrantId;

  @override
  FrameLookPasses open() => VibrantPasses(folder);
}

/// The look's passes in one builder. The bloom chain has [levels] targets
/// from half the scene's size down.
class VibrantPasses extends FrameLookPasses {
  VibrantPasses(this._folder);
  final String _folder;
  late final _file = '$_folder/scenes.yml';

  static const levels = 6;

  /// The range of the histogram in log2 luminance.
  static const _least = -12.0, _most = 4.0;

  double _bloomShare = 1;
  bool _adapts = true;

  VibrantValues _values = VibrantValues();

  /// The factor of the curve ([VibrantValues.whiteScale]).
  double _whiteScale = 1;
  String? _scene;
  String? _problem;

  int _width = 0, _height = 0;
  bool _displayValues = false;
  final _steps = <_BloomStep>[];
  final _groups = <int>[1, 1, 1];

  final _bins = Uint8List(256 * 4);
  final _exposure = Float32List(16);
  late final _exposureBytes = _exposure.buffer.asUint8List();
  final _grade = Float32List(32);
  late final _gradeBytes = _grade.buffer.asUint8List();

  final _firstBlocks = <String, Uint8List>{};
  final _firstTextures = <String, TextureRef>{};
  final _exposureBlocks = <String, Uint8List>{};
  final _histogramTextures = <String, TextureRef>{};
  final _histogramStorage = <String, StorageRef>{};
  final _adaptStorage = <String, StorageRef>{};
  final _gradeBlocks = <String, Uint8List>{};
  final _gradeTextures = <String, TextureRef>{};

  @override
  void optionsChanged(Map<String, Object?> prefs) {
    final percent = num.tryParse('${prefs[vibrantBloomKey]}') ?? 100;
    _bloomShare = percent.clamp(0, 200) / 100;
    _adapts = '${prefs[vibrantAdaptationKey]}' != '0';
    // The next frame reads the values again.
    _scene = null;
    _surfacesProblem = null;
    final last = _surfaces;
    _surfaces = _readSurfaces('$_folder/materials.yml', last);
  }

  MaterialTable? _surfaces;
  String? _surfacesProblem;

  @override
  SurfaceLook? get surfaces => _surfaces;

  // alloc-cold: a change of an option.
  MaterialTable? _readSurfaces(String file, MaterialTable? last) {
    try {
      return MaterialTable.read(File(file).readAsStringSync(), light: _lightOf);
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
  SurfaceLight _lightOf(String scene) {
    try {
      return surfaceLight(
        VibrantValues.read(
          File(_file).readAsStringSync(),
          scene,
          displayValues: false,
        ),
      );
    } on FormatException {
      // The passes report the file's problem.
    } on FileSystemException {
      // As above.
    }
    return SurfaceLight();
  }

  bool get _blooms => _bloomShare > 0 && _values.strength > 0;
  bool get _adapting => _adapts && _values.adaptation > 0;

  @override
  void beforePost(LookInputs f) {
    if (f.scene != _scene || f.displayValues != _displayValues) _read(f);
    if (f.width != _width || f.height != _height) _size(f);
    if (_problem case final p?) f.warn(p);
    if (_surfacesProblem case final p?) f.warn(p);
    if (_blooms) _bloom(f);
    if (_adapting) _adapt(f);
  }

  // alloc-cold: a change of the scene or of an option.
  void _read(LookInputs f) {
    _scene = f.scene;
    _displayValues = f.displayValues;
    _problem = null;
    try {
      _values = VibrantValues.read(
        File(_file).readAsStringSync(),
        f.scene,
        displayValues: f.displayValues,
      );
      _whiteScale = _values.whiteScale;
    } on FormatException catch (e) {
      _problem = 'vibrant: ${e.message} The look keeps its last values.';
    } on FileSystemException catch (e) {
      _problem =
          'vibrant: $_file cannot be read, ${e.message}. The look keeps its '
          'last values.';
    }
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
    ]).buffer.asUint8List();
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
  }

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
  void grade(LookInputs f, RenderPassPlan into) {
    final v = _values, tint = f.vignette;
    final g = _grade
      ..[0] = v.compensation + f.gradingStops
      ..[1] = _adapting ? v.adaptation : 0
      ..[2] = v.lowest
      ..[3] = v.highest
      ..[4] = v.key - f.gradingStops
      ..[5] = _blooms ? v.strength * _bloomShare / levels : 0
      ..[6] = f.displayValues ? 1 : 0
      ..[7] = f.extendedRange ? 1 : 0
      ..[8] = v.contrast
      ..[9] = v.start
      ..[10] = v.length
      ..[11] = v.toe
      ..[12] = f.extendedRange ? v.peak : 1
      ..[13] = _whiteScale
      ..[14] = v.lineEnd
      ..[15] = v.lineTop
      ..[19] = v.saturation
      ..[23] = v.vibrance;
    for (var i = 0; i < 3; i++) {
      g
        ..[16 + i] = v.shadows[i] * f.shadowCast[i]
        ..[20 + i] = v.highlights[i] * f.highlightCast[i];
    }
    for (var i = 0; i < 7; i++) {
      g[24 + i] = tint[i];
    }
    _gradeBlocks['Grade'] = f.block('vibrant grade', _gradeBytes);
    f.draw(
      'grade',
      'Vibrant/grade.frag',
      into: into,
      blocks: _gradeBlocks,
      textures: _gradeTextures
        ..['scene'] = f[FrameInput.sceneColour]!
        ..['bloom'] = _blooms ? _steps[0].targetIn(f) : _black
        ..['exposure'] = _adapting ? f[FrameInput.exposure]! : _noExposure,
    );
  }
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
