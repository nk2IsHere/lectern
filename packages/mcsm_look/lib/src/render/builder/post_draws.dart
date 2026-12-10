import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_kept/prismarine_kept.dart';

import '../constant_block.dart';
import '../materials/program_samplers.dart';
import '../shader_index.dart';
import '../tables/exe_tables.g.dart' show parameterIds;
import '../texture_file.dart';
import 'effect_passes.dart';
import 'effect_programs.dart';
import 'frame_context.dart';

double _f(double x) => ucrt.r32(x);

/// The texture parameters' first id: a program's sampler record names its
/// texture by index among them (parameter 44 is Sampler_sDiffuseMap)
/// [LOCAL fx_params_s2.g.dart] [ORACLE2 A2 capture: records 16, 26–31, 67
/// name sAlphaMeshLinearDepth, the depth-of-field targets, sPostInput0].
const _firstTextureParameter = 44;

/// The sampler-state bit for filtering (the d3dtx "samplerState" 256 of a
/// linear texture) [LOCAL smaa_area_lookup.json] [ORACLE2 A2 capture].
const _filtered = 0x100;

/// The samplers the post passes bind are clamped with the full mip range
/// the exe gives every sampler (0 to 15.996).
SamplerState _sampler(bool linear, {List<String>? address}) {
  // One object per distinct state (perf: a state and its address list per
  // post texture a frame; the runner keys its engine samplers by object).
  var key = linear ? 1 : 0;
  if (address != null) {
    for (var i = 0; i < 3; i++) {
      final a = address[i];
      if (a == 'clamp') {
        key |= 2 << i;
      } else if (a != 'wrap') {
        return _newSampler(linear, address);
      }
    }
  } else {
    key |= 14;
  }
  return _samplerStates[key] ??= _newSampler(
    linear,
    address ?? const ['clamp', 'clamp', 'clamp'],
  );
}

SamplerState _newSampler(bool linear, List<String> address) => SamplerState(
  minLinear: linear,
  magLinear: linear,
  mipLinear: linear,
  address: [...address],
  maxLod: 15.99609375,
);

final _samplerStates = <int, SamplerState>{};

/// Render targets sample filtered unless their format is a 32-bit float or
/// depth one, which the exe creates unfiltered [ORACLE2 A2 capture: every
/// R32_FLOAT and depth input samples point, every other target linear].
bool _targetFiltered(String format) =>
    !(format == 'R32_FLOAT' || format.startsWith('D'));

/// Builds the post and compute draws of S2's frame: each binds the blocks
/// its shaders declare out of those offered, and each texture's sampler
/// comes from the texture (a target's format, a slice texture's sampler
/// state, the engine's default textures' wrap) with the program's sampler
/// records overriding the filter (formats/s2/frame.md "Post samplers").
class PostDraws {
  PostDraws(this.frame);
  final BuildFrame frame;

  FrameContext get context => frame.context;
  ShaderIndex get index => frame.index;

  static final _fileStates = <String, Map<String, Object?>>{};

  /// The program [effect] with [features], or null (with a warning) when
  /// the slice lacks it.
  Program? program(String effect, [Iterable<String> features = const []]) =>
      context.programOrNull(effect, features);

  /// BufferCamera filled for a [w]×[h] target: the 3D view's block with the
  /// four members the post and compute passes change (formats/s2/frame.md
  /// "Frame constant buffers").
  Uint8List camera(int w, int h) {
    final key = w << 16 | h;
    return frame.camerasBySize[key] ??
        (frame.camerasBySize[key] = _camera(w, h));
  }

  // Filled in scratch and kept per size by value (perf: a block and its
  // views per size a frame, mostly the same bytes as the last frame's).
  Uint8List _camera(int w, int h) {
    final members = index.members[0]!;
    final b = ConstantBlock.scratch(members);
    b.bytes.setAll(0, frame.camera);
    final s = b.scalars;
    final tanH = s[members['sTanCameraHFOV']!.offset];
    final far = s[members['sCameraFar']!.offset];
    final iw = _f(1 / w), ih = _f(1 / h);
    b.put4('sBackbufferParams', iw, ih, iw, -ih);
    b.put2(
      'sRelativePresentationScale',
      _f(w * _f(1 / 1280)),
      _f(h * _f(1 / 720)),
    );
    b.putBits4('sViewportInt', w, h, 0, 0);
    b.put('sSharpDetailFilter', _f(_f(_f(200 * tanH) * iw) * far));
    final key = w << 16 | h;
    // In a ring per view and size with the frame's slots (BlockRing: the
    // camera moves most frames, and its blocks were new each time).
    if (context.slots case final slots?) {
      final ring = (_cameraRings[frame.source] ??= {})[key] ??= BlockRing();
      if (ring.give(b.bytes, slots.frame, overwrite: false) case final bytes?) {
        if (ring.turned == slots.frame) {
          slots.markRewritten(bytes);
        } else {
          slots.markSteady(bytes);
        }
        return bytes;
      }
    }
    final kept = _keptCameras[members] ??= {};
    final had = kept[key];
    if (had != null && had.sameAs(b)) return had.bytes;
    final made = ConstantBlock(members);
    made.scalars.setAll(0, b.scalars);
    kept[key] = made;
    return made.bytes;
  }

