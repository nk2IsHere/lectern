import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  test("a dialog's object user props name the files Lua reads from them", () {
    MetaObject props(MetaPropertySet? user) => MetaObject(
      'DlgObjectProps',
      fields: {'mFlags': 1},
      extra: {'user': ?user},
    );
    final dlog = MetaObject(
      'Dlg',
      fields: {
        'mNodes': [
          props(
            MetaPropertySet(2, 0, const [], [
              MetaPropGroup('String', [
                (1, 'ui_seasonStats_petraB_idle.chore'),
                (2, ''),
              ]),
              MetaPropGroup('int', [(3, 4)]),
            ]),
          ),
          props(null),
        ],
      },
    );
    expect(dlogUserPropStrings(dlog), ['ui_seasonStats_petraB_idle.chore']);
  });
}
