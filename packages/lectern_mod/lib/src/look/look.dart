import 'dart:typed_data';

import 'package:prismarine_programs/program.dart';

import '../mod_folders.dart';
import '../protocol.dart' show readJson;
import 'grade.dart';
import 'lights.dart';
import 'look_frame.dart';
import 'look_layout.dart';
import 'look_values.dart' as values;
import 'look_wire.dart';
import 'sky_colours.dart';
import 'surfaces.dart';

/// The surfaces of a look. Another object means that the light of a scene has
/// changed too, thus Lectern asks for it again.
final class LookSurfaces {
  // alloc-cold: a change of the options or of a scene's light
  LookSurfaces(
    this.table, {
    this.blockLights = 0,
    this.blockShadows = 0,
    this.reflections = 0,
  });

  final SurfaceTable table;

  /// The most glowing blocks that light a frame and those of them that cast
  /// shadows. A look with 0 has no block lights.
  final int blockLights, blockShadows;

  /// The reflections of the drawn scene in smooth surfaces, 0 for none, 1 for
  /// a short march and 2 for a long one.
  final int reflections;

  // alloc-cold: as above
  /// The same surfaces for a scene with another light.
  LookSurfaces renewed() => LookSurfaces(
    table,
    blockLights: blockLights,
    blockShadows: blockShadows,
    reflections: reflections,
  );
}

/// The game's own camera at the start of a frame.
final class LookShot {
  /// The scene's file without its extension, and the camera's agent.
  String scene = '', agent = '';

  /// The camera's place and its turn as a quaternion.
  final position = Float64List(3), rotation = Float64List(4);

  /// The numbers of [Look.cameraKeys] in their order.
  Float64List keys = Float64List(0);
}

/// The part of a mod that gives the 3D scenes another look. Lectern makes one
/// for each isolate that builds frames and calls it in the order of the
/// methods. It describes passes and values, and Lectern draws them.
abstract class Look extends ProgramPart {
  late final _frame = LookFrame(
    (request) => ask(request.index),
    () => input,
    () => output,
    () => requests,
  );
  final _shot = LookShot();

  /// The folders of the mod. They are there before the first call.
  late final ModFolders folders;

  /// The names of the camera's own numbers that [LookShot.keys] has. A camera
  /// without one gives 0.
  List<String> get cameraKeys => const [];

  /// The player's options by their name. It comes before the first frame and
  /// after each change.
  void optionsChanged(Map<String, String> options) {}

  /// A frame begins, before anything reads the surfaces. [frame] can give the
  /// visible agents.
  void beforeFrame(LookShot shot, LookFrame frame) {}

  /// The surfaces, or null to keep the shipped ones.
  LookSurfaces? get surfaces => null;

  /// The grading of the shown scene, or null for the shipped one.
  LookGrade? get grade => null;

  /// The entry of the look's files whose values the frame has, for its editor,
  /// or null for those of the scene itself.
  String? get entry => null;

  /// The light of [scene]. With [listing] the scene is only made ready.
  SurfaceLight lightOf(String scene, {required bool listing}) => SurfaceLight();

  /// The light in the place of the baked one of [scene], or null to keep it.
  BakedSceneLight? bakedLightOf(String scene) => null;

  /// The sky of [scene], or null to keep the shipped one. The scene's own
  /// colours are display values with [displayValues].
  SkyColours? skyOf(String scene, {required bool displayValues}) => null;

  /// Lists the passes for a scene that opens soon.
  void beforeScene(LookFrame frame) {}

  /// Adds passes before the opaque surfaces draw.
  void beforeOpaque(LookFrame frame) {}

  /// Adds passes after the opaque surfaces.
  void afterOpaque(LookFrame frame) {}

  /// Adds passes over the whole scene.
  void beforePost(LookFrame frame) {}

  /// Draws the scene into its last pass, with `intoScene`.
  void compose(LookFrame frame);

  // The calls of Lectern.

  LookSurfaces? _surfaces;
  LookGrade? _grade;
  int _surfacesVersion = 0, _tableVersion = 0, _gradeVersion = 0;

  @override
  void step() => throw UnsupportedError('A look has no step.');

  @override
  int call(int number) {
    _frame.start();
    try {
      return _run(number);
    } catch (_) {
      _frame.endBroken();
      rethrow;
    }
  }

