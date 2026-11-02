import 'package:mcsm_tool/src/slice/slice_choice_logs.dart';
import 'package:mcsm_tool/src/slice/slice_season.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  test('S1: the traced Jesse voice sets and choice log names', () {
    final s1 = SliceSeason.of(GameProfile.s1);
    expect(s1.jesseMaleSets(103), [
      'JesseMale',
      'JesseMale103',
      'JesseMaleChores103',
    ]);
    expect(s1.jesseMaleSets(null), ['JesseMale']);
    expect(generatedChoiceLogs(103, (n) => n, prefix: s1.choiceLogPrefix!), [
      'generatedLog101A.estore',
      'generatedLog101B.estore',
      'generatedLog102A.estore',
      'generatedLog102B.estore',
    ]);
  });

  test('S2: empty until its Lua is traced', () {
    final s2 = SliceSeason.of(GameProfile.s2);
    expect(s2.jesseMaleSets(201), isEmpty);
    expect(s2.choiceLogPrefix, isNull);
  });
}
