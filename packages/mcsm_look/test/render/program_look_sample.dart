// A small look with a pass of each kind, once inside Lectern and once as the
// part of a mod.
import 'dart:convert';
import 'dart:typed_data';

import 'package:lectern_mod/look.dart' as mod;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

/// Builds frames with a look as a builder does.
final class Frames {
  Frames(FrameLook look) : passes = look.open() {
    passes.optionsChanged(const {'Sample - Lights': '16', 'Other': null});
  }
  final FrameLookPasses passes;
  final _inputs = LookInputs();
  final _slots = FrameSlots(), _screens = DrawKeep();
  final warnings = <String>{};

  FramePlan next(int frame, String scene) {
    final c = FrameContext(
      ShaderIndex.empty(const FolderSource('none')),
      width: 1280,
      height: 720,
      screens: _screens,
      slots: _slots,
    )..target('scene', const TargetSpec(1280, 720, 'R11G11B10_FLOAT'));
    final camera = CameraState(
      agent: 'cam',
      keys: (k) => switch (k) {
        'Exposure' => 0.5,
        'Sample' => true,
        _ => null,
      },
      position: [1.0 + frame, 2, 3],
      rotation: const [0, 0, 0, 1],
      fovDegrees: 50,
      near: 0.1,
      far: 100,
    );
    final f = _inputs
      ..begin(
        c,
        frame: frame,
        scene: '$scene.scene',
        camera: camera,
        step: 1 / 60,
      )
      ..displayValues = scene == 'adv_two'
      ..folder = '/scenes'
      ..source = _Source()
      ..[FrameInput.sceneColour] = const TargetTexture('scene')
      ..[FrameInput.depth] = const TargetTexture('depth');
    f.view.take(camera, 16 / 9);
    f.light
      ..list = scene == 'adv_one' ? Uint8List.fromList([1, 2, 3, 4]) : null
      ..lamps = scene == 'adv_two' ? Uint8List.fromList([5, 6, 7, 8]) : null
      ..sunMaps = scene == 'adv_two' ? Float32List.fromList([1, 2, 3, 4]) : null
      ..lampCount = 1
      ..fogDensity = 0.125
      ..sources[3] = 5
      ..mask[1] = 0xffffffff
      ..keyColour[2] = 0.75;
    passes
      ..beforeFrame(scene, camera, _Source())
      ..beforeOpaque(f)
      ..afterOpaque(f)
      ..beforePost(f);
    passes.compose(f, c.renderPass('last', const [Attachment('scene')]));
    warnings.addAll(c.warnings);
    return c.plan;
  }
}

/// All of [plan] as text, with the bytes of its blocks.
String textOf(FramePlan plan) => const JsonEncoder.withIndent(
  ' ',
).convert(planToJson(plan, base64Encode, format: planFormat));