  int _run(int number) {
    switch (number) {
      case lookBeforeOpaqueCall:
        beforeOpaque(_frame..take());
      case lookAfterOpaqueCall:
        afterOpaque(_frame..take());
      case lookBeforePostCall:
        beforePost(_frame..take());
      case lookComposeCall:
        compose(_frame..take());
      case lookSceneCall:
        _frame
          ..begin()
          ..take();
        beforeScene(_frame);
      case lookFrameCall:
        _takeShot();
        beforeFrame(_shot, _frame);
      default:
        return _change(number);
    }
    _versions();
    _frame.end();
    return 0;
  }

  void _takeShot() {
    final words = input.ints, numbers = input.floats;
    _frame
      ..begin()
      ..scene = _shot.scene = _frame.hostText(words[shotScene]);
    _shot.agent = _frame.hostText(words[shotAgent]);
    for (var i = 0; i < 3; i++) {
      _shot.position[i] = numbers[shotCamera + i];
    }
    for (var i = 0; i < 4; i++) {
      _shot.rotation[i] = numbers[shotCamera + 3 + i];
    }
    final keys = _shot.keys;
    for (var i = 0; i < keys.length; i++) {
      keys[i] = numbers[shotKeys + i];
    }
  }

  /// Tells Lectern what has changed.
  void _versions() {
    final now = surfaces;
    if (!identical(now, _surfaces)) {
      if (!identical(now?.table, _surfaces?.table)) _tableVersion++;
      _surfaces = now;
      _surfacesVersion++;
    }
    final grading = grade;
    if (!identical(grading, _grade)) {
      _grade = grading;
      _gradeVersion++;
    }
    final name = entry;
    _frame
      ..answer(answerSurfaces, now == null ? -1 : _surfacesVersion)
      ..answer(answerTable, _tableVersion)
      ..answer(answerGrade, grading == null ? -1 : _gradeVersion)
      ..answer(answerEntry, name == null ? -1 : _frame.textNumber(name));
  }

  // alloc-cold: a change of the options or of a scene
  int _change(int number) {
    switch (number) {
      case lookBindCall:
        final given = (readJson(input)! as Map).cast<String, Object?>();
        folders = ModFolders.fromJson((given['folders']! as Map).cast());
        _frame.light.faces = Float32List.fromList([
          for (final v in given['faces']! as List) (v as num).toDouble(),
        ]);
        final keys = cameraKeys;
        _shot.keys = Float64List(keys.length);
        final to = LookWriter(output, _frame.numberOf)..at = _frame.end();
        to.all(keys, to.text);
        _frame.endAt(to.at);
        return 0;
      case lookOptionsCall:
        optionsChanged((readJson(input)! as Map).cast());
        _versions();
        _frame.end();
        return 0;
      case lookSurfacesCall:
        final own = _surfaces!;
        final to = LookWriter(output, _frame.numberOf)..at = _frame.end();
        to
          ..integer(own.blockLights)
          ..integer(own.blockShadows)
          ..integer(own.reflections);
        if (input.ints[0] != 0) values.surfaceTable(to, own.table);
        _frame.endAt(to.at);
        return 0;
      case lookGradeCall:
        _give(_grade, values.lookGrade);
        return 0;
      case lookLightCall:
        final light = lightOf(_sceneOfCall(), listing: input.ints[1] != 0);
        _number(light.bounce);
        _give(light, values.surfaceLight);
        return 0;
      case lookBakedCall:
        final light = bakedLightOf(_sceneOfCall());
        _number(light?.around);
        _give(light, values.bakedLight);
        return 0;
      case lookSkyCall:
        _give(
          skyOf(_sceneOfCall(), displayValues: input.ints[1] != 0),
          values.skyColours,
        );
        return 0;
    }
    return super.call(number);
  }

  String _sceneOfCall() => _frame.hostText(input.ints[0]);

  // alloc-cold: as above
  /// Gives the textures of [light] their numbers before its values.
  void _number(BounceLight? light) {
    if (light == null) return;
    for (final t in [
      light.probes,
      light.irradiance,
      light.distance,
      light.cells,
      light.sides,
      light.sidesLamps,
    ]) {
      _frame.numberOf(t);
    }
  }

  // alloc-cold: as above
  void _give<T extends Object>(T? value, T Function(LookWire w, T? v) of) {
    final to = LookWriter(output, _frame.numberOf)..at = _frame.end();
    to.maybe(value, (v) => of(to, v));
    _frame.endAt(to.at);
  }
}