  static final _keptCameras = Expando<Map<int, ConstantBlock>>('post cameras');
  static final _cameraRings = Expando<Map<int, BlockRing>>('post camera rings');

  Map<String, Uint8List> _blocksInto(
    String id,
    Map<String, Uint8List> offered,
    Map<String, Uint8List> out,
  ) {
    final blocks = index.shaders[id]!.blocks;
    for (var i = 0; i < blocks.length; i++) {
      final name = blocks[i].name;
      if (offered[name] case final b?) out[name] = b;
    }
    return out;
  }

  /// The sampler register each texture of shader [id] samples with.
  /// Made once per shader (perf: a map from the shader's JSON per draw a
  /// frame).
  Map<String, int> _samplerSlots(String id) {
    final byId = _slotsByIndex[index] ??= {};
    return byId[id] ?? (byId[id] = _newSamplerSlots(id));
  }

  Map<String, int> _newSamplerSlots(String id) => {
    for (final b
        in (index.shaders[id]!.json['bindings'] as List? ?? const [])
            .cast<Map>())
      if (b['sampler'] case final int s) b['name'] as String: s,
  };

  /// Shader [id]'s texture names, made once per shader.
  Set<String> _declared(String id) {
    final byId = _declaredByIndex[index] ??= {};
    return byId[id] ??
        (byId[id] = {for (final t in index.shaders[id]!.textures) t.name});
  }

  /// The sampler [prog]'s pixel stage takes for its texture [name] bound
  /// to [t], as [draw] picks it (the target's format, the program's sampler
  /// records): for a program of our own drawn in [prog]'s place.
  SamplerState samplerFor(Program prog, String name, TextureRef t) =>
      _stateFor(t, prog.samplers, _parameterOf(prog.passes[0].pixel!, name));

  /// The sampler that a program of our own takes for its texture [name]
  /// bound to [t] in place of Minecraft2.exe's effect [exe] with
  /// [features], as [draw] picks it under that effect's sampler records.
  SamplerState samplerOfExe(
    String exe,
    List<String> features,
    String name,
    TextureRef t,
  ) => _stateFor(t, programSamplers(exe, features), parameterIds[name]);

  /// Returns the sampler that a program of our own takes for [t], by the
  /// target's format or the slice texture's sampler state, as [draw] picks
  /// it for a program without sampler records.
  SamplerState samplerOf(TextureRef t) => _stateFor(t, null, null);

  int? _parameterOf(String id, String texture) {
    for (final t in index.shaders[id]!.textures) {
      if (t.name == texture) return t.parameter;
    }
    return null;
  }

  SamplerState _stateFor(
    TextureRef t,
    List<List<int>>? records,
    int? parameter,
  ) {
    var linear = true;
    List<String>? address;
    switch (t) {
      case TargetTexture(:final target):
        linear = _targetFiltered(context.targets[target]!.format);
      case FileTexture(:final stem):
        final j = _fileStates[stem] ??= _fileState(stem);
        linear = j['filter'] != 'nearest';
        address = [
          j['wrapU'] == 'clamp' ? 'clamp' : 'wrap',
          j['wrapV'] == 'clamp' ? 'clamp' : 'wrap',
          'clamp',
        ];
      case ConstantTexture():
        // The engine's default textures wrap [ORACLE2 A2 capture: the
        // depth of field's sAlphaMeshLinearDepth samples wrap, wrap, clamp].
        address = const ['wrap', 'wrap', 'clamp'];
      default:
    }
    if (records != null && parameter != null) {
      for (final r in records) {
        if (r.length < 3) continue;
        if (r[0] + _firstTextureParameter != parameter) continue;
        if (r[2] & _filtered != 0) linear = r[1] & _filtered != 0;
      }
    }
    return _sampler(linear, address: address);
  }

