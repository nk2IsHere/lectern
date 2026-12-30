// The extension point of the frame's look. A build-time mod registers a
// FrameLook, which lights the surfaces of the shown 3D scene and draws the
// glow in place of the builder's own while the player's options select it.
// The scene's own grading follows. Without a selected look a plan holds the
// builder's own passes alone.
import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';

import '../post/look_grade.dart';
import 'builder/frame_context.dart';
import 'builder/post_draws.dart';
import 'frame_source.dart';
import 'look_light.dart';
import 'surface_look.dart';

/// A build-time mod's look.
abstract class FrameLook {
  /// The value of [FrameLooks.key] that selects the look.
  String get id;

  /// Opens the look for one builder.
  FrameLookPasses open();
}

/// A [FrameLook]'s passes in one builder. The builder calls the pass points
/// once for each frame that shows a 3D scene, in the order of the methods.
abstract class FrameLookPasses {
  /// The entry of the look's files whose values the last frame had, such as a
  /// shot or a case of its scene, or null for those of the scene itself.
  String? get entry => null;

  /// Takes the player's options [prefs] at the start and after each change.
  void optionsChanged(Map<String, Object?> prefs) {}

  /// Takes the shown scene without its `.scene`, the camera and the [source] of
  /// the frame that is built next, before the builder reads [surfaces]. A look
  /// whose values differ from shot to shot changes them here.
  void beforeFrame(String scene, CameraState camera, FrameSource source) {}

  /// The look's surfaces, which light the scene's materials in the place of
  /// the shipped light, or null to keep that. Another object takes the place
  /// of the values of every material.
  SurfaceLook? get surfaces => null;

  /// The look's grading of the shown scene, or null to keep the shipped one.
  /// The builder reads it after [compose]. Another object takes the place of
  /// the values.
  LookGrade? get grade => null;

  /// Prepares for a scene that opens later, whose first frame has the inputs
  /// [f] without a camera's light. The passes that it adds are never drawn. The
  /// runner makes their programs ready.
  void beforeScene(LookInputs f) {}

  /// Adds the passes before the scene's surfaces draw, such as the updates of
  /// the probes that light them (SurfaceLight.bounce). The frame has the
  /// camera, the light and the shadow maps by then and no colour yet. A frame
  /// of display values has the camera alone and calls it just before
  /// [beforePost].
  void beforeOpaque(LookInputs f) {}

  /// Adds the passes over the opaque surfaces, before the blended ones and
  /// the particles draw. A look whose surfaces have air
  /// (SurfaceLight.airEnd) fills the volume [LookInputs.air] here. A frame of
  /// display values has this point after its last draw, in a scene that the look
  /// lights anew or whose sky has a haze. The look then turns the scene into
  /// linear light ([LookInputs.takeLinear]).
  void afterOpaque(LookInputs f) {}

  /// Adds the passes that read the lit scene, such as the ones of a bloom.
  /// The builder leaves its own glow out.
  void beforePost(LookInputs f) {}

  /// Adds the draw that writes the scene's colour with the look to the pass
  /// [into], from [FrameInput.sceneColour]. The depth of field and the
  /// scene's own grading read the result.
  void compose(LookInputs f, RenderPassPlan into);
}

/// The looks registered in this isolate. Each isolate that builds plans
/// registers its own.
abstract final class FrameLooks {
  /// The player's option that selects a look by its [FrameLook.id]. Without
  /// it the builder draws the shipped look.
  static const key = 'Render - Look';

  /// The option that the player sets to `1` on a GPU whose compute programs
  /// cannot write [LookInputs.volume] in half floats.
  static const noVolumesKey = 'Render - No Volumes';

  /// The number of changes of a look's own files while the game runs. A new
  /// number makes the look read them again.
  static const valuesKey = 'Render - Look Values';

  static final _all = <String, FrameLook>{};

  /// Registers [look] in this isolate.
  static void register(FrameLook look) => _all[look.id] = look;

  /// Removes every look, for a test that runs without them.
  static void clear() => _all.clear();

