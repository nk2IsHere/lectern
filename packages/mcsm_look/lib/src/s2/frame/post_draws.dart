import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../constant_block.dart';
import '../frame_plan.dart';
import '../shader_index.dart';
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
S2SamplerState _sampler(bool linear, {List<String>? address}) => S2SamplerState(
  minLinear: linear,
  magLinear: linear,
  mipLinear: linear,
  address: address ?? const ['clamp', 'clamp', 'clamp'],
  maxLod: 15.99609375,
);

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
class S2PostDraws {
  S2PostDraws(this.frame);
  final S2Frame frame;

  S2FrameContext get context => frame.context;
  S2ShaderIndex get index => frame.index;

  static final _fileStates = <String, Map<String, Object?>>{};

  /// The program [effect] with [features], or null (with a warning) when
  /// the slice lacks it.
  S2Program? program(String effect, [Iterable<String> features = const []]) =>
      context.programOrNull(effect, features);

  /// BufferCamera filled for a [w]×[h] target: the 3D view's block with the
  /// four members the post and compute passes change (formats/s2/frame.md
  /// "Frame constant buffers").
  Uint8List camera(int w, int h) {
    final members = index.members[0]!;
    final b = S2ConstantBlock(members);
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
  Map<String, int> _samplerSlots(String id) => {
    for (final b
        in (index.shaders[id]!.json['bindings'] as List? ?? const [])
            .cast<Map>())
      if (b['sampler'] case final int s) b['name'] as String: s,
  };

  int? _parameterOf(String id, String texture) {
    for (final t in index.shaders[id]!.textures) {
      if (t.name == texture) return t.parameter;
    }
    return null;
  }

  S2SamplerState _stateFor(S2TextureRef t, S2Program prog, int? parameter) {
    var linear = true;
    List<String>? address;
    switch (t) {
      case S2TargetTexture(:final target):
        linear = _targetFiltered(context.targets[target]!.format);
      case S2FileTexture(:final stem):
        final j = _fileStates[stem] ??= _fileState(stem);
        linear = j['filter'] != 'nearest';
        address = [
          j['wrapU'] == 'clamp' ? 'clamp' : 'wrap',
          j['wrapV'] == 'clamp' ? 'clamp' : 'wrap',
          'clamp',
        ];
      case S2ConstantTexture():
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
    final f = File('$root/textures/$stem.json');
    return f.existsSync()
        ? (jsonDecode(f.readAsStringSync()) as Map).cast<String, Object?>()
        : const {};
  }

  Map<int, S2SamplerState> _samplers(
    String id,
    S2Program prog,
    Map<String, S2TextureRef> textures,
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
  S2DrawPlan? draw(
    String name,
    S2Program? prog, {
    List<S2Attachment> colors = const [],
    S2Attachment? depth,
    S2RenderPassPlan? into,
    Map<String, Uint8List> blocks = const {},
    Map<String, S2TextureRef> textures = const {},
    List<double>? viewport,
    int stencilRef = 0,
    int pass = 0,
  }) {
    if (prog == null) return null;
    final vs = prog.passes[pass].vertex!, ps = prog.passes[pass].pixel;
    final declared = ps == null
        ? const <String>{}
        : {for (final t in index.shaders[ps]!.textures) t.name};
    final bound = {
      for (final MapEntry(:key, :value) in textures.entries)
        if (declared.contains(key)) key: value,
    };
    final targets = (into?.colors ?? colors).length;
    return context.screen(
      name,
      prog,
      state: targets <= 1 ? s2ScreenState : _screenState(targets),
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
  static S2DrawState _screenState(int n) => S2DrawState(
    cull: s2ScreenState.cull,
    depthTest: false,
    depthWrite: false,
    depthFunc: s2ScreenState.depthFunc,
    topology: s2ScreenState.topology,
    blends: List.filled(n, s2ScreenState.blends.first),
  );

  /// A compute dispatch of [prog] binding the [blocks] it declares.
  void dispatch(
    String name,
    S2Program? prog,
    List<int> groups, {
    Map<String, Uint8List> blocks = const {},
    Map<String, S2TextureRef> textures = const {},
    Map<String, S2StorageRef> storage = const {},
  }) {
    if (prog == null) return;
    context.dispatch(
      name,
      prog,
      groups,
      S2Resources(
        blocks: _blocks(prog.passes[0].compute!, blocks),
        textures: {...textures},
        storage: {...storage},
      ),
    );
  }

  /// Declares a private target of the post chain.
  String target(String name, int w, int h, String format) =>
      context.target(name, S2TargetSpec(w, h, format));

  /// A new target's attachment, cleared to transparent black: the SMAA
  /// passes, which draw only where edges are, need it [ORACLE2 A2 capture:
  /// their targets read zero elsewhere], and the full-screen passes
  /// overwrite every texel anyway.
  static S2Attachment cleared(String target, {bool srgb = false}) =>
      S2Attachment(target, clear: const [0, 0, 0, 0], srgb: srgb);

  /// The target [name] as a whole texture ([srgb]: through an sRGB view).
  static S2TargetTexture tex(String name, {bool srgb = false}) =>
      S2TargetTexture(name, srgb: srgb);
}
