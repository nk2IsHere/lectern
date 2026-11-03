import 'package:mcsm_tool/src/slice/slice_job.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  final mat = MetaObject('T3MaterialData');
  MetaPropertySet set(List<MetaPropGroup> groups) =>
      MetaPropertySet(2, 0, const [], groups);

  test('a prop\'s own T3MaterialData values', () {
    final found = materialValues(
      set([
        MetaPropGroup('T3MaterialData', [(7, mat)]),
        MetaPropGroup('float', [(8, 1.0)]),
      ]),
    );
    expect(found, [(null, 7, mat)]);
  });

  test('an S2 mesh\'s embedded materials, named by their resource', () {
    final mesh = MetaObject(
      'D3DMesh',
      extra: {
        'internalResources': [
          (
            const MetaSymbol(0x1234),
            'PropertySet',
            set([
              MetaPropGroup('T3MaterialData', [(9, mat)]),
            ]),
          ),
        ],
      },
    );
    expect(materialValues(mesh), [(hex64(0x1234), 9, mat)]);
  });

  test('nothing in a file without materials', () {
    expect(
      materialValues(
        set([
          MetaPropGroup('int32', [(1, 2)]),
        ]),
      ),
      isEmpty,
    );
  });
}
