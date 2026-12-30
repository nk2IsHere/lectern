// The bounce light of the look. An isolate cuts the shown scene into cells
// that line up with its blocks. Compute passes gather the light that comes to
// the open sides of the cells and to probes between them, and the surfaces of
// the scene read it (SurfaceLight.bounce). The passes rest once the light has
// settled and start again when a lamp or the sky changes.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lectern_mod/look.dart';
import 'package:prismarine_gi/prismarine_gi.dart';

import 'bounce_grid.dart';
import 'bounce_loader.dart';
import 'bounce_store.dart';
import 'bounce_values.dart';
import 'bounce_volume.dart';
import 'vibrant_values.dart';

/// The option of the bounce light, `off` or `high`. Medium by default. Off
/// keeps Enlighten and the ambient colours.
const vibrantBounceKey = 'Vibrant - Bounce Light';

/// An option of the tools, `1` for frames that wait for the cells of their scene
/// and thus do not depend on the time that an isolate takes.
const vibrantWaitKey = 'Vibrant - Wait For Cells';

/// The cells and the probes of a scene at most, the sides of an update with
/// their rays, and the rounds over all sides until the light has settled. These
/// are at least [least] and go on up to [rounds] until [updates] have run. A
/// small scene has little cost from many rounds and the most noise with few.
typedef BounceQuality = ({
  int cells,
  int probes,
  int sides,
  int rays,
  int least,
  int updates,
  int rounds,
});

/// The light of the surroundings of the shown scene in one builder.
class VibrantBounce {
  /// The light with the values of the look's folder [_folder]. The cut scenes
  /// are kept in [store], by default a folder of the player's data.
  VibrantBounce(this._folder, {required String store}) : _store = store;
  final String _folder;
  final String _store;

  static const BounceQuality medium = (
    cells: 10000000,
    probes: 6000,
    sides: 16384,
    rays: 16,
    least: 16,
    updates: 240,
    rounds: 40,
  );
  static const BounceQuality high = (
    cells: 18000000,
    probes: 8192,
    sides: 32768,
    rays: 24,
    least: 26,
    updates: 384,
    rounds: 64,
  );

  /// The rays and the probes of an update of the probes.
  static const _probeRays = 128, _probes = 256;

  /// The most that a probe keeps of its light in an update.
  static const _keeps = 0.95;

  /// The texels of a row in the textures of the sides, as
  /// `bodies/look_sides.glsl` has them.
  static const sideRow = 2048;

  /// The updates of the sides in a frame while a scene has no light yet, and
  /// the rounds that they last.
  static const _rush = 6, _rushRounds = 4;

  /// The rounds after which the light can be shown, and the updates at most
  /// that a scene's first frame makes for them.
  static const _ready = 2, _opening = 48;

  BounceQuality? _quality;
  BounceValues _values = BounceValues();
  String? _scene, _key;
  final _loading = <String, BounceLoader>{};
  String? problem;

  BounceCopy? _copy;
  GiProbes? _p;
  BounceLight? _light, _given;

  /// How much of the scene has the light, from 0 to 1.
  double _in = 0;

  /// The block of the probes and the cells for the passes, and the one that the
  /// surfaces read, with the numbers of the mood.
  Uint8List _block = Uint8List(ProbeBlock.floatCount * 4);
  final _shown = Float32List(ProbeBlock.floatCount);
  late final _shownBytes = Uint8List.sublistView(_shown);

  /// The updates of the sides in every frame that a tool asked for.
  int? _forced;

  /// The next side of the updates, the rounds over all sides since the light
  /// changed, and those of the whole scene.
  int _first = 0, _round = 0, _turn = 0;

  /// The rounds of the probes when the light last changed, and the round from
  /// which they then went on.
  double _probeStart = 0;
  int _probeRound = 0;

  /// Whether this frame updates the sides, where they take turns with the probes.
  bool _sidesNext = false;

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
  static const _samplers = [5];
  static const _format = 'R16G16B16A16_FLOAT';