  // alloc-cold: a change of the player's options.
  /// Returns the slot of the look that [prefs] select, or null for the
  /// shipped look. [had] is the builder's slot so far. It stays while [prefs]
  /// select the same look and receives them.
  static LookSlot? slotOf(Map<String, Object?> prefs, LookSlot? had) {
    final look = _all[prefs[key]];
    if (look == null) return null;
    final slot = identical(had?.look, look) ? had! : LookSlot(look);
    slot.passes.optionsChanged(prefs);
    return slot;
  }
}

/// The look of one builder with the inputs of its frames.
final class LookSlot {
  LookSlot(this.look) : passes = look.open();
  final FrameLook look;
  final FrameLookPasses passes;
  final inputs = LookInputs();
}

/// A mesh of the shown scene, the file `meshes/<stem>.glb` at the matrix
/// [world] of 16 floats by columns.
typedef LookMesh = ({String stem, Float32List world});

/// The parts of a frame that a look reads, by their role.
enum FrameInput {
  /// The scene's colour as the main pass leaves it.
  sceneColour,

  /// The scene's depth, 1 at the near plane and 0 at the far one. In a frame
  /// whose [LookInputs.displayOutput] is true it is 0 at the near plane.
  depth,

  /// The distance along the view of the opaque surfaces.
  linearDepth,

  /// The strength of the glow of each pixel's surface in x, 0 without glow.
  glowMask,

  /// The glow of the blended surfaces over [glowMask], where the builder
  /// draws them apart from it.
  glowOver,

  /// One texel of the format R32_FLOAT that a look writes its exposure into
  /// and that holds the last frame's until then ([LookInputs.reset]).
  exposure,

  /// The moment shadow maps of the key light and of the local lights, an
  /// array with 5 mips.
  shadowMaps,

  /// The key light's cascades, a texel buffer with a row of the view depths
  /// at which each cascade ends as shares of the far plane, then 13 rows per
  /// cascade. The rows 4 to 6 after 13 times the cascade give the place in
  /// its shadow map and the depth of a point.
  shadowCascades,

  /// The light of the key light that glass lets through, a texture with a
  /// square per cascade from left to right. It has the glass nearest to the
  /// light, whose depth is in w. A point behind that depth takes the colour
  /// as a factor of the key light. Only a frame with such glass has it. In a
  /// scene that the look lights anew it is one square beside [sunNear].
  glassShadow,

  /// The bits of the local lights of [LookLight.list] that reach each tile
  /// of 32 pixels and each of 16 slices, a 3D texture of 128 bits.
  lightGrid,

  /// The factor and the offset that turn the log2 of a view depth as a share
  /// of the far plane into a slice of [lightGrid], a texel buffer.
  lightGridSlices,

  /// The depth of what the sun meets first in a map around the camera and in
  /// one over the set, for a scene that the look lights anew
  /// ([LookLight.sunMaps]). The near one is an array with a layer for what
  /// stands still and one for what moves.
  sunNear,
  sunFar,

  /// The depth around each glowing block with a shadow in such a scene, six
  /// layers a block ([LookLight.lamps]).
  lampShadows,
}

/// The inputs of one frame for a look and the calls that add its passes. The
/// builder fills the object anew for each frame.
final class LookInputs {
  /// The size of the scene's colour in pixels.
  int width = 0, height = 0;

  /// The shown scene's file without its extension, such as
  /// `adv_forestTreehouse`.
  String scene = '';

  /// The frame's game time step in seconds.
  double step = 0;

  /// The camera's own exposure in stops, which [FrameInput.sceneColour]
  /// holds already.
  double exposureStops = 0;

  /// The stops by which the scene's grading brightens a middle grey.
  double gradingStops = 0;

  /// True for a scene colour in display values, false for linear light.
  bool displayValues = false;

  /// True for a scene whose colour with the look is in display values
  /// ([FrameLookPasses.compose]).
  bool displayOutput = false;

  /// True where the display shows more than white ([RenderPrefs.extendedRange]).
  bool extendedRange = false;