class _Source implements FrameSource {
  @override
  List<SceneAgent> get agents => [
    for (final (name, visible) in [('zombie', true), ('hidden', false)])
      SceneAgent(
        name: name,
        keys: (_) => null,
        position: Float32List(3),
        rotation: Float32List(4),
        world: Float32List(16)..[0] = 2,
        visible: visible,
        meshes: ['mesh_$name'],
      ),
  ];
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

const sampleFolders = mod.ModFolders(
  own: '/mod',
  data: '/data/mod',
  cache: '/data/cache',
);

final _table = SurfaceTable(
  fallback: const SurfaceValues(),
  materials: const [
    (
      ['tile_*'],
      SurfaceValues(listed: true, relief: 0.5, emissiveArea: [0, 0, 1, 0.5]),
    ),
    (['glass_*'], SurfaceValues(glass: GlassValues(shadow: 0.25))),
    (
      ['water'],
      SurfaceValues(water: WaterValues(depth: 3, streams: true), steps: 4),
    ),
    (
      ['lamp'],
      SurfaceValues(
        sky: SkyPart.disc,
        lamp: LampValues(colour: [1, 0.5, 0.25], at: 0.75),
      ),
    ),
  ],
  meshes: const [
    (['cone*'], LampValues(colour: [1, 1, 1], beam: true)),
  ],
);
final _grade = const LookGrade(share: 1, contrast: 1.5, lift: [0.25, 0, 0]);

SurfaceLight _light(bool listing) => SurfaceLight()
  ..sun = listing ? 7 : 2
  ..lampsTint = const [0.5, 0.25, 1]
  ..airEnd = 64
  ..bounce = _bounce;
final _bounce = BounceLight(
  probes: BufferTexture(Uint8List.fromList([9, 8, 7, 6]), 'R8G8B8A8_UNORM'),
  irradiance: const TargetTexture('look.bright'),
  distance: const TargetTexture('look.bright', mip: 1),
  cells: const TargetTexture('look.cells', layers: 0),
  sides: const TargetTexture('look.bright'),
  sidesLamps: const TargetTexture('look.bright'),
);
final _baked = BakedSceneLight(
  sun: const [3, 2, 1],
  zenith: const [1, 1, 1],
  horizon: const [1, 1, 1],
  ground: const [1, 1, 1],
  sideOfScene: true,
  lampHue: -0.25,
  key: const [0, 1, 0],
  around: _bounce,
);
const _sky = SkyColours(
  zenith: [0.1, 0.2, 0.4],
  horizon: [0.5, 0.4, 0.3],
  blend: 0.5,
  share: 1,
  haze: 0.25,
  scene: 'adv_one',
);

final _words = InlineBuffer(_native(), constant: true);
Uint8List _native() {
  final bytes = mod.NativeBytes.at(mod.NativeBytes.make(64), 64);
  for (var i = 0; i < 64; i++) {
    bytes[i] = i;
  }
  return bytes;
}

final _white = ConstantTexture(
  'R8G8B8A8_UNORM',
  Uint8List.fromList([255, 255, 255, 255]),
);
final _bins = Uint8List(64);
final _kept = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]);

class BuiltInSample extends FrameLook {
  @override
  String get id => 'sample';
  @override
  FrameLookPasses open() => _BuiltIn();
}

class _BuiltIn extends FrameLookPasses {
  final _values = Float32List(4);
  late final _bytes = _values.buffer.asUint8List();
  TableSurfaces? _surfaces;
  String _scene = '';
  double _key = 0;
  int _agents = 0;

  @override
  void beforeFrame(String scene, CameraState camera, FrameSource source) {
    if (scene != _scene) {
      _surfaces = TableSurfaces(
        _table,
        light: (_) => _light(false),
        listed: (_) => _light(true),
        baked: (s) => s == 'adv_one' ? _baked : null,
        sky: (s, _) => s == 'adv_one' ? SkyPaint.of(_sky) : null,
        blockLights: 16,
        blockShadows: 3,
        reflections: 2,
      );
      _agents = source.agents.where((a) => a.visible).length;
    }
    _scene = scene;
    _key = camera.keys('Sample') == true ? 1 : 0;
  }

  @override
  SurfaceLook? get surfaces => _surfaces;
  @override
  LookGrade? get grade => _scene == 'adv_one' ? _grade : null;
  @override
  String? get entry => _scene == 'adv_one' ? 'adv_one/1' : null;

  @override
  void beforeOpaque(LookInputs f) {
    f
      ..volume('cells', 8, 4, 2, 'R32_UINT')
      ..dispatch(
        'cells',
        'Sample/cells.comp',
        const [1, 2, 3],
        storage: {'words': _words, 'cells': f.image('cells')},
      );
    _values[0] = f.light.sources[3];
    f.blockOf(BounceLight.role, _bytes);
  }

