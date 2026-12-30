// The look of a mod that is a program of its own. Its part `Look`
// (lectern_mod) runs on the thread that builds the frames and describes values
// and passes over shared memory (docs/areas/look.md "A look as a program").
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:lectern_mod/look_host.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_programs/host.dart';

import '../../post/look_grade.dart';
import '../frame_look.dart';
import '../frame_source.dart';
import '../sky_paint.dart';
import '../surface_look.dart';
import 'look_orders.dart';
import 'scene_files.dart';

/// Makes the part [lookPart] of a mod, with the functions that serve it.
typedef JoinLook =
    HostPart Function({
      required int input,
      required int output,
      required int requests,
      required int Function(int number) onAsk,
      required void Function(String text) onLog,
    });

/// Makes the part of [look] in this isolate, without a program.
JoinLook directLook(Look Function() look) =>
    ({
      required input,
      required output,
      required requests,
      required onAsk,
      required onLog,
    }) => HostPart.direct(
      look,
      input: input,
      output: output,
      requests: requests,
      onAsk: onAsk,
      onLog: onLog,
    );

/// Joins the part of the running program [handle]. A call that takes longer than
/// [limit] milliseconds ends the look, 0 for never. A scene's first frame reads
/// the look's files, which takes a slow computer some time.
JoinLook programLook(ProgramHandle handle, {int limit = 250}) =>
    ({
      required input,
      required output,
      required requests,
      required onAsk,
      required onLog,
    }) => handle.join(
      lookPart,
      input: input,
      output: output,
      requests: requests,
      limit: limit,
      onAsk: onAsk,
      onLog: onLog,
    );

/// The look [id] of a mod, whose part [join] makes for each builder of frames.
final class ProgramLook extends FrameLook {
  ProgramLook(
    this.id, {
    required this.join,
    required this.folders,
    this.program = _same,
    this.hasProgram = _any,
    this.log,
  });
  static String _same(String program) => program;
  static bool _any(String program) => true;

  @override
  final String id;
  final JoinLook join;
  final ModFolders folders;

  /// The name that a stage of the mod has in Lectern, where the shaders of a
  /// mod's file have its id in front.
  final String Function(String program) program;

  /// Whether Lectern has a stage. A pass of the mod with another one is left
  /// out.
  final bool Function(String program) hasProgram;

  /// Takes the lines of the mod's mistakes. Without it they are warnings of the
  /// next frame.
  final void Function(String line)? log;

  @override
  FrameLookPasses open() => ProgramLookPasses(this);

  // alloc-cold: once per isolate
  /// Ends the parts of all looks in this isolate. An isolate that ends without it
  /// would keep the programs of the mods loaded.
  static void leaveAll() {
    for (final passes in [...ProgramLookPasses._open]) {
      passes.leave();
    }
  }
}

/// The mod's look in one builder of frames.
final class ProgramLookPasses extends FrameLookPasses {
  // alloc-cold: once per builder
  ProgramLookPasses(this.look) {
    try {
      _part = look.join(
        input: LookFacts.words * 8,
        output: 1 << 16,
        requests: 1 << 12,
        onAsk: _serve,
        onLog: _log,
      );
    } on ProgramException catch (e) {
      // A program that ended before, or a look that does not start.
      _over = true;
      _log(e.reason);
      return;
    }
    writeJson(_input, {
      'folders': look.folders.toJson(),
      'faces': LookInputs().light.faces,
    });
    _open.add(this);
    if (!_call(lookBindCall)) return;
    final from = _values();
    _keys = from.all(null, from.text);
  }

  final ProgramLook look;
  late final HostPart _part;

  /// The parts of this isolate that run.
  static final _open = <ProgramLookPasses>{};

  @override
  void close() => leave();
  late final _orders = LookOrders(
    program: look.program,
    hasProgram: look.hasProgram,
    warn: _warn,
  );
  List<String> _keys = const [];

  /// Whether the mod runs no more calls. The frames then have the shipped
  /// surfaces and the scene as it is. The memory of the part is gone, thus
  /// nothing may write facts into it.
  bool get isEnded => _over;
  bool _over = false;

  // The areas of the part, whose memory is freed with its end. A write after it
  // would change what the process has there by then.
  ProgramArea get _input => _alive.input;
  ProgramArea get _output => _alive.output;
  ProgramArea get _requests => _alive.requests;
  HostPart get _alive =>
      _over ? throw StateError('The look ${look.id} has ended.') : _part;

  // alloc-cold: once per builder
  /// Ends the part.
  void leave() {
    if (_over) return;
    _over = true;
    _open.remove(this);
    _surfacesVersion = _gradeVersion = -1;
    _entry = null;
    _part.leave();
  }