  /// True for the first frame of a camera or a scene and for a frame after a
  /// gap. The texels that a look keeps from the frames before do not belong
  /// to this frame then.
  bool reset = true;

  /// True for a listing of a scene's passes, which are never drawn
  /// ([FrameLookPasses.beforeScene]). A look keeps no state from it.
  bool listing = false;

  /// The camera and the light of the scene. A frame of display values has
  /// neither.
  final view = LookCamera();
  final light = LookLight();

  /// Puts [colour] in the place of the scene's display values. It holds the
  /// scene in linear light once the look has drawn it. Returns [colour].
  TargetTexture takeLinear(TargetTexture colour) {
    displayValues = false;
    // The camera's exposure is a factor of the display values.
    exposureStops *= 2.2;
    this[FrameInput.sceneColour] = colour;
    return colour;
  }

  late FrameContext _context;
  final _textures = List<TextureRef?>.filled(FrameInput.values.length, null);
  String? _sceneFile;
  final _cut = CameraCut();
  int _last = -2;

  /// Returns the texture of [role], or null for a role that this frame does
  /// not have.
  TextureRef? operator [](FrameInput role) {
    if (role == FrameInput.exposure) _context.target(_exposure, _exposureSpec);
    return _textures[role.index];
  }

  void operator []=(FrameInput role, TextureRef? texture) =>
      _textures[role.index] = texture;

  /// The storage image of [FrameInput.exposure].
  ImageRef get exposureImage {
    _context.target(_exposure, _exposureSpec);
    return PostDraws.image(_exposure);
  }

  static const _exposure = 'look.exposure';
  static const _exposureSpec = TargetSpec(1, 1, 'R32_FLOAT', storage: true);

  /// The folder of the shown game data, for a look that builds data of its own
  /// from the scene's meshes.
  String folder = '';

  /// The frame's source, which the builder sets for [meshes].
  FrameSource? source;

  /// False for a listing of a scene whose agents have no places yet.
  bool get placed => switch (source) {
    final SceneFileSource s => s.placed,
    _ => true,
  };

  // alloc-cold: once per scene.
  /// Returns the meshes that the scene draws in this frame without a skeleton
  /// of their own.
  List<LookMesh> meshes() => [
    for (final a in source?.agents ?? const <SceneAgent>[])
      if (a.visible && a.bones == null)
        for (final stem in a.meshes)
          (stem: stem, world: Float32List.fromList(a.world)),
  ];

  /// Starts the frame [frame] of the builder on [context] with the scene
  /// file [scene] from [camera]. The caller then sets the roles and the
  /// values that it has.
  void begin(
    FrameContext context, {
    required int frame,
    required String? scene,
    required CameraState camera,
    required double step,
  }) {
    _context = context;
    width = context.width;
    height = context.height;
    this.step = step;
    exposureStops = switch (camera.keys('Exposure')) {
      final num e => e.toDouble(),
      _ => 0,
    };
    // Each test runs in every frame, since it also keeps this frame's values.
    final cut = _cut.next(camera);
    final other = !identical(scene, _sceneFile) && scene != _sceneFile;
    if (other || this.scene.isEmpty) _nameScene(scene);
    reset = cut || other || frame != _last + 1;
    gradingStops = 0;
    _last = frame;
    _textures.fillRange(0, _textures.length, null);
    _textures[FrameInput.exposure.index] = PostDraws.tex(_exposure);
    light.clear();
  }

  // alloc-cold: a change of the shown scene.
  void _nameScene(String? file) {
    _sceneFile = file;
    scene = nameOf(file);
  }

  // alloc-cold: a change of the shown scene.
  /// Returns the scene file [file] without its extension.
  static String nameOf(String? file) {
    final f = file ?? '';
    return f.endsWith('.scene') ? f.substring(0, f.length - 6) : f;
  }

  /// Adds [line] to the frame's warnings, which the player logs once.
  void warn(String line) => _context.warnings.add(line);