  // alloc-cold: a change of the scene or of the light.
  /// Returns the light of [scene] with its values [v], or null for a scene
  /// without it. Until the scene is cut into cells, its surfaces have the
  /// programs already and keep the light of the scene itself. Without [shown]
  /// the caller only lists the scene, and [version] does not count its light.
  BounceLight? lightOf(String scene, BounceValues v, {bool shown = true}) {
    final q = _quality;
    if (q == null || !v.on) return null;
    final light = switch (_copies[_keyOf(scene, v)]) {
      final copy? => _lightWith(copy),
      _ => _none,
    };
    if (shown) _given = light;
    return light;
  }

  static final _lights = Expando<BounceLight>();

  // alloc-cold: once per scene.
  static BounceLight _lightWith(BounceCopy copy) =>
      _lights[copy.probes] ??= _over(BounceStore.bytesOf(copy.probes.probes));

  static final _none = _over(Uint8List(16));

  // alloc-cold: once per scene.
  static BounceLight _over(Uint8List probes) => BounceLight(
    probes: BufferTexture(probes, 'R32G32B32A32_FLOAT'),
    irradiance: const TargetTexture('look.giIrradiance'),
    distance: const TargetTexture('look.giDistance'),
    cells: const TargetTexture('look.giCells', layers: 0),
    sides: const TargetTexture('look.giSides'),
    sidesLamps: const TargetTexture('look.giSidesLamps'),
  );

  /// A number that changes when the shown scene has another light than the last
  /// one that [lightOf] gave.
  int version = 0;

  /// The copies by scene, kept for the last scenes and the next one.
  static final _copies = <String, BounceCopy?>{};
  static const _kept = 3;

  // alloc-cold: a change of an option.
  void optionsChanged(Map<String, Object?> prefs) {
    _waits = prefs[vibrantWaitKey] == '1';
    final quality = switch (prefs[vibrantBounceKey]) {
      'off' => null,
      'high' => high,
      _ => medium,
    };
    // Another option keeps the light that the frames have gathered.
    if (identical(quality, _quality)) return;
    _quality = quality;
    _scene = null;
    if (_quality == null) _drop();
  }

  // alloc-cold: a change of the scene or of an option.
  void _drop() {
    _p = null;
    _copy = null;
    _light = null;
    _in = 0;
  }

  // alloc-cold: as above.
  void _enter(SceneFrame f, BounceValues v) {
    // The bytes of the last scene, which Lectern has a copy of.
    if (_light case final last?) f.forget(last.probes);
    if (_words case final last?) f.forget(last);
    _words = null;
    _scene = f.scene;
    _key = _keyOf(f.scene, v);
    _drop();
    problem = null;
  }

  // alloc-cold: once per scene.
  String _keyOf(String scene, BounceValues v) =>
      '$scene ${_quality!.cells} ${v.box}';

  // alloc-cold: once per scene.
  BounceSet _setOf(SceneFrame f, BounceValues v) => (
    scene: f.scene,
    meshes: f.meshes(),
    fileSizes: f.fileSizes(),
    materialsText: File('$_folder/materials.yml').readAsStringSync(),
    box: v.box,
    cells: _quality!.cells,
    probes: _quality!.probes,
  );

  /// Whether a frame waits for the cells of its scene ([vibrantWaitKey]).
  bool _waits = false;

  // alloc-cold: once per scene.
  void _load(SceneFrame f, BounceValues v) {
    final key = _keyOf(f.scene, v);
    if (_copies.containsKey(key) || _loading.containsKey(key)) return;
    final BounceSet set;
    try {
      set = _setOf(f, v);
    } on FileSystemException catch (e) {
      problem = 'vibrant: ${e.path} cannot be read, ${e.message}.';
      return _keep(key, null);
    }
    if (_waits) {
      final kept = BounceStore(_store).read(BounceStore.nameOf(set));
      return _keep(key, kept ?? _cut(f, set));
    }
    _loading[key] = BounceLoader(set, f.folder, _store);
  }

