import 'dart:convert';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

void main() {
  const targets = (
    colors: ['R11G11B10_FLOAT', 'R8G8B8A8_UNORM'],
    depth: 'D32S8',
    samples: 1,
  );
  const opaque = DrawState(
    depthFunc: 'equal',
    depthWrite: false,
    blends: [Blend(), Blend()],
  );
  const over = DrawState(
    cull: 'none',
    depthFunc: 'greaterEqual',
    depthWrite: false,
    stencil: Stencil(func: 'equal', readMask: 3),
    blends: [
      Blend(
        enabled: true,
        color: ['srcAlpha', 'invSrcAlpha', 'add'],
        alpha: ['zero', 'zero', 'add'],
      ),
      Blend(writeMask: 7),
    ],
  );
  final lit = PipelineState(
    vertex: 'mesh/mesh_clustered.vert',
    pixel: 'mesh/mesh_lit.BOUNCE_1.frag',
    pulled: true,
    constants: Float32List.fromList([1, 2, 0, 0, 0, 1, 0, 0, 1]),
    buffers: const [],
    state: opaque,
    targets: targets,
  );
  const glass = PipelineState(
    vertex: 'depth/glass.vert',
    pixel: 'depth/glass.frag',
    pulled: false,
    constants: null,
    buffers: [
      (
        stride: 12,
        inputs: [(name: 'position', format: 'float32x3', offset: 0)],
      ),
    ],
    state: over,
    targets: targets,
  );
  final list = PipelineStateList([lit, glass], const ['Bounce'], const [
    (
      off: {},
      scenes: {
        'adv_a': [0, 1],
        'adv_b': [1],
      },
    ),
    (
      off: {'Bounce'},
      scenes: {
        'adv_a': [1],
      },
    ),
  ]);

  test('a list reads back as it was written, with each part once', () {
    final json = jsonEncode(list.toJson());
    final read = PipelineStateList.fromJson(
      (jsonDecode(json) as Map).cast<String, Object?>(),
    );
    expect(jsonEncode(read.toJson()), json);
    expect((read.toJson()['targets']! as List), hasLength(1));
    expect(read.states[0].constants, lit.constants);
    expect(read.states[1].constants, isNull);
    expect(read.states[1].buffers.single.inputs.single.format, 'float32x3');
    expect(read.states[1].state.stencil!.readMask, 3);
    expect(read.states[1].state.blends[1].writeMask, 7);
  });

  test('another version is refused', () {
    expect(
      () => PipelineStateList.fromJson({...list.toJson(), 'version': 0}),
      throwsFormatException,
    );
  });

  test('the options that are off choose the scenes', () {
    expect(list.scenesFor((_) => false)!.keys, ['adv_a', 'adv_b']);
    expect(list.scenesFor((o) => o == 'Bounce')!.keys, ['adv_a']);
  });

  test('the states of the first scenes come first, each once', () {
    const scenes = {
      'a': [0, 1],
      'b': [2, 1],
      'c': [3],
    };
    expect(PipelineStateList.order(scenes), [0, 1, 2, 3]);
    expect(PipelineStateList.order(scenes, first: ['c', 'b', 'x']), [
      3,
      2,
      1,
      0,
    ]);
  });

  test('a constant changes only from the value that is asked for', () {
    expect(lit.withConstant(8, 1, 2).constants![8], 2);
    expect(lit.constants![8], 1);
    expect(lit.withConstant(8, 3, 2), same(lit));
    expect(glass.withConstant(0, 0, 1), same(glass));
  });
}
