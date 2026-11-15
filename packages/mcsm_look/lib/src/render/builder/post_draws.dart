import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../constant_block.dart';
import '../frame_plan.dart';
import '../shader_index.dart';
import '../texture_file.dart';
import 'frame_builder.dart';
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

  Uint8List _camera(int w, int h) {
    final members = index.members[0]!;
    final b = ConstantBlock(members);
    b.bytes.setAll(0, frame.camera);
    final s = b.scalars;
    final tanH = s[members['sTanCameraHFOV']!.offset];
    final far = s[members['sCameraFar']!.offset];
    final iw = _f(1 / w), ih = _f(1 / h);
    b.set('sBackbufferParams', [iw, ih, iw, -ih]);
    b.set('sRelativePresentationScale', [
      _f(w * _f(1 / 1280)),
      _f(h * _f(1 / 720)),
    ]);
    b.setUint('sViewportInt', [w, h, 0, 0]);
    b.put('sSharpDetailFilter', _f(_f(_f(200 * tanH) * iw) * far));
    return b.bytes;
  }

  Map<String, Uint8List> _blocks(String id, Map<String, Uint8List> offered) => {
    for (final blk in index.shaders[id]!.blocks) blk.name: ?offered[blk.name],
  };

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

  int? _parameterOf(String id, String texture) {
    for (final t in index.shaders[id]!.textures) {
      if (t.name == texture) return t.parameter;
    }
    return null;
  }

  SamplerState _stateFor(TextureRef t, Program prog, int? parameter) {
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
    for (final r in prog.samplers) {
      if (parameter == null || r.length < 3) continue;
      if (r[0] + _firstTextureParameter != parameter) continue;
      if (r[2] & _filtered != 0) linear = r[1] & _filtered != 0;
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
    return {
      for (final MapEntry(key: name, value: t) in textures.entries)
        if (slots[name] case final int s)
          s: _stateFor(t, prog, _parameterOf(id, name)),
    };
  }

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
    final bound = {
      for (final MapEntry(:key, :value) in textures.entries)
        if (declared.contains(key)) key: value,
    };
    final targets = (into?.colors ?? colors).length;
    return context.screen(
      name,
      prog,
      state: targets <= 1 ? screenState : _screenState(targets),
      colors: colors,
      depth: depth,
      into: into,
      vsBlocks: _blocks(vs, blocks),
      blocks: ps == null ? const {} : _blocks(ps, blocks),
      textures: bound,
      samplers: ps == null ? const {} : _samplers(ps, prog, bound),
      viewport: viewport,
      stencilRef: stencilRef,
      pass: pass,
    );
  }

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
    context.dispatch(
      name,
      prog,
      groups,
      StageResources(
        blocks: _blocks(prog.passes[0].compute!, blocks),
        textures: {...textures},
        storage: {...storage},
      ),
    );
  }

  /// Declares a private target of the post chain.
  String target(String name, int w, int h, String format) =>
      context.target(name, TargetSpec(w, h, format));

  /// A new target's attachment, cleared to transparent black: the SMAA
  /// passes, which draw only where edges are, need it [ORACLE2 A2 capture:
  /// their targets read zero elsewhere], and the full-screen passes
  /// overwrite every texel anyway.
  static Attachment cleared(String target, {bool srgb = false}) =>
      Attachment(target, clear: const [0, 0, 0, 0], srgb: srgb);

  /// The target [name] as a whole texture ([srgb]: through an sRGB view).
  static TargetTexture tex(String name, {bool srgb = false}) =>
      TargetTexture(name, srgb: srgb);
}

/// [PostDraws._samplerSlots] and [PostDraws._declared] by shader index and
/// id (an index is the builder's, kept for its slice).
final _slotsByIndex = Expando<Map<String, Map<String, int>>>(
  'post sampler slots',
);
final _declaredByIndex = Expando<Map<String, Set<String>>>('post declared');