  /// Declares the look's target [name] of [width] by [height] pixels and
  /// returns it as a texture.
  TargetTexture target(String name, int width, int height, String format) {
    final spec = _specs[name];
    final own =
        spec != null &&
            spec.width == width &&
            spec.height == height &&
            spec.format == format
        ? spec
        // alloc: once per target and size
        : _specs[name] = TargetSpec(width, height, format);
    return PostDraws.tex(_context.target(_name(name), own));
  }

  final _specs = <String, TargetSpec>{};

  /// The name of the [volume] that holds the air before the blended surfaces
  /// and the particles. Slice k of n ends at the view depth
  /// 0.5 * (2 * SurfaceLight.airEnd) ^ ((k + 1) / n). It holds the light that
  /// the air in front of that depth scatters towards the camera and in alpha
  /// the share of the scene behind it that shows.
  static const air = 'air';

  /// Declares the look's 3D texture [name], which compute stages write
  /// through [image], and returns it. It keeps its texels from frame to
  /// frame.
  TargetTexture volume(
    String name,
    int width,
    int height,
    int depth,
    String format,
  ) {
    final had = _specs[name];
    final own =
        had != null &&
            had.width == width &&
            had.height == height &&
            had.layers == depth &&
            had.format == format
        ? had
        // alloc: once per texture and size
        : _specs[name] = TargetSpec(
            width,
            height,
            format,
            layers: depth,
            storage: true,
            volume: true,
          );
    return PostDraws.tex(_context.target(_name(name), own));
  }

  /// Declares the look's texture [name], which compute stages write through
  /// [image], and returns it. It keeps its texels from frame to frame.
  TargetTexture storage(String name, int width, int height, String format) {
    final had = _specs[name];
    final own =
        had != null &&
            had.width == width &&
            had.height == height &&
            had.format == format
        ? had
        // alloc: once per texture and size
        : _specs[name] = TargetSpec(width, height, format, storage: true);
    return PostDraws.tex(_context.target(_name(name), own));
  }

  /// The storage image of the look's texture [name].
  ImageRef image(String name) => PostDraws.image(_name(name));

  // One string per name, as a target's name is a key of the plan.
  // alloc: once per name
  String _name(String name) => _names[name] ??= 'look.$name';
  final _names = <String, String>{};

  /// Declares the look's buffer [name], which holds [initial] at the start
  /// of each frame.
  BufferRef buffer(String name, Uint8List initial) {
    final n = _context.buffer(_name(name), initial.length, initial: initial);
    // alloc: once per buffer
    return _buffers[n] ??= BufferRef(n);
  }

  final _buffers = <String, BufferRef>{};

  /// Gives the uniform block [name] the bytes [scratch] in this frame and
  /// returns the block for the draws. The caller may fill [scratch] again at
  /// once.
  Uint8List block(String name, Uint8List scratch) {
    // alloc: once per block
    return blockOf(_roles[name] ??= FrameRole('look $name'), scratch);
  }

  /// Gives [role] the bytes [scratch] in this frame, as [block] does.
  Uint8List blockOf(FrameRole role, Uint8List scratch) {
    final bytes =
        _context.slots?.roleCopy(role, scratch) ??
        // alloc: a listing's frame, which has no slots
        Uint8List.fromList(scratch);
    return _context.role(role, bytes);
  }

  final _roles = <String, FrameRole>{};

  /// Adds a full-screen draw of the pixel stage [pixel] in a pass of its own
  /// over the look's target [target], or to the pass [into]. The stage takes
  /// the texture coordinates as a vec4 at location 0 and samples the i-th
  /// texture of [textures] with the sampler `s<i>`, filtered and clamped.
  /// With [add] it adds to the texels that the target holds. With [over] it
  /// adds to them after it scales them by the stage's alpha.
  void draw(
    String name,
    String pixel, {
    TargetTexture? target,
    RenderPassPlan? into,
    Map<String, Uint8List> blocks = const {},
    required Map<String, TextureRef> textures,
    bool add = false,
    bool over = false,
  }) {
    _context.screenOf(
      _name(name),
      'post/screen.vert',
      pixel,
      colors: target == null
          ? const []
          : _attachment(target.target, add || over),
      into: into,
      blocks: blocks,
      textures: textures,
      samplers: _samplersOf(textures.length),
      state: over
          ? _overState
          : add
          ? _addState
          : screenState,
    );
  }

