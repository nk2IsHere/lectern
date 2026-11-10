import 'dart:collection';
import 'dart:typed_data';

import '../frame_plan.dart';
import '../shader_index.dart';

/// The exe's full-screen quad (position, then UV and corner index):
/// four vertices drawn as a strip by the post and copy effects.
final Uint8List s2ScreenQuad = Float32List.fromList([
  -1, -1, 0.5, 0, 1, 0, //
  -1, 1, 0.5, 0, 0, 1,
  1, -1, 0.5, 1, 1, 2,
  1, 1, 0.5, 1, 0, 3,
]).buffer.asUint8List();

/// The state of a post or copy draw: no culling, depth or blending.
const s2ScreenState = S2DrawState(
  cull: 'none',
  depthTest: false,
  depthWrite: false,
  depthFunc: 'always',
  topology: 'triangleStrip',
  blends: [
    S2Blend(color: ['zero', 'zero', 'add'], alpha: ['zero', 'zero', 'add']),
  ],
);

/// The samplers the exe's post passes bind: point or linear, clamped.
const s2PointClamp = S2SamplerState(
  minLinear: false,
  magLinear: false,
  mipLinear: false,
  address: ['clamp', 'clamp', 'clamp'],
  maxLod: 15.99609375,
);
const s2LinearClamp = S2SamplerState(
  address: ['clamp', 'clamp', 'clamp'],
  maxLod: 15.99609375,
);

/// One frame's plan under construction: targets, buffers and passes in the
/// order Minecraft2.exe records them (formats/s2/frame.md "The frame's
/// passes"). The pass builders add to it; [plan] is the result.
class S2FrameContext {
  S2FrameContext(this.index, {this.width = 1280, this.height = 720});
  final S2ShaderIndex index;

  /// The 3D view's render size.
  final int width, height;
  final targets = <String, S2TargetSpec>{};
  final buffers = <String, S2BufferSpec>{};
  final passes = <S2PassPlan>[];

  /// The frame roles' bytes ([S2FramePlan.frameBlocks]).
  final frameBlocks = HashMap<Uint8List, Uint8List>.identity();

  /// What the frame could not build as the exe does (a program the slice
  /// lacks), for the checks and the player's log.
  final warnings = <String>[];

  S2FramePlan get plan =>
      S2FramePlan(targets, passes, buffers: buffers, frameBlocks: frameBlocks);

  /// [role]'s block, with [bytes] as its bytes this frame.
  Uint8List role(S2FrameRole role, Uint8List bytes) {
    frameBlocks[role.block] = bytes;
    return role.block;
  }

  /// Declares target [name] (or checks its earlier declaration matches).
  String target(String name, S2TargetSpec spec) {
    final had = targets[name];
    if (had != null &&
        (had.width != spec.width ||
            had.height != spec.height ||
            had.format != spec.format)) {
      throw StateError('target $name redeclared');
    }
    targets[name] = had ?? spec;
    return name;
  }

  /// Declares frame buffer [name].
  String buffer(String name, int size, {Uint8List? initial}) {
    buffers[name] = S2BufferSpec(size, initial: initial);
    return name;
  }

  /// The engine program of [effect] with [features] (S2ShaderIndex.engine).
  S2Program program(
    String effect, [
    Iterable<String> features = const [],
    int quality = 0,
  ]) => index.engine(effect, features, quality);

  /// [program], or null with a warning when the slice lacks it (the pass
  /// is then left out rather than drawn with another program).
  S2Program? programOrNull(
    String effect, [
    Iterable<String> features = const [],
    int quality = 0,
  ]) {
    try {
      return index.engine(effect, features, quality);
    } on StateError catch (e) {
      warnings.add(e.message);
      return null;
    }
  }

  /// Starts a render pass; draws go into the returned pass's list.
  S2RenderPassPlan renderPass(
    String name,
    List<S2Attachment> colors, {
    S2Attachment? depth,
  }) {
    final p = S2RenderPassPlan(name, colors, depth, []);
    passes.add(p);
    return p;
  }

  /// A full-screen draw of [program]'s pass [pass] (its first by default)
  /// into [into] (a new pass over [colors] when [into] is null) over
  /// [viewport] (x, y, w, h; the first colour target's size when null).
  S2DrawPlan screen(
    String name,
    S2Program program, {
    List<S2Attachment> colors = const [],
    S2Attachment? depth,
    S2RenderPassPlan? into,
    Map<String, Uint8List> vsBlocks = const {},
    Map<String, Uint8List> blocks = const {},
    Map<String, S2TextureRef> textures = const {},
    Map<int, S2SamplerState> samplers = const {},
    List<double>? viewport,
    S2DrawState state = s2ScreenState,
    int stencilRef = 0,
    int pass = 0,
  }) {
    final shaders = program.passes[pass];
    final target = into ?? renderPass(name, colors, depth: depth);
    final first = target.colors.isEmpty
        ? null
        : targets[target.colors[0].target];
    final mip = target.colors.isEmpty ? 0 : target.colors[0].mip;
    final draw = S2DrawPlan(
      label: name,
      vertex: shaders.vertex!,
      pixel: shaders.pixel,
      geometry: S2InlineGeometry(s2ScreenQuad, 24, const {
        0: ('R32G32B32_FLOAT', 0),
        1: ('R32G32B32_FLOAT', 12),
      }, 4),
      state: state,
      viewport:
          viewport ??
          [
            0,
            0,
            ((first?.width ?? width) >> mip).toDouble(),
            ((first?.height ?? height) >> mip).toDouble(),
            0,
            1,
          ],
      vertexResources: S2Resources(blocks: {...vsBlocks}),
      pixelResources: S2Resources(
        blocks: {...blocks},
        textures: {...textures},
        samplers: {...samplers},
      ),
      stencilRef: stencilRef,
    );
    target.draws.add(draw);
    return draw;
  }

  /// A compute dispatch of [program]'s first pass.
  void dispatch(
    String name,
    S2Program program,
    List<int> groups,
    S2Resources resources, {
    S2BufferRef? indirect,
  }) => passes.add(
    S2DispatchPlan(
      name,
      program.passes[0].compute!,
      groups,
      resources,
      indirect: indirect,
    ),
  );
}