  Map<String, Object?> _fileState(String stem) {
    final root = File(index.dir).parent.path;
    return sliceTextureInfo(root, stem) ?? const {};
  }

  Map<int, SamplerState> _samplers(
    String id,
    Program prog,
    Map<String, TextureRef> textures,
  ) {
    final slots = _samplerSlots(id);
    final out = _samplerScratch..clear();
    for (final name in textures.keys) {
      if (slots[name] case final int s) {
        out[s] = _stateFor(
          textures[name]!,
          prog.samplers,
          _parameterOf(id, name),
        );
      }
    }
    return out;
  }

  // [draw]'s maps, refilled per call (static: one builder runs at a time
  // and a draw doesn't nest): the screen's keep reads them and copies what
  // it keeps (perf: four maps a draw a frame).
  static final _bound = KeptMap<String, TextureRef>();
  static final _vsScratch = KeptMap<String, Uint8List>(),
      _psScratch = KeptMap<String, Uint8List>();
  static final _samplerScratch = KeptMap<int, SamplerState>();

  /// A full-screen draw of [prog]'s pass [pass] over [colors] (or into
  /// [into]), binding the [blocks] and [textures] its shaders declare (a
  /// variant without depth of field declares fewer), with their samplers.
  DrawPlan? draw(
    String name,
    Program? prog, {
    List<Attachment> colors = const [],
    Attachment? depth,
    RenderPassPlan? into,
    Map<String, Uint8List> blocks = const {},
    Map<String, TextureRef> textures = const {},
    List<double>? viewport,
    int stencilRef = 0,
    int pass = 0,
  }) {
    if (prog == null) return null;
    final vs = prog.passes[pass].vertex!, ps = prog.passes[pass].pixel;
    final declared = ps == null ? const <String>{} : _declared(ps);
    final bound = _bound..clear();
    // By forEach through a static function (perf: a keys view and its
    // iterator per draw).
    _declaredNow = declared;
    _boundNow = bound;
    textures.forEach(_bindDeclared);
    _declaredNow = null;
    _boundNow = null;
    final targets = (into?.colors ?? colors).length;
    return context.screen(
      name,
      prog,
      state: targets <= 1
          ? screenState
          : _screenStates[targets] ??= _screenState(targets),
      colors: colors,
      depth: depth,
      into: into,
      vsBlocks: _blocksInto(vs, blocks, _vsScratch..clear()),
      blocks: ps == null
          ? const {}
          : _blocksInto(ps, blocks, _psScratch..clear()),
      textures: bound,
      samplers: ps == null ? const {} : _samplers(ps, prog, bound),
      viewport: viewport,
      stencilRef: stencilRef,
      pass: pass,
    );
  }

  /// A full-screen draw of the app's effect [program] over [colors] (or
  /// into [into]), with [blocks] for both stages and [textures] by name.
  /// The i-th texture of [textures] samples with the effect's sampler
  /// `s<i>`, whose state is the one [draw] picks for it under the sampler
  /// records of Minecraft2.exe's effect [exe] with [features].
  DrawPlan effect(
    String name,
    EffectProgram program,
    String exe, {
    List<String> features = const [],
    List<Attachment> colors = const [],
    Attachment? depth,
    RenderPassPlan? into,
    Map<String, Uint8List> blocks = const {},
    Map<String, TextureRef> textures = const {},
    List<double>? viewport,
    int stencilRef = 0,
  }) {
    final samplers = _samplerScratch..clear();
    // By forEach through a static function (perf: an entries iterator per
    // draw).
    _drawsNow = this;
    _recordsNow = programSamplers(exe, features);
    _slotNow = 0;
    textures.forEach(_effectSampler);
    _drawsNow = null;
    final targets = (into?.colors ?? colors).length;
    return context.screenOf(
      name,
      program.vertex,
      program.pixel,
      constants: program.constants,
      colors: colors,
      depth: depth,
      into: into,
      vsBlocks: blocks,
      blocks: blocks,
      textures: textures,
      samplers: samplers,
      viewport: viewport,
      state: targets <= 1
          ? screenState
          : _screenStates[targets] ??= _screenState(targets),
      stencilRef: stencilRef,
    );
  }

  static PostDraws? _drawsNow;
  static List<List<int>> _recordsNow = const [];
  static int _slotNow = 0;

