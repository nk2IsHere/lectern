import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

final reg = MetaTypeRegistry.s1;

Object? rt(String type, Object? v) {
  final bytes = (MetaWriter(reg)..write(type, v)).takeBytes();
  final r = MetaReader(bytes, reg);
  final back = r.read(type);
  expect(r.pos, bytes.length);
  expect((MetaWriter(reg)..write(type, back)).takeBytes(), bytes);
  return back;
}

MetaPropertySet emptyPs() => MetaPropertySet(2, 0x100, const [], const []);

void main() {
  test('DlgObjectProps with user + tool property sets', () {
    final o =
        rt(
              'DlgObjectProps',
              MetaObject(
                'DlgObjectProps',
                fields: {'mFlags': 5},
                extra: {'user': emptyPs(), 'tool': emptyPs()},
              ),
            )
            as MetaObject;
    expect(o.extra.keys, ['user', 'tool']);
  });

  test('DlgVisibilityConditions with a Rule', () {
    MetaObject group() => MetaObject(
      'LogicGroup',
      fields: {
        'mOperator': 0,
        'mItems': MetaMap([]),
        'mLogicGroups': <Object?>[],
        'mGroupOperator': 0,
        'mType': 0,
        'mName': '',
      },
    );
    final v =
        rt(
              'DlgVisibilityConditions',
              MetaObject(
                'DlgVisibilityConditions',
                fields: {
                  'mbDiesOff': false,
                  'mFlags': 1,
                  'mDownstreamVisCond': MetaObject(
                    'DlgDownstreamVisibilityConditions',
                    fields: {'mNodeTypeFlags': 0, 'mMaxNumNodeEvals': 0},
                  ),
                  'mScriptVisCond': 'IsFemale()',
                },
                extra: {
                  'rule': MetaObject(
                    'Rule',
                    fields: {
                      'mName': '',
                      'mRuntimePropName': '',
                      'mFlags': 0,
                      'mConditions': group(),
                      'mActions': group(),
                      'mElse': group(),
                      'mAgentCategory': '',
                    },
                  ),
                },
              ),
            )
            as MetaObject;
    expect((v.extra['rule'] as MetaObject).type, 'Rule');
  });

  test(
    'DlgChildSet polymorphic list (empty)',
    () => rt('DlgChildSet', <MetaObject>[]),
  );
}