  @override
  void afterOpaque(LookInputs f) {
    final scene = f[FrameInput.sceneColour]!, list = f.light.list;
    _values
      ..[0] = f.view.position[0]
      ..[1] = f.light.keyColour[2] + f.light.fogDensity + _key + _agents
      ..[2] = f.exposureStops
      ..[3] = f.light.mask[1].toDouble();
    if (f.displayValues) {
      final to = f.takeLinear(f.target('linear', 1280, 720, 'R11G11B10_FLOAT'));
      f.draw(
        'linear',
        'Sample/linear.frag',
        target: to,
        textures: {'source': scene},
        blocks: {
          'Lamps': f.light.lamps!,
          'Maps': f.block('sun maps', Uint8List.sublistView(f.light.sunMaps!)),
        },
      );
    }
    f.dispatch(
      'wide',
      'Sample/wide.comp',
      const [4, 4, 1],
      blocks: {
        'Values': f.block('values', _bytes),
        'List': ?list,
        'Kept': _kept,
      },
      textures: {'depth': f[FrameInput.depth]!, 'white': _white},
      samplers: const {5: LookInputs.linear},
      storage: {'bright': f.image('bright')},
    );
    f.storage('bright', 640, 360, 'R16G16B16A16_FLOAT');
  }

  @override
  void beforePost(LookInputs f) {
    final to = f[FrameInput.sceneColour]! as TargetTexture;
    f
      ..warn('a line of the look')
      ..drawInstances(
        'rain',
        'Sample/rain.vert',
        'Sample/rain.frag',
        12,
        target: to,
        vertexBlocks: {'Values': f.block('rain', _bytes)},
        vertexTextures: {'depth': f[FrameInput.depth]!},
        textures: {'white': _white},
      )
      ..dispatch(
        'adapt',
        'Sample/adapt.comp',
        const [1, 1, 1],
        textures: {'last': f[FrameInput.exposure]!},
        storage: {'bins': f.buffer('bins', _bins), 'exposure': f.exposureImage},
      )
      ..draw(
        'glow',
        'Sample/glow.frag',
        target: f.target('glow', 320, 180, 'R11G11B10_FLOAT'),
        textures: {'source': to},
        add: true,
      );
  }

  @override
  void compose(LookInputs f, RenderPassPlan into) => f.draw(
    'compose',
    'Sample/compose.frag',
    into: into,
    blocks: {'Values': f.block('compose', _bytes)},
    textures: {
      'scene': f[FrameInput.sceneColour]!,
      'exposure': f[FrameInput.exposure]!,
    },
    over: true,
  );
}

class Sample extends mod.Look {
  final _values = Float32List(4);
  late final _bytes = _values.buffer.asUint8List();
  mod.LookSurfaces? _surfaces;
  String _scene = '';
  double _key = 0;
  int _agents = 0, _lights = 0;

  @override
  List<String> get cameraKeys => const ['Sample'];

  @override
  void optionsChanged(Map<String, String> options) =>
      _lights = int.parse(options['Sample - Lights']!);

  @override
  void beforeFrame(mod.LookShot shot, mod.SceneFrame frame) {
    if (shot.scene != _scene) {
      _surfaces =
          _surfaces?.renewed() ??
          mod.LookSurfaces(
            _table,
            blockLights: _lights,
            blockShadows: 3,
            reflections: 2,
          );
      _agents = frame.shownAgents().length;
    }
    _scene = shot.scene;
    _key = shot.keys[0];
  }

  @override
  mod.LookSurfaces? get surfaces => _surfaces;
  @override
  LookGrade? get grade => _scene == 'adv_one' ? _grade : null;
  @override
  String? get entry => _scene == 'adv_one' ? 'adv_one/1' : null;
  @override
  SurfaceLight lightOf(String scene, {required bool listing}) =>
      _light(listing);
  @override
  BakedSceneLight? bakedLightOf(String scene) =>
      scene == 'adv_one' ? _baked : null;
  @override
  SkyColours? skyOf(String scene, {required bool displayValues}) =>
      scene == 'adv_one' ? _sky : null;

  @override
  void beforeOpaque(mod.SceneFrame f) {
    if (f.reset) {
      final (:stem, :world) = f.meshes().single;
      if (stem != 'mesh_zombie' || world[0] != 2) throw StateError(stem);
      if (f.folder != '/scenes') throw StateError(f.folder);
      if (folders.data != '/data/mod') throw StateError(folders.data);
    }
    f
      ..volume('cells', 8, 4, 2, 'R32_UINT')
      ..dispatch(
        'cells',
        'Sample/cells.comp',
        const [1, 2, 3],
        storage: {'words': _words, 'cells': f.image('cells')},
      );
    _values[0] = f.light.sources[3];
    f.blockOf(BounceLight.role, _bytes);
  }

