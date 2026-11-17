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

  test('a pref the prefs hold as an enum takes the number', () {
    // S2's prefs inherit "Render - HBAO Platform Preset" as an
    // EnumHBAOPreset from project_render_system.prop: a host change (and
    // the Options menu's PropertySet) sets its value.
    final f = SessionFixture();
    addTearDown(f.close);
    const key = 'Render - HBAO Platform Preset';
    f.session.prefs.setLocal(symbolOfLua(key), 'EnumHBAOPreset', {
      r'$type': 'EnumHBAOPreset',
      'mVal': 0,
      'Baseclass_EnumBase': null,
    });
    HostChange.apply(f.session, {'pref': key, 'value': 7});
    expect(f.session.prefs.own(symbolOfLua(key))?.value, {
      r'$type': 'EnumHBAOPreset',
      'mVal': 7,
      'Baseclass_EnumBase': null,
    });
    f.run('rec(PropertyGet(GetPreferences(), "$key"))');
    expect(f.out.last, '7');
  });
}
