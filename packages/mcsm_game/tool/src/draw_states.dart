// The pipeline state of a draw as the player's runner makes it in the engine,
// found without a GPU.
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

/// The pipeline states of the draws of one overlay.
final class DrawStates {
  /// [app] holds the records of the app's programs. [cooked] is the choice of
  /// the pulled forms, null for a season that draws none.
  DrawStates(SliceIndexFiles files, this._app, this.cooked)
    : _index = files.index,
      _library = files.library,
      _assets = files.assets;

  final Map<String, ShaderRecord> _app;
  final CookedChoice? cooked;
  final ShaderIndex _index;
  final ShaderIndex? _library;
  final SliceAssets _assets;

  /// The targets of the passes that the draws of each effect were planned in,
  /// by the file of their stage and the count of their blends. A
  /// listed draw has no pass and takes them from here.
  final _targets = <String, Map<String, StateTargets>>{};

  /// The listed draws whose effect no plan had.
  final unplaced = <String>{};

  static String _effectOf(DrawPlan d) {
    final v = d.vertex, slash = v.indexOf('/');
    // Every screen pass has the same vertex stage, and each program of the
    // exe's library is a file of its own.
    final id = v.startsWith('post/') ? d.pixel ?? v : v;
    final end = v.startsWith('MeshLibrary/') || v.startsWith('DepthLibrary/')
        ? slash
        : id.indexOf('.');
    return '${id.substring(0, end)} ${d.state.blends.length}';
  }

  /// The formats and the samples of the targets of [p] in [plan].
  static StateTargets targetsOf(FramePlan plan, RenderPassPlan p) {
    final d = p.depth == null ? null : plan.targets[p.depth!.target];
    final colors = [for (final a in p.colors) plan.targets[a.target]!];
    return (
      colors: [
        for (final (i, t) in colors.indexed)
          p.colors[i].srgb ? '${t.format}_SRGB' : t.format,
      ],
      depth: d?.format,
      samples: (colors.firstOrNull ?? d)?.samples ?? 1,
    );
  }

  /// Learns the targets of the passes of [plan] and gives [take] the states
  /// of its draws.
  void planned(FramePlan plan, void Function(PipelineState s) take) {
    for (final p in plan.passes) {
      if (p is! RenderPassPlan) continue;
      final t = targetsOf(plan, p);
      for (final d in p.allDraws) {
        (_targets[_effectOf(d)] ??= {})['$t'] = t;
        final c = cooked?.of(p.name, d);
        take(_stateOf(d, t, pulled: c != null && c.reason == null));
      }
    }
  }

  /// Gives [take] the states of [d], a draw of a scene's listing, in the forms
  /// that the frames draw it in. With [every] it gives them in both forms, as
  /// the runner's warm-up makes them.
  void listed(
    DrawPlan d,
    void Function(PipelineState s) take, {
    bool every = false,
  }) {
    final targets = _targets[_effectOf(d)];
    if (targets == null) {
      unplaced.add(_effectOf(d));
      return;
    }
    final mesh = d.geometry is DrawMeshGeometry;
    // The pass `main` stands for every pulled pass, whose choices are alike.
    final pulled = mesh && cooked?.of('main', d)?.reason == null;
    // The blended surfaces after the look's air draw in a pass that is not
    // pulled. One without air of its own draws there after another one.
    final over = takesAir(d.pixel);
    final either = d.state.blends.firstOrNull?.enabled ?? false;
    for (final t in targets.values) {
      if (cooked == null || !pulled || over || either || every) {
        take(_stateOf(d, t, pulled: false));
      }
      if (cooked != null && pulled && (!over || every)) {
        take(_stateOf(d, t, pulled: true));
      }
    }
  }

  ShaderRecord? _record(String id) =>
      _app[id] ?? _library?.shaders[id] ?? _index.shaders[id];

  /// The empty pixel stage that the runner gives a draw of depth alone.
  static const _null = 'Frame/null.frag';