  // alloc-cold: once per scene, for a tool that cannot wait for an isolate.
  /// Cuts the scene of [set] in this frame.
  BounceCopy? _cut(SceneFrame f, BounceSet set) {
    final all = stillMeshes(set.meshes);
    final mail = f.readGeometry(set.scene, f.folder, all, now: true);
    return buildBounceCopy(set, SceneGeometry.fromBytes(mail.take()!));
  }

  /// Lets the isolates end that still wait for a scene.
  void stop() {
    for (final loader in _loading.values) {
      loader.drop();
    }
  }

  /// Takes the cells that are there by now.
  void _takeLoaded(SceneFrame f) {
    if (_loading.isEmpty) return;
    for (final MapEntry(:key, value: loader) in [..._loading.entries]) {
      if (!loader.isDone) {
        loader.ask(f);
        continue;
      }
      BounceCopy? copy;
      try {
        copy = loader.take();
      } on StateError catch (e) {
        problem =
            'vibrant: the bounce light of ${loader.set.scene} failed, '
            '${e.message}';
      }
      _keep(key, copy);
    }
  }

  // alloc-cold: once per scene.
  void _keep(String key, BounceCopy? copy) {
    _loading.remove(key);
    _copies[key] = copy;
    while (_copies.length > _kept) {
      _copies.remove(_copies.keys.first);
    }
  }

  // alloc-cold: once per scene, for a tool that cannot wait for an isolate.
  /// Builds the copy of the scene of [f] with the values [v] at once.
  void loadNow(SceneFrame f, BounceValues v) {
    if (_quality == null || !v.on) return;
    final key = _keyOf(f.scene, v);
    if (!_copies.containsKey(key)) _keep(key, _cut(f, _setOf(f, v)));
  }

  // alloc-cold: once per scene listing.
  /// Reads the cells of the scene of [f] ahead of its first frame, and lists
  /// the programs of its light. The cells hold the places of the agents.
  void prepare(SceneFrame f, VibrantValues mood) {
    if (_quality == null || !mood.bounce.on) return;
    if (f.placed) _load(f, mood.bounce);
    for (final p in _programs) {
      f.dispatch(p, 'Vibrant/$p.comp', _groups);
    }
  }

  static const _programs = [
    'gi_cells',
    'gi_sides',
    'gi_sides_copy',
    'gi_trace',
    'gi_blend',
    'gi_copy',
  ];

  // alloc-cold: once per scene.
  void _take(BounceCopy? copy) {
    if (copy == null) return;
    _copy = copy;
    final p = _p = GiProbes(copy.probes)
      ..raysPerProbe = _probeRays
      ..probesPerUpdate = _probes
      ..hysteresis = _keeps;
    p.advance();
    _block = Uint8List.fromList(p.block.bytes);
    _shownBytes.setAll(0, _block);
    _light = _lightWith(copy);
    _restart();
    if (!identical(_light, _given)) version++;
  }

  void _restart() {
    _p!.restart();
    _first = _round = _turn = 0;
    _probeStart = 0;
    _probeRound = 0;
    _lampCount = -1;
    _cellFrames = 4;
  }

