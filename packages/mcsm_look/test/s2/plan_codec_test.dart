import 'dart:convert';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

String _json(S2FramePlan? p) =>
    p == null ? 'null' : jsonEncode(planToJson(p, base64Encode));

String _drawsJson(List<S2DrawPlan> draws) => _json(
  S2FramePlan(const {}, [S2RenderPassPlan('draws', const [], null, draws)]),
);

/// A frame's plan as the builder makes one: [shared] objects kept from frame
/// to frame, the per-frame block made anew.
S2FramePlan _plan(_Shared shared, int frame) {
  final perFrame = Float32List.fromList([
    frame.toDouble(),
    1,
    2,
    3,
  ]).buffer.asUint8List();
  S2DrawPlan draw(String label, S2Geometry g) => S2DrawPlan(
    vertex: 'vs$label',
    pixel: label == 'b' ? null : 'ps$label',
    geometry: g,
    state: shared.state,
    viewport: [0, 0, 1280, 720, 0, 1],
    vertexResources: S2Resources(
      blocks: {'BufferObject': perFrame, 'BufferScene': shared.scene},
      storage: {'out': shared.ref, 'img': const S2ImageRef('hbao', mip: 1)},
    ),
    pixelResources: S2Resources(
      textures: {
        'Sampler_a': shared.file,
        'Sampler_b': const S2TargetTexture('gbuffer', mips: 3, srgb: true),
        'Sampler_c': shared.constant,
        'Sampler_d': S2BufferTextureRef(shared.ref),
        'Sampler_e': S2BufferTexture(shared.scene, 'R32_FLOAT'),
        'Sampler_f': shared.image,
      },
      samplers: {
        0: shared.sampler,
        3: const S2SamplerState(compare: 'less'),
      },
    ),
    label: label,
    stencilRef: frame,
  );
  return S2FramePlan(
    {
      'gbuffer': const S2TargetSpec(1280, 720, 'R8G8B8A8_UNORM', mips: 3),
      'grid': const S2TargetSpec(16, 8, 'R32_FLOAT', layers: 4, volume: true),
    },
    [
      S2DispatchPlan(
        'skin',
        'cs1',
        [4, 1, 1],
        S2Resources(storage: {'in': S2InlineBuffer(shared.scene)}),
        indirect: shared.ref,
      ),
      S2RenderPassPlan(
        'main',
        [
          const S2Attachment('gbuffer', clear: [0, 0, 0, 1]),
        ],
        const S2Attachment('depth', clearDepth: 1, clearStencil: 0),
        [draw('a', shared.mesh), draw('b', shared.quad)],
      ),
    ],
    buffers: {'skinned': S2BufferSpec(64, initial: shared.scene)},
  );
}

class _Shared {
  final scene = Uint8List.fromList(List.generate(40, (i) => i));
  final ref = const S2BufferRef('skinned', offset: 16, size: 32);
  final file = const S2FileTexture('obj_tree', srgb: true);
  final constant = S2ConstantTexture('R8G8B8A8_UNORM', Uint8List(4));
  final image = S2ConstantTexture(
    'R8G8B8A8_UNORM',
    Uint8List(32),
    width: 4,
    height: 2,
  );
  final sampler = const S2SamplerState(address: ['clamp', 'wrap', 'mirror']);
  final state = const S2DrawState(
    blends: [
      S2Blend(enabled: true, color: ['srcAlpha', 'invSrcAlpha', 'add']),
    ],
    stencil: S2Stencil(func: 'equal', passOp: 'replace'),
    depthBias: -2,
  );
  late final mesh = S2MeshGeometry(
    'obj_tree',
    1,
    30,
    600,
    indirect: ref,
    streams: {0: (ref, 12, 'R32G32B32_FLOAT')},
  );
  final quad = S2InlineGeometry(
    Uint8List(64),
    16,
    const {0: ('R32G32_FLOAT', 0), 1: ('R32G32_FLOAT', 8)},
    4,
    indices: Uint8List(12),
  );
}