  @override
  void afterOpaque(mod.SceneFrame f) {
    final scene = f[FrameInput.sceneColour]!, list = f.light.list;
    _values
      ..[0] = f.view.position[0]
      ..[1] = f.light.keyColour[2] + f.light.fogDensity + _key + _agents
      ..[2] = f.exposureStops
      ..[3] = f.light.mask[1].toDouble();
    if (f.displayValues) {
      final to = f.takeLinear(f.target('linear', 1280, 720, 'R11G11B10_FLOAT'));
      f.draw(
        'linear',
        'Sample/linear.frag',
        target: to,
        textures: {'source': scene},
        blocks: {'Lamps': f.light.lamps!, 'Maps': f.light.sunMaps!},
      );
    }
    f.dispatch(
      'wide',
      'Sample/wide.comp',
      const [4, 4, 1],
      blocks: {
        'Values': f.block('values', _bytes),
        'List': ?list,
        'Kept': _kept,
      },
      textures: {'depth': f[FrameInput.depth]!, 'white': _white},
      samplers: const [5],
      storage: {'bright': f.image('bright')},
    );
    f.storage('bright', 640, 360, 'R16G16B16A16_FLOAT');
  }

  @override
  void beforePost(mod.SceneFrame f) {
    final to = f[FrameInput.sceneColour]! as TargetTexture;
    f
      ..warn('a line of the look')
      ..drawInstances(
        'rain',
        'Sample/rain.vert',
        'Sample/rain.frag',
        12,
        target: to,
        vertexBlocks: {'Values': f.block('rain', _bytes)},
        vertexTextures: {'depth': f[FrameInput.depth]!},
        textures: {'white': _white},
      )
      ..dispatch(
        'adapt',
        'Sample/adapt.comp',
        const [1, 1, 1],
        textures: {'last': f[FrameInput.exposure]!},
        storage: {'bins': f.buffer('bins', _bins), 'exposure': f.exposureImage},
      )
      ..draw(
        'glow',
        'Sample/glow.frag',
        target: f.target('glow', 320, 180, 'R11G11B10_FLOAT'),
        textures: {'source': to},
        add: true,
      );
  }

  @override
  void compose(mod.SceneFrame f) => f.draw(
    'compose',
    'Sample/compose.frag',
    intoScene: true,
    blocks: {'Values': f.block('compose', _bytes)},
    textures: {
      'scene': f[FrameInput.sceneColour]!,
      'exposure': f[FrameInput.exposure]!,
    },
    over: true,
  );
}

/// Throws in one frame after it gave new names their numbers.
class Stumbling extends Sample {
  int _frames = 0;
  @override
  void beforePost(mod.SceneFrame f) {
    if (_frames++ == 2) {
      f.draw(
        'new',
        'Sample/new.frag',
        target: f.target('new', 8, 8, 'R8_UNORM'),
        textures: {'new': _white, 'other': const TargetTexture('look.other')},
      );
      throw StateError('once');
    }
    super.beforePost(f);
    if (_frames > 5) {
      f.draw(
        'late',
        'Sample/late.frag',
        target: f.target('late', 8, 8, 'R8_UNORM'),
        textures: {'new': const TargetTexture('look.new')},
      );
    }
  }
}

/// Has another warning in each frame.
class Talking extends Sample {
  int _frames = 0;
  @override
  void beforePost(mod.SceneFrame f) {
    f
      ..warn('frame ${_frames++}')
      ..warn('always the same');
    super.beforePost(f);
  }
}

class Broken extends mod.Look {
  @override
  void beforePost(mod.SceneFrame frame) => throw StateError('a mistake');
  @override
  void compose(mod.SceneFrame frame) => throw StateError('another one');
}