  /// Adds the updates of the light to the frame [f] in the mood [mood], before
  /// its surfaces draw.
  void update(SceneFrame f, VibrantValues mood) {
    final q = _quality, v = _values = mood.bounce;
    if (q == null || !v.on) return;
    _takeLoaded(f);
    if (f.scene != _scene) _enter(f, v);
    // Display values without a sun of the look have no surfaces that read the
    // light. Only the views show it there.
    if (f.displayValues && mood.relitSun == null && v.view == 0) return;
    if (_p == null) {
      if (!_copies.containsKey(_key)) _load(f, v);
      _take(_copies[_key]);
      if (_p == null) return _wait(f);
    }
    final p = _p!, grid = _copy!.grid;
    _fillLights(f, p, mood);
    _targets(f, p, grid, q);
    if (_cellFrames > 0) _writeCells(f, grid, p);
    final all = _count(grid, q, opens: f.reset);
    final rounds = roundsOf(grid.sides, q);
    // A light that shows already takes its last rounds in turn with the probes,
    // as both in one frame would make the frames after each cut slower.
    _sidesNext = !_sidesNext;
    final both = _forced != null || _turn < _rushRounds;
    if (both || _sidesNext) {
      for (var u = 0; u < all && _round < rounds; u++) {
        _updateSides(f, grid, q, p, u);
      }
    }
    // The probes follow the sides and rest a few rounds after them.
    if ((both || !_sidesNext) &&
        (p.cycles - _probeStart < rounds * 0.5 + 4 || _round < rounds)) {
      final n = p.cycles < 1 ? (p.volume.activeCount / p.count).ceil() : 0;
      for (var i = 0; i < math.max(all, f.reset ? n : 0); i++) {
        _updateProbes(f, p, i);
      }
    }
    if (_turn >= _ready || _in > 0) {
      // A cut hides the change to this light. Else it fades in.
      _in = f.reset || v.fade <= 0 || _forced != null
          ? 1
          : math.min(1, _in + f.step / v.fade);
    }
    _show(f, mood, grid);
  }

  /// Returns the rounds after which the light of [sides] sides rests.
  static int roundsOf(int sides, BounceQuality q) {
    final updates = (sides + q.sides - 1) ~/ q.sides;
    if (updates == 0) return q.least;
    return math.max(
      q.least,
      math.min(q.rounds, (q.updates + updates - 1) ~/ updates),
    );
  }

  /// Returns the round from which the light goes on after a change by the share
  /// [change], when it rests after [rounds]. A small change keeps more of the
  /// old light and less noise. At most one part in 200 of all light is still the
  /// old one at the rest, as a round weighs by its number.
  static int roundAfter(double change, int rounds) {
    if (change > _other) return 1;
    var back = 4;
    while (back > 1 &&
        change * back * (back + 1) * 200 > rounds * (rounds + 1)) {
      back--;
    }
    return back;
  }

  /// The updates of the sides in a frame. The first one of a scene, which
  /// [opens] it, makes enough of them to show the light at once.
  int _count(BounceGrid g, BounceQuality q, {required bool opens}) {
    if (_forced case final n?) return n;
    if (_turn >= _rushRounds) return 1;
    if (!opens || _turn >= _ready) return _rush;
    final whole = _ready * ((g.sides + q.sides - 1) ~/ q.sides);
    return math.min(whole, _opening);
  }

  /// Gives the surfaces the textures and the block that they bind while the
  /// scene has no cells yet. They keep the light of the scene itself.
  void _wait(SceneFrame f) {
    f.volume('giCells', 1, 1, 1, 'R32_UINT');
    for (final name in const [
      'giSides',
      'giSidesLamps',
      'giIrradiance',
      'giDistance',
    ]) {
      f.storage(name, 1, 1, _format);
    }
    for (var i = 0; i < _shown.length; i++) {
      _shown[i] = 0;
    }
    f.blockOf(BounceLight.role, _shownBytes);
  }

  static const _weights = [0.3, 0.59, 0.11];