  /// The calls that threw so far. Other calls of a frame go well between them,
  /// thus the part's own count of those in a row does not end it.
  int _throws = 0;
  static const _mostThrows = 10;

  /// The texts of the mod so far. Each goes into the log once, as a mistake comes
  /// back with every frame. One with a number in it is another text each time,
  /// thus the log takes [_mostTexts] of them.
  final _logged = <String>{}, _lines = <String>[];
  static const _mostTexts = 200;

  bool _isNew(String text) {
    if (_logged.length > _mostTexts || !_logged.add(text)) return false;
    if (_logged.length <= _mostTexts) return true;
    _write('too many texts, the rest is left out.');
    return false;
  }

  // alloc-cold: a mistake of the mod
  void _log(String text) {
    if (_isNew(text)) _write(text);
  }

  // alloc-cold: a mistake of the mod
  void _write(String text) {
    final line = 'look ${look.id}: $text';
    look.log == null ? _lines.add(line) : look.log!(line);
  }

  void _warn(LookInputs f, String line) {
    if (_isNew(line)) f.warn(line);
  }

  // alloc-cold: a mistake of the mod
  void _tell(LookInputs f) {
    _lines.forEach(f.warn);
    _lines.clear();
  }

  // The calls.

  /// Runs the call [number]. False when the mod did not finish it.
  bool _call(int number) {
    switch (_part.call(number)) {
      case ProgramCall.done:
        return true;
      case ProgramCall.threw:
        _threw();
      case ProgramCall.ended:
        _ended();
    }
    return false;
  }

  /// Runs a call of a frame with the facts of [f] and carries out its orders.
  void _frameCall(int number, LookInputs f, {RenderPassPlan? into}) {
    if (_lines.isNotEmpty) _tell(f);
    if (_over) return;
    _inputs = f;
    _facts(f);
    if (!_call(number)) return;
    try {
      _orders.run(_output, f, into);
    } catch (e) {
      // An order that no frame can have. Those before it stay.
      // alloc: a mistake of the mod
      _log('$e');
    }
    _answers();
  }

  int _surfacesVersion = -1, _tableVersion = -1, _gradeVersion = -1;
  int _tableTaken = -1, _surfacesTaken = -2, _gradeTaken = -2;

  void _answers() {
    final words = _output.ints;
    _surfacesVersion = words[answerSurfaces];
    _tableVersion = words[answerTable];
    _gradeVersion = words[answerGrade];
    final entry = words[answerEntry];
    _entry = entry < 0 ? null : _orders.text(entry);
  }

  // alloc-cold: a mistake of the mod
  void _threw() {
    if (++_throws < _mostThrows) {
      // The numbers that the call gave hold for the next ones.
      _orders.run(_output, _inputs, null, namesOnly: true);
      return;
    }
    _log('ended after $_throws mistakes');
    leave();
  }

  // alloc-cold: the end of the mod
  void _ended() {
    _log('ended. ${_part.endReason}');
    leave();
  }

  @override
  String? get entry => _entry;
  String? _entry;

  // alloc-cold: a change of the options
  @override
  void optionsChanged(Map<String, Object?> prefs) {
    if (_over) return;
    writeJson(_input, {
      for (final MapEntry(:key, :value) in prefs.entries)
        if (value != null) key: '$value',
    });
    if (!_call(lookOptionsCall)) return;
    _orders.run(_output, null, null);
    _answers();
  }

  FrameSource? _source;
  LookInputs? _inputs;

  @override
  void beforeFrame(String scene, CameraState camera, FrameSource source) {
    if (_over) return;
    _source = source;
    final own = camera.game ?? camera, input = _input;
    final words = input.ints, numbers = input.floats;
    words
      ..[shotScene] = _text(scene)
      ..[shotAgent] = _text(own.agent)
      ..[shotKeyCount] = _keys.length;
    for (var i = 0; i < 3; i++) {
      numbers[shotCamera + i] = own.position[i];
    }
    for (var i = 0; i < 4; i++) {
      numbers[shotCamera + 3 + i] = own.rotation[i];
    }
    for (var i = 0; i < _keys.length; i++) {
      final value = own.keys(_keys[i]);
      numbers[shotKeys + i] = value is num
          ? value.toDouble()
          : (value == true ? 1 : 0);
    }
    if (!_call(lookFrameCall)) return;
    _orders.run(_output, null, null);
    _answers();
  }

