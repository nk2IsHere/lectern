// ChoreGetAgentNames(chore): the chore's agent names as an array from 1
// (ChoreGetAgents counts the same names from 0); nil for no chore.
// [ORACLE2 ep201 Sea Temple Interior]
import 'package:test/test.dart';

import 'support/session_fixture.dart';

void main() {
  test('names from 1, by file name; nil for a missing chore and for nil', () {
    final f = SessionFixture();
    addTearDown(f.close);
    f.run('''
      local t = ChoreGetAgentNames("long.chore")
      local a = ChoreGetAgents("long.chore")
      rec(type(t), tostring(#t), tostring(t[0]), tostring(t[1]),
        tostring(a[0]),
        tostring(ChoreGetAgentNames("no_such.chore")),
        tostring(ChoreGetAgentNames(nil)))
    ''');
    expect(f.out.last, 'table 1 nil Hero Hero nil nil');
  });
}