  static void _effectSampler(String name, TextureRef t) {
    _samplerScratch[_slotNow++] = _drawsNow!._stateFor(
      t,
      _recordsNow,
      parameterIds[name],
    );
  }

  static Set<String>? _declaredNow;
  static Map<String, TextureRef>? _boundNow;

  static void _bindDeclared(String key, TextureRef t) {
    if (_declaredNow!.contains(key)) _boundNow![key] = t;
  }

  /// [_screenState] by target count, made once.
  static final _screenStates = <int, DrawState>{};

  /// The post state with blending off on each of [n] colour targets.
  static DrawState _screenState(int n) => DrawState(
    cull: screenState.cull,
    depthTest: false,
    depthWrite: false,
    depthFunc: screenState.depthFunc,
    topology: screenState.topology,
    blends: List.filled(n, screenState.blends.first),
  );

  /// A compute dispatch of [prog] binding the [blocks] it declares.
  void dispatch(
    String name,
    Program? prog,
    List<int> groups, {
    Map<String, Uint8List> blocks = const {},
    Map<String, TextureRef> textures = const {},
    Map<String, StorageRef> storage = const {},
  }) {
    if (prog == null) return;
    // The shader's blocks in scratch: read, not kept (dispatchFrom).
    context.dispatchFrom(
      name,
      prog,
      groups,
      blocks: _blocksInto(prog.passes[0].compute!, blocks, _offered..clear()),
      textures: textures,
      storage: storage,
    );
  }

  /// A compute dispatch of the app's kernel [compute], a stage id such as
  /// `compute/light_clustering.comp`, binding the blocks of [blocks] that
  /// [uses] lists and [textures] and [storage] as given.
  void dispatchEffect(
    String name,
    String compute,
    List<int> groups, {
    List<String> uses = const [],
    Map<String, Uint8List> blocks = const {},
    Map<String, TextureRef> textures = const {},
    Map<String, StorageRef> storage = const {},
  }) {
    // The blocks in scratch: read, not kept (dispatchFromOf).
    final offered = _offered..clear();
    for (var i = 0; i < uses.length; i++) {
      if (blocks[uses[i]] case final b?) offered[uses[i]] = b;
    }
    context.dispatchFromOf(
      name,
      compute,
      groups,
      blocks: offered,
      textures: textures,
      storage: storage,
    );
  }

  static final _offered = KeptMap<String, Uint8List>();

  /// Declares a private target of the post chain.
  String target(String name, int w, int h, String format) => context.target(
    name,
    (_specs[format] ??= {})[w << 16 | h] ??= TargetSpec(w, h, format),
  );

  /// Target specs by format and size, made once (they are immutable; perf:
  /// one per post target a frame).
  static final _specs = <String, Map<int, TargetSpec>>{};

  /// A new target's attachment, cleared to transparent black: the SMAA
  /// passes, which draw only where edges are, need it [ORACLE2 A2 capture:
  /// their targets read zero elsewhere], and the full-screen passes
  /// overwrite every texel anyway.
  ///
  /// One object per target and view (both are immutable; perf: one per
  /// full-screen draw a frame).
  static Attachment cleared(String target, {bool srgb = false}) =>
      (srgb ? _clearedSrgb : _cleared)[target] ??= Attachment(
        target,
        clear: const [0, 0, 0, 0],
        srgb: srgb,
      );

  /// The target [name] as a whole texture ([srgb]: through an sRGB view),
  /// one object per name and view.
  static TargetTexture tex(String name, {bool srgb = false}) =>
      (srgb ? _texSrgb : _tex)[name] ??= TargetTexture(name, srgb: srgb);

  /// Storage image [target] at [layer], one object per both.
  static ImageRef image(String target, [int layer = 0]) =>
      (_images[target] ??= {})[layer] ??= ImageRef(target, layer: layer);

  static final _images = <String, Map<int, ImageRef>>{};
  static final _cleared = <String, Attachment>{};
  static final _clearedSrgb = <String, Attachment>{};
  static final _tex = <String, TargetTexture>{};
  static final _texSrgb = <String, TargetTexture>{};
}

/// [PostDraws._samplerSlots] and [PostDraws._declared] by shader index and
/// id (an index is the builder's, kept for its slice).
final _slotsByIndex = Expando<Map<String, Map<String, int>>>(
  'post sampler slots',
);
final _declaredByIndex = Expando<Map<String, Set<String>>>('post declared');
