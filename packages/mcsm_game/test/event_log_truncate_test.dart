import 'package:test/test.dart';

import 'support/session_fixture.dart';

void main() {
  late SessionFixture f;
  setUp(() => f = SessionFixture());
  tearDown(() => f.close());

  // EventLog_TruncateAtSave / _TruncateEpisode (EventLog.lua), run by a
  // death's checkpoint reload: DeleteAllEventsAfterEvent(estore, event,
  // value[, bool]) truncates the on-disk store and returns nothing (see
  // formats/telltale/engine-api/saves.md, "Event logs").
  test('DeleteAllEventsAfterEvent is bound and returns nothing', () {
    f.run('''
      rec(select("#", DeleteAllEventsAfterEvent("x.estore", "Save Serial", 3)))
      rec(select("#", DeleteAllEventsAfterEvent("x.estore", "Begin Episode", 1, true)))
    ''');
    expect(f.out, ['0', '0']);
    expect(f.log.where((l) => l.contains('not implemented')), isEmpty);
  });
}