  @override
  void beforeScene(LookInputs f) => _frameCall(lookSceneCall, f);
  @override
  void beforeOpaque(LookInputs f) => _frameCall(lookBeforeOpaqueCall, f);
  @override
  void afterOpaque(LookInputs f) => _frameCall(lookAfterOpaqueCall, f);
  @override
  void beforePost(LookInputs f) => _frameCall(lookBeforePostCall, f);

  @override
  void compose(LookInputs f, RenderPassPlan into) {
    final before = into.draws.length;
    _frameCall(lookComposeCall, f, into: into);
    if (into.draws.length > before) return;
    // Nothing of the mod shows the scene. Its frame goes on as it is.
    final colour = f[FrameInput.sceneColour];
    if (colour == null) return;
    f.draw(
      'scene',
      'post/scene_copy.frag',
      into: into,
      textures: _copied..['source'] = colour,
    );
  }

  final _copied = <String, TextureRef>{};

  // The facts.

  void _facts(LookInputs f) {
    final area = _input, words = area.ints, numbers = area.floats;
    final view = f.view, light = f.light, sky = light.sky;
    words
      ..[LookFacts.scene] = _text(f.scene)
      ..[LookFacts.width] = f.width
      ..[LookFacts.height] = f.height
      ..[LookFacts.flags] =
          (f.displayValues ? LookFacts.displayValues : 0) |
          (f.displayOutput ? LookFacts.displayOutput : 0) |
          (f.extendedRange ? LookFacts.extendedRange : 0) |
          (f.reset ? LookFacts.reset : 0) |
          (f.listing ? LookFacts.listing : 0) |
          (f.placed ? LookFacts.placed : 0) |
          (light.list == null ? 0 : LookFacts.hasLightList) |
          (light.lamps == null ? 0 : LookFacts.hasLamps) |
          (light.sunMaps == null ? 0 : LookFacts.hasSunMaps) |
          (sky == null ? 0 : LookFacts.hasSky) |
          (sky != null && sky.covers ? LookFacts.skyCovers : 0) |
          (sky != null && sky.hazes ? LookFacts.skyHazes : 0)
      ..[LookFacts.roles] = _orders.takeInputs(f)
      ..[LookFacts.cascades] = light.cascades
      ..[LookFacts.cascadeLayers] = light.cascadeLayers
      ..[LookFacts.lampCount] = light.lampCount;
    numbers
      ..[LookFacts.step] = f.step
      ..[LookFacts.exposureStops] = f.exposureStops
      ..[LookFacts.gradingStops] = f.gradingStops
      ..[LookFacts.lens] = view.tanX
      ..[LookFacts.lens + 1] = view.tanY
      ..[LookFacts.lens + 2] = view.near
      ..[LookFacts.lens + 3] = view.far
      ..[LookFacts.fogDensity] = light.fogDensity
      ..[LookFacts.fogStart] = light.fogStart
      ..[LookFacts.fogOpacity] = light.fogOpacity;
    for (var i = 0; i < 3; i++) {
      numbers
        ..[LookFacts.position + i] = view.position[i]
        ..[LookFacts.right + i] = view.right[i]
        ..[LookFacts.up + i] = view.up[i]
        ..[LookFacts.forward + i] = view.forward[i]
        ..[LookFacts.keyColour + i] = light.keyColour[i]
        ..[LookFacts.keyDirection + i] = light.keyDirection[i]
        ..[LookFacts.shadowBias + i] = light.shadowBias[i]
        ..[LookFacts.disc + i] = light.disc[i]
        ..[LookFacts.fogColour + i] = light.fogColour[i]
        ..[LookFacts.ambient + i] = light.ambient[i];
    }
    for (var i = 0; i < 4; i++) {
      numbers[LookFacts.tint + i] = light.tint[i];
      words[LookFacts.mask + i] = light.mask[i];
    }
    if (sky != null) {
      final rows = sky.values;
      for (var i = 0; i < LookFacts.skyRows; i++) {
        numbers[LookFacts.sky + i] = rows[i];
      }
      numbers[LookFacts.skyLight] = sky.light;
    }
    final lamps = light.sources;
    for (var i = 0, n = light.lampCount * LookFacts.lampNumbers; i < n; i++) {
      numbers[LookFacts.lamps + i] = lamps[i];
    }
  }

  // The texts that the facts give by their numbers.
  final _texts = <String, int>{}, _all = <String>[];

  int _text(String text) => _texts[text] ?? _newText(text);

  // alloc-cold: a scene or a camera of the game for the first time
  int _newText(String text) {
    _all.add(text);
    return _texts[text] = _all.length - 1;
  }

  // The requests.

