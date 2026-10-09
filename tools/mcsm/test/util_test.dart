import 'package:mcsm_tool/src/util.dart';
import 'package:test/test.dart';

void main() {
  test('globToRegExp', () {
    final r = globToRegExp('*.D3DTX');
    expect(r.hasMatch('obj_x.d3dtx'), isTrue);
    expect(r.hasMatch('obj_x.d3dtx.bak'), isFalse);
    expect(globToRegExp('a?c.lua').hasMatch('abc.lua'), isTrue);
    expect(globToRegExp('a.b').hasMatch('axb'), isFalse);
  });
  test('safeFileName replaces exFAT-invalid characters', () {
    expect(safeFileName('a:b*c?.txt'), 'a_b_c_.txt');
    expect(safeFileName('fine.prop'), 'fine.prop');
  });
  test('runPool preserves order and runs everything', () async {
    final out = await runPool([3, 1, 2], 2, (int x) async {
      await Future<void>.delayed(Duration(milliseconds: x));
      return x * 10;
    });
    expect(out, [30, 10, 20]);
  });
}
