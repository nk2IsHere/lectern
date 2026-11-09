import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

S2DrawPlan _draw(int ref, S2Stencil? stencil) => S2DrawPlan(
  vertex: 'v',
  pixel: 'p',
  geometry: const S2ScreenGeometry(3),
  state: S2DrawState(stencil: stencil),
  viewport: const [0, 0, 1, 1, 0, 1],
  vertexResources: S2Resources(),
  pixelResources: S2Resources(),
  stencilRef: ref,
);

/// The G-buffer's stencil test. [ORACLE2 ep201 recap, cs_Enter_16 49.277 s]
const _gbuffer = S2Stencil(passOp: 'replace', readMask: 0, writeMask: 0x7f);

List<int> _held(S2StencilValues v) => [
  for (final (i, x) in v.held().indexed)
    if (x != 0) i,
];

void main() {
  test('the G-buffer leaves 0, 1 (environment-lit) and 3 (key-lit)', () {
    final v = S2StencilValues()..reset(0);
    for (final ref in [3, 1, 3, 3, 1]) {
      v.write(_draw(ref, _gbuffer));
    }
    expect(_held(v), [0, 1, 3]);
    expect(v.stale, isTrue);
  });

  test('writes under different masks combine', () {
    final v = S2StencilValues()
      ..reset(0)
      ..write(_draw(1, const S2Stencil(passOp: 'replace', writeMask: 1)))
      ..write(_draw(0x82, const S2Stencil(passOp: 'replace', writeMask: 0x80)));
    expect(_held(v), [0, 1, 0x80, 0x81]);
  });

  test('tests and keeps write nothing; a clear starts over', () {
    final v = S2StencilValues()
      ..reset(0)
      ..write(_draw(1, const S2Stencil(func: 'equal', writeMask: 0)))
      ..write(_draw(5, null));
    expect(_held(v), [0]);
    v
      ..write(_draw(3, _gbuffer))
      ..reset(2);
    expect(_held(v), [2]);
  });

  test("a plan's stencil test survives its JSON form", () {
    final plan = S2FramePlan({}, [
      S2RenderPassPlan('gbuffer', const [], null, [
        _draw(3, _gbuffer),
        _draw(0, null),
      ]),
    ]);
    final blobs = <String, Uint8List>{};
    var n = 0;
    String put(Uint8List b) {
      final name = 'b${n++}';
      blobs[name] = b;
      return name;
    }

    final json = planToJson(plan, put);
    final back = planFromJson(json, (name) => blobs[name]!);
    final draws = (back.passes.single as S2RenderPassPlan).draws;
    final st = draws[0].state.stencil!;
    expect(
      [st.func, st.passOp, st.readMask, st.writeMask],
      ['always', 'replace', 0, 0x7f],
    );
    expect(draws[0].stencilRef, 3);
    expect(draws[1].state.stencil, isNull);
  });
}
