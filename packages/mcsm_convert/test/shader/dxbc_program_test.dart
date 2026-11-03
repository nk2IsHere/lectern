import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:test/test.dart';

import 'dxbc_asm.dart';

void main() {
  test('decodes signatures, declarations, operands and modifiers', () {
    final a = Asm(DxStage.pixel)
      ..input('TEXCOORD', 1, mask: 3)
      ..input('SV_Position', 2, sv: 1)
      ..output('SV_Target', 0)
      ..dclCb(3, 12)
      ..dclResource(5, DxDim.tex2dArray, 4)
      ..dclTemps(2)
      ..ins(DxOp.add, [
        Asm.r(0, 'xz'),
        Asm.rs(1, 'yxwz', true, true),
        Asm.cbRel(3, 4, 1, 'w'),
      ], sat: true)
      ..ins(
        DxOp.sample,
        [Asm.r(1), Asm.rs(0), Asm.t(5, 'zyxw'), Asm.s(2)],
        ext: [1 | 0xf << 9 | 7 << 13],
      );
    final p = DxProgram.decode(a.build());
    expect(p.stage, DxStage.pixel);
    expect([p.major, p.minor], [5, 0]);
    expect(p.container.inputs.map((e) => '$e'), [
      'TEXCOORD0(r1)',
      'SV_Position0(r2)',
    ]);
    expect(p.container.inputs.first.mask, 3);
    expect(p.container.inputs[1].systemValue, 1);
    final res = p.instructions.firstWhere((i) => i.op == DxOp.dclResource);
    expect(res.control & 0x1f, DxDim.tex2dArray);
    expect(res.extra.single & 0xf, 4);
    final add = p.instructions.firstWhere((i) => i.op == DxOp.add);
    expect(add.saturate, isTrue);
    expect(add.operands[0].mask, 5);
    final src = add.operands[1];
    expect(
      [src.neg, src.abs, src.swizzle],
      [
        true,
        true,
        [1, 0, 3, 2],
      ],
    );
    final cb = add.operands[2];
    expect(cb.indices.map((i) => i.imm), [3, 4]);
    expect(cb.indices[1].rel!.component, 3);
    final smp = p.instructions.firstWhere((i) => i.op == DxOp.sample);
    expect(smp.offsets, [-1, 7, 0]);
    expect(smp.operands[2].swizzle, [2, 1, 0, 3]);
  });

  test('rejects what is not DXBC', () {
    expect(
      () => DxProgram.decode(Asm(DxStage.pixel).build().sublist(4)),
      throwsA(isA<DxbcError>()),
    );
  });
}
