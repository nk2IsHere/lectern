import 'package:test/test.dart';

import 'support/session_fixture.dart';

void main() {
  late SessionFixture f;
  setUp(() => f = SessionFixture());
  tearDown(() => f.close());

  // EventLog_TruncateAtSave / _TruncateEpisode (EventLog.lua), run by a
  // death's checkpoint reload: DeleteAllEventsAfterEvent(estore, event,
  // value[, bool]) (0x7788b0) truncates the on-disk store and returns
  // nothing (lua_settop 0).
  test('DeleteAllEventsAfterEvent is bound and returns nothing', () {
    f.run('''
      rec(select("#", DeleteAllEventsAfterEvent("x.estore", "Save Serial", 3)))
      rec(select("#", DeleteAllEventsAfterEvent("x.estore", "Begin Episode", 1, true)))
    ''');
    expect(f.out, ['0', '0']);
    expect(f.log.where((l) => l.contains('not implemented')), isEmpty);
  });
}
