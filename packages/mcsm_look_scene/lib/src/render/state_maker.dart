// Makes pipeline states of the engine ahead of the draws that need them, on
// the worker threads of the engine.
import 'dart:ffi';

import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart' show Blend;
import 'package:prismarine_render/prismarine_render.dart';

import 'frame_programs.dart';

/// The progress of one pipeline state. A refused one is left to the frame that
/// draws with it.
enum StateProgress { refused, making, ready }

/// Asks the engine for pipeline states by their data. The engine keeps a state
/// by its programs, inputs, targets and draw state, thus the frame runner finds
/// it at its first draw.
final class StateMaker {
  StateMaker(this._programs);
  final FramePrograms _programs;

  /// Whether the engine makes a state on a worker thread without a draw that
  /// waits for it (engine patch 0056).
  static final bool supported = DynamicLibrary.process().providesSymbol(
    'InternalFlutterGpu_RenderPass_PrismarinePreparePipeline',
  );

  final _pipelines = Expando<gpu.RenderPipeline>('pipeline of a state');
  final _targets = <String, gpu.RenderTarget>{};

  // alloc-cold: while states are made, not in a steady frame.
  /// Asks for each of [states] once more and returns their progress in the same
  /// order.
  List<StateProgress> ask(List<PipelineState> states) {
    if (states.isEmpty) return const [];
    final commands = gpu.gpuContext.createCommandBuffer();
    final out = [for (final s in states) _ask(commands, s)];
    commands.submit();
    return out;
  }

  StateProgress _ask(gpu.CommandBuffer commands, PipelineState s) {
    try {
      final pipeline = _pipelines[s] ??= _pipelineOf(s);
      final pass = commands.createRenderPass(_targetOf(s.targets))
        ..bindPipeline(pipeline);
      _set(pass, s);
      // The call G27 of flutter_gpu comes with the engine of [supported]. The
      // static call takes its place once prismarine is pinned with it.
      // ignore: avoid_dynamic_calls
      return switch ((pass as dynamic).prismarinePreparePipeline()) {
        1 => StateProgress.making,
        2 => StateProgress.ready,
        _ => StateProgress.refused,
      };
    } on Object {
      // A program that this build lacks or a format that this GPU lacks.
      return StateProgress.refused;
    }
  }

  gpu.RenderPipeline _pipelineOf(PipelineState s) {
    final from = s.pulled ? _programs.pulled : _programs;
    final vertex = from.shader(s.vertex), pixel = from.shader(s.pixel);
    final dropped = <String>{};
    for (;;) {
      try {
        return gpu.gpuContext.createRenderPipeline(
          vertex,
          pixel,
          vertexLayout: _layoutOf(s.buffers, dropped),
          constants: s.constants,
        );
      } on Exception catch (e) {
        // The compiler drops an input that the stage does not read, and the
        // runner then leaves it out of the layout.
        final name = _unknownInput.firstMatch('$e')?[1];
        if (name == null || !dropped.add(name)) rethrow;
      }
    }
  }

  static final _unknownInput = RegExp(
    r"VertexAttribute name '(\w+)' does not match",
  );

  static gpu.VertexLayout _layoutOf(
    List<StateBuffer> buffers,
    Set<String> dropped,
  ) => gpu.VertexLayout(
    buffers: [
      for (final b in buffers)
        if (b.inputs.any((i) => !dropped.contains(i.name)))
          gpu.VertexBuffer(
            strideInBytes: b.stride,
            attributes: [
              for (final i in b.inputs)
                if (!dropped.contains(i.name))
                  gpu.VertexAttribute(
                    name: i.name,
                    format: gpu.VertexFormat.values.byName(i.format),
                    offsetInBytes: i.offset,
                  ),
            ],
          ),
    ],
  );

  /// Sets the state of [s] as the runner's record of a draw sets it. Another
  /// order of the calls is the same state, another call is not.
  static void _set(gpu.RenderPass pass, PipelineState s) {
    final d = s.state;
    pass
      ..setCullMode(cullMode(d.cull))
      // Direct3D's window has y down and the engine's clip space y up.
      ..setWindingOrder(
        d.frontCounterClockwise
            ? gpu.WindingOrder.clockwise
            : gpu.WindingOrder.counterClockwise,
      )
      ..setPrimitiveType(
        !s.pulled && d.topology == 'triangleStrip'
            ? gpu.PrimitiveType.triangleStrip
            : gpu.PrimitiveType.triangle,
      )
      ..setDepthWriteEnable(d.depthTest && d.depthWrite)
      ..setDepthCompareOperation(
        d.depthTest ? compareFunction(d.depthFunc) : gpu.CompareFunction.always,
      );
    if (d.stencil case final stencil?) {
      pass.setStencilConfig(stencilConfigOf(stencil));
    } else if (s.pulled) {
      pass.setStencilConfig(noStencil);
    }
    for (final (i, b) in d.blends.indexed) {
      final blend = maskedBlend(b);
      pass
        ..setColorBlendEnable(blend.enabled, colorAttachmentIndex: i)
        ..setColorBlendEquation(_equationOf(blend), colorAttachmentIndex: i);
    }
  }

  static gpu.ColorBlendEquation _equationOf(Blend b) => b.enabled
      ? gpu.ColorBlendEquation(
          sourceColorBlendFactor: blendFactor(b.color[0]),
          destinationColorBlendFactor: blendFactor(b.color[1]),
          colorBlendOperation: blendOp(b.color[2]),
          sourceAlphaBlendFactor: blendFactor(b.alpha[0]),
          destinationAlphaBlendFactor: blendFactor(b.alpha[1]),
          alphaBlendOperation: blendOp(b.alpha[2]),
        )
      : gpu.ColorBlendEquation();

  /// Returns a small target of the formats of [t]. Nothing is drawn into it.
  gpu.RenderTarget _targetOf(StateTargets t) => _targets['$t'] ??= () {
    gpu.Texture make(String format) => gpu.gpuContext.createTexture(
      gpu.StorageMode.devicePrivate,
      4,
      4,
      format: pixelFormat(format),
      sampleCount: t.samples,
      textureType: t.samples > 1 ? gpu.TextureType.texture2DMultisample : null,
      enableRenderTargetUsage: true,
    );
    return gpu.RenderTarget(
      colorAttachments: [
        for (final f in t.colors)
          gpu.ColorAttachment(
            texture: make(f),
            storeAction: gpu.StoreAction.dontCare,
          ),
      ],
      depthStencilAttachment: switch (t.depth) {
        final f? => gpu.DepthStencilAttachment(texture: make(f)),
        null => null,
      },
    );
  }();
}
