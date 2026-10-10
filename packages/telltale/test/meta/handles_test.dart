import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  test('handleCrcs walks objects, lists, maps, property sets; skips 0', () {
    final v = MetaObject(
      'X',
      fields: {
        'a': const MetaHandle(11),
        'b': [const MetaHandleBase(12, 99), const MetaHandle(0)],
        'm': MetaMap([
          (
            const MetaSymbol(5),
            MetaObject('Y', fields: {'h': const MetaHandle(13)}),
          ),
        ]),
        'p': MetaPropertySet(
          2,
          0,
          [14],
          [
            MetaPropGroup('Handle<Chore>', [(1, const MetaHandle(15))]),
          ],
        ),
      },
      extra: {'e': const MetaHandle(16)},
    );
    expect(handleCrcs(v), {11, 12, 13, 14, 15, 16});
  });
}