  /// Writes the numbers of the mood for the surfaces, in the rows that
  /// `bodies/look_sides.glsl` names.
  void _show(SceneFrame f, VibrantValues mood, BounceGrid grid) {
    final v = mood.bounce, hue = v.skyTint ?? mood.ambient, to = _shown;
    final painted = f.light.sky, own = v.skyTint != null;
    final paint = !own && painted != null && painted.covers
        ? painted.values
        : null;
    const sky = ProbeBlock.rayRotation, host = ProbeBlock.probeLamps;
    var grey = 0.0;
    if (paint != null) {
      for (var k = 0; k < 3; k++) {
        grey += _weights[k] * (0.7 * paint[k] + 0.3 * paint[4 + k]);
      }
    }
    var bright = 0.0;
    for (var k = 0; k < 3; k++) {
      // Half of the painted hue, as in the sky's own light.
      final c = grey > 0
          ? 0.5 + 0.5 * (0.7 * paint![k] + 0.3 * paint[4 + k]) / grey
          : 1.0;
      to[sky + k] = hue[k] * c;
      bright += _weights[k] * to[sky + k];
    }
    if (bright < 1e-3) bright = 1e-3;
    for (var k = 0; k < 3; k++) {
      to[sky + k] /= bright;
    }
    to
      ..[sky + 3] = v.sky
      ..[sky + 4] = _in * _in * (3 - 2 * _in)
      ..[sky + 5] = grid.low.x
      ..[sky + 6] = grid.low.y
      ..[sky + 7] = grid.low.z
      ..[sky + 8] = grid.high.x
      ..[sky + 9] = grid.high.y
      ..[sky + 10] = grid.high.z
      ..[sky + 11] = BounceGrid.ends
      ..[host + 1] = v.strength
      ..[host + 2] = v.mood
      ..[host + 3] = v.ambient;
    f.blockOf(BounceLight.role, _shownBytes);
  }

  /// Declares the textures. They keep their texels while the passes rest.
  void _targets(SceneFrame f, GiProbes p, BounceGrid g, BounceQuality q) {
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

  void _writeCells(SceneFrame f, BounceGrid g, GiProbes p) {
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
        ..['Probes'] = _block
        ..['Bounce'] = f.block('vibrant bounce cells', _bounceBytes),
      storage: _cellStorage
        ..['RawVoxels'] = _wordsOf(g)
        ..['giCells'] = f.image('giCells'),
    );
  }

  /// The sides of [g] whose light has been written since the start.
  double _writtenOf(BounceGrid g) => (_turn == 0 ? _first : g.sides).toDouble();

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
      ..[24] = _turn.toDouble()
      ..[25] = _writtenOf(g);
  }

  void _updateSides(
    SceneFrame f,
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
      ..['Probes'] = _block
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

  void _updateProbes(SceneFrame f, GiProbes p, int i) {
    final u = _updateAt(i);
    // The probes keep as much of the old light as the sides do.
    final round = (p.cycles - _probeStart).floor() + _probeRound;
    p
      ..hysteresis = math.min(_keeps, 1 - 1 / (1 + round))
      ..advance();
    final block = f.block(u.probeRole, p.block.bytes);
    _bounce[25] = _writtenOf(_copy!.grid);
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
    return _words = InlineBuffer(BounceStore.bytesOf(g.words), constant: true);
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
  void _fillLights(SceneFrame f, GiProbes p, VibrantValues mood) {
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
    _sky(f, mood, day);
    to
      ..[3] = count.toDouble()
      ..[12] = v.sun * (f.displayValues ? 1 : mood.sun)
      ..[13] = v.lamps * mood.lamps
      ..[14] = v.baked
      ..[15] = v.glow;
    p.lamps = held;
    _changed(count);
  }

  /// Writes the radiance of the sky, whose brightness follows the sun [day].
  /// Its hues are those of the painted sky.
  void _sky(SceneFrame f, VibrantValues mood, double day) {
    final baked = f.displayValues && mood.relitSun != null;
    if (baked) day = 1;
    final v = _values, to = _bounce, sky = f.light.sky;
    final paint = sky != null && sky.covers ? sky.values : null;
    for (var row = 0; row < 3; row++) {
      // A scene that the look lights anew has its sky in the light of that sun.
      final own = switch (row) {
        0 => baked ? mood.relitZenith : v.zenith,
        1 => baked ? mood.relitHorizon : v.horizon,
        _ => baked ? mood.relitGround : v.ground,
      };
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
    final back = roundAfter(off / all, roundsOf(_copy!.grid.sides, _quality!));
    if (_round > back) {
      _round = back;
      _probeStart = _p!.cycles;
      _probeRound = back;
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
    _forced = updates;
    if (_p != null) _restart();
  }

  /// Draws the probes or the cells over the scene of [f] when the values ask
  /// for it.
  void view(SceneFrame f) {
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
      ..['Probes'] = _block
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