  // alloc-cold: a scene or a cut
  int _serve(int number) => switch (LookRequest.values[number]) {
    LookRequest.text => _answerText(_all[_requests.ints[0]]),
    LookRequest.shownAgents => _answerText(
      [
        for (final a in _source?.agents ?? const <SceneAgent>[])
          if (a.visible) a.name,
      ].join('\n'),
    ),
    LookRequest.folder => _answerText(_inputs?.folder ?? ''),
    LookRequest.meshes => _meshes(),
    LookRequest.fileSizes => _fileSizes(),
    LookRequest.geometry => _geometry(),
  };

  // alloc-cold: as above
  int _answerText(String text) {
    final bytes = utf8.encode(text);
    _requests
      ..reserve(bytes.length)
      ..bytes.setAll(0, bytes)
      ..used = bytes.length;
    return bytes.length;
  }

  // alloc-cold: once per scene
  int _meshes() {
    final all = _inputs?.meshes() ?? const <LookMesh>[];
    final to = LookWriter(_requests, (_) => 0);
    for (final (:stem, :world) in all) {
      to.text(stem);
      for (final v in world) {
        to.number(v);
      }
    }
    _requests.used = to.at << 3;
    return all.length;
  }

  // alloc-cold: once per scene
  int _fileSizes() {
    final f = _inputs, to = LookWriter(_requests, (_) => 0);
    if (f == null) return 0;
    final all = sceneFileSizes(f.folder, f.scene, f.meshes());
    all.forEach(to.integer);
    return all.length;
  }

  // alloc-cold: once per scene
  int _geometry() {
    final from = LookReader(_requests, _orders.texture);
    final now = from.flag(null);
    final scene = from.text(null), folder = from.text(null);
    final meshes = [
      for (var n = from.integer(null); n > 0; n--)
        (
          stem: from.text(null),
          world: Float32List.fromList(from.numbers(null)),
        ),
    ];
    final mail = NativeMail();
    if (now) {
      giveSceneGeometry((folder, scene, meshes, mail.address));
    } else {
      Isolate.spawn(giveSceneGeometry, (
        folder,
        scene,
        meshes,
        mail.address,
      ), debugName: 'scene geometry');
    }
    return mail.address;
  }

  // The values.

  // alloc-cold: a change of the look or of a scene
  LookReader _values() {
    _orders.run(_output, null, null);
    return LookReader(_output, _orders.texture)
      ..at = _output.ints[answerValues];
  }

  // alloc-cold: as above
  T? _valueOf<T extends Object>(
    int number,
    String scene,
    bool flag,
    T Function(LookWire w, T? v) of,
  ) {
    if (_over) return null;
    _input.ints
      ..[0] = _text(scene)
      ..[1] = flag ? 1 : 0;
    if (!_call(number)) return null;
    final from = _values();
    return from.maybe<T>(null, (_) => of(from, null));
  }

  TableSurfaces? _surfaces;

  @override
  SurfaceLook? get surfaces {
    if (_surfacesVersion != _surfacesTaken) _takeSurfaces();
    return _surfaces;
  }

  // alloc-cold: a change of the look or of a scene's light
  void _takeSurfaces() {
    _surfacesTaken = _surfacesVersion;
    if (_over || _surfacesVersion < 0) {
      _surfaces = null;
      return;
    }
    final whole = _tableVersion != _tableTaken || _surfaces == null;
    _input.ints[0] = whole ? 1 : 0;
    if (!_call(lookSurfacesCall)) return;
    final from = _values();
    final lights = from.integer(null), shadows = from.integer(null);
    final reflections = from.integer(null);
    _tableTaken = _tableVersion;
    _surfaces = TableSurfaces(
      whole ? surfaceTable(from, null) : _surfaces!.table,
      light: (scene) =>
          _valueOf(lookLightCall, scene, false, surfaceLight) ?? SurfaceLight(),
      listed: (scene) =>
          _valueOf(lookLightCall, scene, true, surfaceLight) ?? SurfaceLight(),
      baked: (scene) => _valueOf(lookBakedCall, scene, false, bakedLight),
      sky: (scene, displayValues) =>
          switch (_valueOf(lookSkyCall, scene, displayValues, skyColours)) {
            final c? => SkyPaint.of(c),
            null => null,
          },
      blockLights: lights,
      blockShadows: shadows,
      reflections: reflections,
    );
  }

  LookGrade? _grade;

  @override
  LookGrade? get grade {
    if (_gradeVersion != _gradeTaken) {
      _gradeTaken = _gradeVersion;
      _grade = _gradeVersion < 0
          ? null
          : _valueOf(lookGradeCall, '', false, lookGrade);
    }
    return _grade;
  }
}