void main() {
  test('plans read back equal, frame after frame', () {
    final shared = _Shared();
    final w = S2PlanWriter(), r = S2PlanReader();
    for (var f = 0; f < 100; f++) {
      final plan = _plan(shared, f);
      final extra = [(plan.passes[1] as S2RenderPassPlan).draws.first];
      final (back, draws) = r.read(w.write(plan, extra));
      expect(_json(back), _json(plan));
      expect(_drawsJson(draws), _drawsJson(extra));
    }
    expect(r.read(w.write(null)).$1, isNull);
  });

  test('what the runner keys on stays the same objects', () {
    final shared = _Shared();
    final w = S2PlanWriter(), r = S2PlanReader();
    List<S2DrawPlan> draws(S2FramePlan p) =>
        (p.passes[1] as S2RenderPassPlan).draws;
    final a = draws(r.read(w.write(_plan(shared, 0))).$1!).first;
    final bs = draws(r.read(w.write(_plan(shared, 1))).$1!);
    final b = bs.first;
    final quad = bs.last.geometry as S2InlineGeometry;
    expect(
      quad.registers,
      same(
        (draws(r.read(w.write(_plan(shared, 2))).$1!).last.geometry
                as S2InlineGeometry)
            .registers,
      ),
    );
    expect(
      b.pixelResources.textures['Sampler_c'],
      same(a.pixelResources.textures['Sampler_c']),
    );
    // One block bound by two draws of a frame is one object there too.
    expect(
      bs.last.vertexResources.blocks['BufferObject'],
      same(b.vertexResources.blocks['BufferObject']),
    );
    expect(
      b.pixelResources.textures['Sampler_a'],
      same(a.pixelResources.textures['Sampler_a']),
    );
    expect(b.pixelResources.samplers[0], same(a.pixelResources.samplers[0]));
    expect(
      b.vertexResources.blocks['BufferScene'],
      same(a.vertexResources.blocks['BufferScene']),
    );
    // Made anew each frame: a new block on the reader's side too.
    expect(
      b.vertexResources.blocks['BufferObject'],
      isNot(same(a.vertexResources.blocks['BufferObject'])),
    );
  });

  test('a block changed in place is sent again', () {
    final shared = _Shared();
    final w = S2PlanWriter(), r = S2PlanReader();
    Uint8List scene(S2FramePlan p) => (p.passes[1] as S2RenderPassPlan)
        .draws
        .first
        .vertexResources
        .blocks['BufferScene']!;
    final a = scene(r.read(w.write(_plan(shared, 0))).$1!);
    shared.scene[5] = 99;
    final plan = _plan(shared, 1);
    final back = r.read(w.write(plan)).$1!;
    expect(scene(back)[5], 99);
    expect(scene(back), isNot(same(a)));
    expect(_json(back), _json(plan));
  });

  test('a string crosses once and reads back as one object', () {
    final shared = _Shared();
    final w = S2PlanWriter(), r = S2PlanReader();
    final first = w.write(_plan(shared, 0));
    final a = r.read(first).$1!;
    final next = w.write(_plan(shared, 1));
    final b = r.read(next).$1!;
    expect(first.strings, isNotEmpty);
    expect(next.strings, isEmpty);
    String vertex(S2FramePlan p) =>
        (p.passes[1] as S2RenderPassPlan).draws.first.vertex;
    expect(vertex(b), same(vertex(a)));
    expect(_json(b), _json(_plan(shared, 1)));
  });

  test('the string tables start again together', () {
    final w = S2PlanWriter(), r = S2PlanReader();
    // More distinct strings than the tables hold, a frame's worth at a time.
    var f = 0;
    for (var n = 0; n < s2PlanMaxStrings + 2000; n += 1000, f++) {
      final draws = [
        for (var k = 0; k < 1000; k++)
          S2DrawPlan(
            vertex: 'vs${n + k}',
            pixel: null,
            geometry: _Shared().quad,
            state: const S2DrawState(),
            viewport: const [0, 0, 1, 1, 0, 1],
            vertexResources: S2Resources(),
            pixelResources: S2Resources(),
            label: 'd',
            stencilRef: 0,
          ),
      ];
      final (_, back) = r.read(w.write(null, draws));
      expect(_drawsJson(back), _drawsJson(draws));
    }
  });

  test('unused objects are dropped on both sides and ids reused', () {
    final w = S2PlanWriter(), r = S2PlanReader();
    for (var f = 0; f < 10 * s2PlanKeep; f++) {
      // A new set of shared objects every frame: none is used again.
      final (back, _) = r.read(w.write(_plan(_Shared(), f)));
      expect(back, isNotNull);
    }
    expect(w.tableSize, lessThan(40 * s2PlanKeep));
    expect(r.tableSize, w.tableSize);
    // Still in step after the drops.
    final shared = _Shared();
    for (var f = 0; f < 3; f++) {
      final plan = _plan(shared, f);
      expect(_json(r.read(w.write(plan)).$1), _json(plan));
    }
  });

  // A draw the builder keeps from frame to frame binds the frame's camera by
  // role; the plan gives the role's bytes each frame, and the draw crosses
  // by value twice, then by id, reading back as the same object.
  test('a kept draw crosses once and binds its roles anew', () {
    final role = S2FrameRole('BufferCamera test');
    final kept = S2DrawPlan(
      vertex: 'vs',
      pixel: 'ps',
      geometry: const S2ScreenGeometry(3),
      state: const S2DrawState(),
      viewport: const [0, 0, 1, 1, 0, 1],
      vertexResources: S2Resources(blocks: {'BufferCamera': role.block}),
      pixelResources: S2Resources(),
      label: 'kept',
    );
    final w = S2PlanWriter(), r = S2PlanReader();
    final backs = <S2DrawPlan>[];
    for (var f = 0; f < 5; f++) {
      final camera = Uint8List.fromList([f, 1, 2, 3]);
      final plan = S2FramePlan(
        const {},
        [
          S2RenderPassPlan('main', const [], null, [kept]),
        ],
        frameBlocks: {role.block: camera},
      );
      final m = w.write(plan);
      final (back, _) = r.read(m);
      expect(_json(back), _json(plan));
      final draw = (back!.passes.single as S2RenderPassPlan).draws.single;
      expect(back.block(draw.vertexResources.blocks['BufferCamera']!), camera);
      backs.add(draw);
      if (f >= 2) expect(m.ints.length, lessThan(40), reason: 'sent by id');
    }
    expect(backs[1], isNot(same(backs[0])));
    expect(backs[2], same(backs[1]));
    expect(backs[4], same(backs[1]));
  });

  test('a pass\'s rows cross when they change, and are kept between', () {
    final shared = _Shared();
    final w = S2PlanWriter(), r = S2PlanReader();
    final base = (_plan(shared, 0).passes[1] as S2RenderPassPlan).draws;
    final a = base.first, b = base.last;
    final c = (_plan(shared, 1).passes[1] as S2RenderPassPlan).draws.first;
    S2FramePlan plan(List<int> ids, List<S2DrawPlan> rows) =>
        S2FramePlan(const {}, [
          S2RenderPassPlan('gbuffer', const [], null, [])
            ..rows = S2RowSet(ids, rows),
        ]);
    S2RowSet rowsOf((S2FramePlan?, List<S2DrawPlan>) m) =>
        (m.$1!.passes.single as S2RenderPassPlan).rows!;
    final first = rowsOf(r.read(w.write(plan([1, 2], [a, b]))));
    expect(first.ids, [1, 2]);
    expect(_drawsJson(first.plans), _drawsJson([a, b]));
    // Nothing changed: no draw crosses, and the reader's set is the same.
    final m = w.write(plan([1, 2], [a, b]));
    expect(m.ints.length, lessThan(40));
    expect(rowsOf(r.read(m)), same(first));
    // Row 1 changed, row 2 gone, row 3 new.
    final next = rowsOf(r.read(w.write(plan([1, 3], [c, b]))));
    expect(next.ids, [1, 3]);
    expect(_drawsJson(next.plans), _drawsJson([c, b]));
    // A new writer starts the reader's table afresh.
    final fresh = rowsOf(r.read(S2PlanWriter().write(plan([4], [a]))));
    expect(fresh.ids, [4]);
  });
}