  /// Adds a pass that draws [count] instances of a strip of four vertices over
  /// [target], which keeps its texels. The stage [vertex] makes the vertices
  /// from `gl_VertexIndex` and `gl_InstanceIndex`. The pass has no depth
  /// attachment, thus the stage [pixel] compares the depth itself. The colour
  /// is premultiplied by its alpha. With [add] it adds to the texels. The
  /// blocks are results of [block]. The textures are sampled as in [draw].
  void drawInstances(
    String name,
    String vertex,
    String pixel,
    int count, {
    required TargetTexture target,
    Map<String, Uint8List> vertexBlocks = const {},
    Map<String, TextureRef> vertexTextures = const {},
    Map<String, Uint8List> blocks = const {},
    Map<String, TextureRef> textures = const {},
    bool add = false,
  }) {
    final spec = _context.targets[target.target];
    final w = spec?.width ?? width, h = spec?.height ?? height;
    final had = _instances[name];
    final draw =
        had != null &&
            had.count == count &&
            had.vertex == vertex &&
            had.pixel == pixel &&
            had.width == w &&
            had.height == h &&
            had.add == add &&
            had.vertexBlocks.same(vertexBlocks) &&
            had.vertexTextures.same(vertexTextures) &&
            had.blocks.same(blocks) &&
            had.textures.same(textures)
        ? had
        // alloc: once per draw and change of what it binds
        : _instances[name] = _Instances(
            _name(name),
            vertex,
            pixel,
            count,
            w,
            h,
            add,
            // alloc: as above
            _Refs(vertexBlocks),
            // alloc: as above
            _Refs(vertexTextures),
            // alloc: as above
            _Refs(blocks),
            // alloc: as above
            _Refs(textures),
          );
    _context
        .renderPass(_name(name), _attachment(target.target, true))
        .draws
        .add(draw.plan);
  }

  final _instances = <String, _Instances>{};

  List<Attachment> _attachment(String target, bool keep) =>
      // alloc: once per target
      (keep ? _kept : _cleared)[target] ??= [
        // alloc: as above
        keep ? Attachment(target) : PostDraws.cleared(target),
      ];
  final _kept = <String, List<Attachment>>{};
  final _cleared = <String, List<Attachment>>{};

  static Map<int, SamplerState> _samplersOf(int n) =>
      // alloc: once per count of textures
      _samplers[n] ??= {for (var i = 0; i < n; i++) i: linearClamp};
  static final _samplers = <int, Map<int, SamplerState>>{};

  /// A filtered and clamped sampler for [dispatch].
  static const linear = linearClamp;

  /// Adds a dispatch of the compute stage [compute] over [groups]. Without
  /// [samplers] the stage samples as in [draw].
  void dispatch(
    String name,
    String compute,
    List<int> groups, {
    Map<String, Uint8List> blocks = const {},
    Map<String, TextureRef> textures = const {},
    Map<int, SamplerState>? samplers,
    Map<String, StorageRef> storage = const {},
  }) => _context.dispatchFromOf(
    _name(name),
    compute,
    groups,
    blocks: blocks,
    textures: textures,
    samplers:
        samplers ??
        (textures.isEmpty ? const {} : _samplersOf(textures.length)),
    storage: storage,
  );

  static const _addState = DrawState(
    cull: 'none',
    depthTest: false,
    depthWrite: false,
    depthFunc: 'always',
    topology: 'triangleStrip',
    blends: [
      Blend(
        enabled: true,
        color: ['one', 'one', 'add'],
        alpha: ['one', 'one', 'add'],
      ),
    ],
  );

  static const _coverState = DrawState(
    cull: 'none',
    depthTest: false,
    depthWrite: false,
    depthFunc: 'always',
    topology: 'triangleStrip',
    blends: [
      Blend(
        enabled: true,
        color: ['one', 'invSrcAlpha', 'add'],
        alpha: ['zero', 'one', 'add'],
      ),
    ],
  );

