import 'dart:collection';
import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_kept/prismarine_kept.dart';

import '../constant_block.dart';
import '../shader_index.dart';

/// Gives [role] the bytes [bytes] in a frame's [blocks]. A frame's role
/// map takes them by the role's row, without the lookup of the role by its
/// block that the map's `[]=` makes (perf: S1's kept draws spent 3 % of the
/// escape's build in that lookup).
@pragma('vm:prefer-inline')
void giveRole(
  Map<Uint8List, Uint8List> blocks,
  FrameRole role,
  Uint8List bytes,
) {
  if (blocks is RoleMap) {
    blocks.give(role, bytes);
  } else {
    blocks[role.block] = bytes;
  }
}

/// The exe's full-screen quad (position, then UV and corner index):
/// four vertices drawn as a strip by the post and copy effects.
final Uint8List screenQuad = Float32List.fromList([
  -1, -1, 0.5, 0, 1, 0, //
  -1, 1, 0.5, 0, 0, 1,
  1, -1, 0.5, 1, 1, 2,
  1, 1, 0.5, 1, 0, 3,
]).buffer.asUint8List();

/// The state of a post or copy draw: no culling, depth or blending.
const screenState = DrawState(
  cull: 'none',
  depthTest: false,
  depthWrite: false,
  depthFunc: 'always',
  topology: 'triangleStrip',
  blends: [
    Blend(color: ['zero', 'zero', 'add'], alpha: ['zero', 'zero', 'add']),
  ],
);

/// The samplers the exe's post passes bind: point or linear, clamped.
const pointClamp = SamplerState(
  minLinear: false,
  magLinear: false,
  mipLinear: false,
  address: ['clamp', 'clamp', 'clamp'],
  maxLod: 15.99609375,
);
const linearClamp = SamplerState(
  address: ['clamp', 'clamp', 'clamp'],
  maxLod: 15.99609375,
);

/// One frame's plan under construction: targets, buffers and passes in the
/// order Minecraft2.exe records them (formats/s2/frame.md "The frame's
/// passes"). The pass builders add to it; [plan] is the result.
class FrameContext {
  /// [slots]: the view's kept scratch and published objects (the main
  /// view's frames); without, the frame's collections are its own.
  FrameContext(
    this.index, {
    this.width = 1280,
    this.height = 720,
    this.screens,
    FrameSlots? slots,
  }) : _slots = slots,
       frameBlocks = slots?.begin() ?? HashMap.identity(),
       retained = slots?.retained ?? const {},
       targets = slots?.targets ?? <String, TargetSpec>{},
       buffers = slots?.buffers ?? <String, BufferSpec>{},
       passes = slots?.passes ?? <PassPlan>[],
       _dispatchCount = slots?.dispatchCounts ?? KeptMap<String, int>(),
       // The slots' kept list: a frame's warnings are read once it is built
       // (perf: a kept draw's warnings came again into a list grown from
       // empty each frame).
       warnings = slots?.warnings ?? <String>[];

  final FrameSlots? _slots;
  final ShaderIndex index;

  /// Last frame's full-screen draws, given again when the same ([screen]).
  final DrawKeep? screens;

  /// The 3D view's render size.
  final int width, height;
  final Map<String, TargetSpec> targets;
  final Map<String, BufferSpec> buffers;
  final List<PassPlan> passes;

  /// The frame roles' bytes ([FramePlan.frameBlocks]).
  final Map<Uint8List, Uint8List> frameBlocks;

  /// The frame's stamps ([FramePlan.retained]); with slots only: a stamp
  /// holds from one frame of the same slots to the next ([retain]).
  final Map<String, int> retained;

  /// Gives pass [name] the [stamp] of what it makes this frame. A second
  /// pass of the name in one frame leaves both without (a runner keys what
  /// it ran by name).
  void retain(String name, int stamp) {
    if (_slots == null) return;
    retained[name] = retained.containsKey(name) ? 0 : stamp;
  }

  /// What the frame could not build as the exe does (a program the slice
  /// lacks), for the checks and the player's log.
  final List<String> warnings;

  /// The slots the frame is built in, when the memory has them.
  FrameSlots? get slots => _slots;

  /// The frame's plan: with slots, its objects published by comparison
  /// with the last frame's (FrameSlots.publish).
  FramePlan get plan =>
      _slots?.publish(frameBlocks) ??
      FramePlan(
        targets,
        passes,
        buffers: buffers,
        frameBlocks: frameBlocks,
        retained: retained,
      );

  /// [role]'s block, with [bytes] as its bytes this frame.
  Uint8List role(FrameRole role, Uint8List bytes) {
    giveRole(frameBlocks, role, bytes);
    return role.block;
  }

