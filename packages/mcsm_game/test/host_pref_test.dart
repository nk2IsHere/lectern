// The F1 panel's graphics choices (GameSession.hostPref): written to the
// game's prefs as S2's Options menu writes its toggles, removed again for
// the default, and kept by a route as host changes the replay makes again.
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

void main() {
  test('a pref the player sets reads back in Lua and replays', () {
    final f = SessionFixture();
    addTearDown(f.close);
    const key = 'Render - DOF Quality';
    final changes = <Object>[];
    f.session.onHostChange = (c) => changes.add(c.toJson());
    applyInput(f.session, [const PrefOp(key, 1)]);
    f.run('rec(PropertyGet(GetPreferences(), "$key"))');
    expect(f.out.last, '1');
    expect(f.session.prefs.own(symbolOfLua(key))?.value, 1);
    applyInput(f.session, [const PrefOp(key, null)]);
    expect(f.session.prefs.own(symbolOfLua(key)), isNull);
    expect(changes, [
      {'pref': key, 'value': 1},
      {'pref': key, 'value': null},
    ]);
    HostChange.apply(f.session, {'pref': key, 'value': 3});
    expect(f.session.prefs.own(symbolOfLua(key))?.value, 3);
  });
}