  static const _overState = DrawState(
    cull: 'none',
    depthTest: false,
    depthWrite: false,
    depthFunc: 'always',
    topology: 'triangleStrip',
    blends: [
      Blend(
        enabled: true,
        color: ['one', 'srcAlpha', 'add'],
        alpha: ['zero', 'one', 'add'],
      ),
    ],
  );
}

/// The entries of a map as a draw was made with them.
final class _Refs<T extends Object> {
  // alloc-cold: a draw made anew.
  _Refs(Map<String, T> of) : _names = [...of.keys], _refs = [...of.values];
  final List<String> _names;
  final List<T> _refs;

  bool same(Map<String, T> now) {
    if (now.length != _names.length) return false;
    for (var i = 0; i < _names.length; i++) {
      if (!identical(now[_names[i]], _refs[i])) return false;
    }
    return true;
  }

  Map<String, T> get map => Map.fromIterables(_names, _refs);
}

/// A draw of [LookInputs.drawInstances], kept while it stays the same.
final class _Instances {
  _Instances(
    this.label,
    this.vertex,
    this.pixel,
    this.count,
    this.width,
    this.height,
    this.add,
    this.vertexBlocks,
    this.vertexTextures,
    this.blocks,
    this.textures,
  );
  final String label, vertex, pixel;
  final int count, width, height;
  final bool add;
  final _Refs<Uint8List> vertexBlocks, blocks;
  final _Refs<TextureRef> vertexTextures, textures;

  late final DrawPlan plan = DrawPlan(
    label: label,
    vertex: vertex,
    pixel: pixel,
    geometry: ScreenGeometry(4, instances: count),
    state: add ? LookInputs._addState : LookInputs._coverState,
    viewport: [0, 0, width.toDouble(), height.toDouble(), 0, 1],
    vertexResources: _stage(vertexBlocks, vertexTextures),
    pixelResources: _stage(blocks, textures),
  );

  static StageResources _stage(
    _Refs<Uint8List> blocks,
    _Refs<TextureRef> textures,
  ) => StageResources(
    blocks: blocks.map,
    textures: textures.map,
    samplers: LookInputs._samplersOf(textures._names.length),
  );
}

/// Finds the cuts of the shown camera from frame to frame. A cut is a change
/// of the camera's agent, a move of more than [farthest] or a turn of more
/// than 60 degrees within one frame.
final class CameraCut {
  static const farthest = 4.0;
  static const _leastDot = 0.5;

  String? _agent;

  /// The place of the last camera and the direction in which it looks.
  // alloc: once per view
  final place = Float64List(6);
  String? get agent => _agent;

  /// Returns true when the view of [camera] does not continue the one of the
  /// last call.
  bool next(CameraState camera) {
    final p = camera.position, r = camera.rotation;
    final x = r[0], y = r[1], z = r[2], w = r[3];
    // The forward axis, the rotation of (0, 0, 1).
    final fx = 2 * (x * z + w * y);
    final fy = 2 * (y * z - w * x);
    final fz = 1 - 2 * (x * x + y * y);
    return nextAt(camera.agent, p[0], p[1], p[2], fx, fy, fz);
  }

  /// The same for a camera [agent] at `x y z` that looks along `fx fy fz`.
  bool nextAt(
    String agent,
    double x,
    double y,
    double z,
    double fx,
    double fy,
    double fz,
  ) {
    final was = place;
    final dx = x - was[0], dy = y - was[1], dz = z - was[2];
    final cut =
        agent != _agent ||
        dx * dx + dy * dy + dz * dz > farthest * farthest ||
        fx * was[3] + fy * was[4] + fz * was[5] < _leastDot;
    _agent = agent;
    was
      ..[0] = x
      ..[1] = y
      ..[2] = z
      ..[3] = fx
      ..[4] = fy
      ..[5] = fz;
    return cut;
  }
}