  /// [role]'s bytes this frame from [scratch]: copied into the role's ring
  /// (FrameSlots.roleCopy), or a copy of their own without slots; the
  /// draws bind [FrameRole.block]. [scratch] can be filled again at once.
  Uint8List roleFrom(FrameRole role, ConstantBlock scratch) {
    final bytes =
        _slots?.roleCopy(role, scratch.bytes) ??
        Uint8List.fromList(scratch.bytes);
    giveRole(frameBlocks, role, bytes);
    return bytes;
  }

  /// Declares target [name] (or checks its earlier declaration matches).
  String target(String name, TargetSpec spec) {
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
    // The spec as last declared while the same (perf: one per buffer a
    // frame; the codec and runner see the same object).
    final had = _bufferSpecs[name];
    buffers[name] =
        had != null && had.size == size && identical(had.initial, initial)
        ? had
        : _bufferSpecs[name] = BufferSpec(size, initial: initial);
    return name;
  }

  static final _bufferSpecs = <String, BufferSpec>{};
  static final _viewport = Float64List(6);

  /// The engine program of [effect] with [features] (ShaderIndex.engine).
  Program program(
    String effect, [
    Iterable<String> features = const [],
    int quality = 0,
  ]) => index.engine(effect, features, quality);

  /// [program], or null with a warning when the slice lacks it (the pass
  /// is then left out rather than drawn with another program).
  Program? programOrNull(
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
  RenderPassPlan renderPass(
    String name,
    List<Attachment> colors, {
    Attachment? depth,
  }) {
    if (_slots case final s?) return s.pass(name, colors, depth);
    final p = RenderPassPlan(name, colors, depth, []);
    passes.add(p);
    return p;
  }

  /// A full-screen draw of [program]'s pass [pass] (its first by default)
  /// into [into] (a new pass over [colors] when [into] is null) over
  /// [viewport] (x, y, w, h; the first colour target's size when null).
  DrawPlan screen(
    String name,
    Program program, {
    List<Attachment> colors = const [],
    Attachment? depth,
    RenderPassPlan? into,
    Map<String, Uint8List> vsBlocks = const {},
    Map<String, Uint8List> blocks = const {},
    Map<String, TextureRef> textures = const {},
    Map<int, SamplerState> samplers = const {},
    List<double>? viewport,
    DrawState state = screenState,
    int stencilRef = 0,
    int pass = 0,
  }) {
    final shaders = program.passes[pass];
    return screenOf(
      name,
      shaders.vertex!,
      shaders.pixel,
      colors: colors,
      depth: depth,
      into: into,
      vsBlocks: vsBlocks,
      blocks: blocks,
      textures: textures,
      samplers: samplers,
      viewport: viewport,
      state: state,
      stencilRef: stencilRef,
    );
  }

  /// A full-screen draw of the [vertex] and [pixel] stages with the
  /// specialization [constants] of their pipeline, as [screen] makes it. A
  /// kept draw is taken only with the same [constants] object.
  DrawPlan screenOf(
    String name,
    String vertex,
    String? pixel, {
    Float32List? constants,
    List<Attachment> colors = const [],
    Attachment? depth,
    RenderPassPlan? into,
    Map<String, Uint8List> vsBlocks = const {},
    Map<String, Uint8List> blocks = const {},
    Map<String, TextureRef> textures = const {},
    Map<int, SamplerState> samplers = const {},
    List<double>? viewport,
    DrawState state = screenState,
    int stencilRef = 0,
  }) {
    final target = into ?? renderPass(name, colors, depth: depth);
    final first = target.colors.isEmpty
        ? null
        : targets[target.colors[0].target];
    final mip = target.colors.isEmpty ? 0 : target.colors[0].mip;
    // Plain assignments, no record patterns (perf: the sizes were boxed,
    // two doubles per screen draw).
    final double x, y, w, h, minDepth, maxDepth;
    if (viewport != null) {
      x = viewport[0];
      y = viewport[1];
      w = viewport[2];
      h = viewport[3];
      minDepth = viewport[4];
      maxDepth = viewport[5];
    } else {
      x = 0;
      y = 0;
      minDepth = 0;
      maxDepth = 1;
      w = ((first?.width ?? width) >> mip).toDouble();
      h = ((first?.height ?? height) >> mip).toDouble();
    }
    final keep = screens, at = target.draws.length;
    if (keep?.match(
          target.name,
          at,
          name,
          vertex,
          pixel,
          state,
          _viewport
            ..[0] = x
            ..[1] = y
            ..[2] = w
            ..[3] = h
            ..[4] = minDepth
            ..[5] = maxDepth,
          vsBlocks,
          blocks,
          textures,
          samplers,
          stencilRef,
          frameBlocks,
        )
        case final had? when identical(had.constants, constants)) {
      target.draws.add(had);
      return had;
    }
    final draw = DrawPlan(
      label: name,
      vertex: vertex,
      pixel: pixel,
      constants: constants,
      geometry: InlineGeometry(screenQuad, 24, const {
        0: ('R32G32B32_FLOAT', 0),
        1: ('R32G32B32_FLOAT', 12),
      }, 4),
      state: state,
      // Its own list: a kept draw's viewport doesn't change with a caller's.
      viewport: [x, y, w, h, minDepth, maxDepth],
      vertexResources: StageResources(
        blocks:
            keep?.blocks(target.name, at, 'vs', vsBlocks, frameBlocks) ??
            {...vsBlocks},
      ),
      pixelResources: StageResources(
        blocks:
            keep?.blocks(target.name, at, 'ps', blocks, frameBlocks) ??
            {...blocks},
        textures: {...textures},
        samplers: {...samplers},
      ),
      stencilRef: stencilRef,
    );
    keep?.keep(target.name, at, draw);
    target.draws.add(draw);
    return draw;
  }

  /// A compute dispatch of [program]'s first pass.
  void dispatch(
    String name,
    Program program,
    List<int> groups,
    StageResources resources, {
    BufferRef? indirect,
    bool keep = true,
  }) => dispatchOf(
    name,
    program.passes[0].compute!,
    groups,
    resources,
    indirect: indirect,
    keep: keep,
  );

  /// [dispatch] of the compute stage [compute].
  void dispatchOf(
    String name,
    String compute,
    List<int> groups,
    StageResources resources, {
    BufferRef? indirect,
    bool keep = true,
  }) {
    final d = DispatchPlan(
      name,
      compute,
      groups,
      resources,
      indirect: indirect,
    );
    // Last frame's dispatch again while it runs the same (perf: ~45
    // dispatches a frame were new, each decoded and set up anew). Its
    // slot: its name and how many of that name came before this frame
    // (names repeat: a cascade cull per mesh of an agent).
    // [keep] false: the caller keeps the dispatch itself (and adds it again
    // with its own blocks).
    final screens = this.screens;
    if (screens == null || !keep) {
      passes.add(d);
      return;
    }
    final n = _dispatchCount[name] = (_dispatchCount[name] ?? -1) + 1;
    passes.add(screens.keptDispatch(d, n, frameBlocks));
  }

  /// A dispatch of [program] over [groups] binding the caller's maps, which
  /// are read, never kept: last frame's dispatch of the slot again when it
  /// runs the same, without a dispatch or its resources made (perf: the
  /// blurs, fits and post computes made both each frame to find them
  /// unchanged); else [dispatch] with copies of the maps.
  void dispatchFrom(
    String name,
    Program program,
    List<int> groups, {
    Map<String, Uint8List> blocks = const {},
    Map<String, TextureRef> textures = const {},
    Map<int, SamplerState> samplers = const {},
    Map<String, StorageRef> storage = const {},
    BufferRef? indirect,
  }) => dispatchFromOf(
    name,
    program.passes[0].compute!,
    groups,
    blocks: blocks,
    textures: textures,
    samplers: samplers,
    storage: storage,
    indirect: indirect,
  );

  /// [dispatchFrom] of the compute stage [compute].
  void dispatchFromOf(
    String name,
    String compute,
    List<int> groups, {
    Map<String, Uint8List> blocks = const {},
    Map<String, TextureRef> textures = const {},
    Map<int, SamplerState> samplers = const {},
    Map<String, StorageRef> storage = const {},
    BufferRef? indirect,
  }) {
    final screens = this.screens;
    if (screens != null) {
      final n = (_dispatchCount[name] ?? -1) + 1;
      final hit = screens.matchDispatch(
        name,
        n,
        compute,
        groups,
        indirect,
        blocks,
        textures,
        samplers,
        storage,
        frameBlocks,
      );
      if (hit != null) {
        _dispatchCount[name] = n;
        passes.add(hit);
        return;
      }
    }
    dispatchOf(
      name,
      compute,
      [...groups],
      StageResources(
        blocks: {...blocks},
        textures: {...textures},
        samplers: {...samplers},
        storage: {...storage},
      ),
      indirect: indirect,
    );
  }

  /// Dispatches of each name so far this frame (the slots' kept map).
  final KeptMap<String, int> _dispatchCount;
}