  PipelineState _stateOf(DrawPlan d, StateTargets t, {required bool pulled}) {
    final pixel = d.pixel ?? _null;
    final specialized = [
      d.vertex,
      pixel,
    ].any((id) => _record(id)?.constants.isNotEmpty ?? false);
    return PipelineState(
      vertex: d.vertex,
      pixel: pixel,
      pulled: pulled,
      constants: specialized ? d.constants ?? Float32List(0) : null,
      buffers: pulled ? const [] : _buffersOf(d),
      state: d.state,
      targets: t,
    );
  }

  List<StateBuffer> _buffersOf(DrawPlan d) {
    final r = _record(d.vertex);
    if (r == null) return const [];
    return switch (d.geometry) {
      ScreenGeometry() => const [],
      InlineGeometry(:final registers) => _inline(r, registers),
      DrawMeshGeometry(:final mesh, :final streams) => _mesh(r, mesh, streams),
    };
  }

  /// The buffers of a mesh as mcsm_look_scene's GpuMesh lays them out, then a
  /// buffer for each stream.
  List<StateBuffer> _mesh(
    ShaderRecord r,
    String stem,
    Map<int, (BufferRef, int, String)> streams,
  ) {
    final m = _assets.streams(stem);
    if (m == null) return const [];
    final buffers = <Object, StateBuffer>{};
    for (final a in r.attributes) {
      if (streams.containsKey(a.register)) continue;
      final at = m.attribute(a.semantic, a.index);
      if (at == null) continue;
      final floats = at.format == 'f32x2'
          ? 2
          : at.format == 'f32x3'
          ? 3
          : 4;
      if (floats < 4 && _componentsOf(a.type) > floats) {
        // GpuMesh gives such an input a padded buffer of its own.
        buffers[at] = (
          stride: 16,
          inputs: [(name: a.name, format: 'float32x4', offset: 0)],
        );
        continue;
      }
      (buffers[at.buffer] ??= (stride: m.vertexStride(at.buffer), inputs: []))
          .inputs
          .add((name: a.name, format: _stored[at.format]!, offset: at.offset));
    }
    return [
      ...buffers.values,
      for (final MapEntry(key: register, value: (_, stride, format))
          in streams.entries)
        (
          stride: stride,
          inputs: [
            for (final a in r.attributes)
              if (a.register == register)
                (name: a.name, format: _streamed[format]!, offset: 0),
          ],
        ),
    ];
  }

  /// The one buffer into which the runner packs vertices given inline.
  static List<StateBuffer> _inline(
    ShaderRecord r,
    Map<int, (String, int)> registers,
  ) {
    var at = 0;
    final inputs = <StateInput>[];
    for (final a in r.attributes) {
      if (!registers.containsKey(a.register)) continue;
      final n = _componentsOf(a.type);
      inputs.add((
        name: a.name,
        format: n == 1 ? 'float32' : 'float32x$n',
        offset: at,
      ));
      at += n * 4;
    }
    return [(stride: at, inputs: inputs)];
  }

  static int _componentsOf(String type) => switch (type) {
    'float' || 'uint' || 'int' => 1,
    'vec2' || 'uvec2' || 'ivec2' => 2,
    'vec3' || 'uvec3' || 'ivec3' => 3,
    _ => 4,
  };

  static const _stored = {
    'f32x2': 'float32x2',
    'f32x3': 'float32x3',
    'f32x4': 'float32x4',
    'sn16x2': 'snorm16x2',
    'un16x2': 'unorm16x2',
    'sn16x4': 'snorm16x4',
    'un16x4': 'unorm16x4',
    'u8x4': 'uint8x4',
    'sn8x4': 'snorm8x4',
    'un8x4': 'unorm8x4',
  };

  static const _streamed = {
    'R32G32B32A32_FLOAT': 'float32x4',
    'R32G32B32_FLOAT': 'float32x3',
    'R32G32_FLOAT': 'float32x2',
    'R32_FLOAT': 'float32',
    'R8G8B8A8_SNORM': 'snorm8x4',
    'R8G8B8A8_UNORM': 'unorm8x4',
    'R8G8B8A8_UINT': 'uint8x4',
    'R16G16_SNORM': 'snorm16x2',
    'R16G16B16A16_SNORM': 'snorm16x4',
  };
}

/// The files of an overlay that its draws read.
typedef SliceIndexFiles = ({
  ShaderIndex index,
  ShaderIndex? library,
  SliceAssets assets,
});
