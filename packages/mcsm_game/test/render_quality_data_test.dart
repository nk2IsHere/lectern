@Tags(['slicedata'])
library;

// S1's own Project.lua sets the level from the prefs at boot: the slice's
// project_settings.prop gives 7 (the top level), a stored pref below 7 the
// lower one.
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/slice.dart';

void main() {
  test('Project.lua: Render Quality 7 from project_settings.prop → level 0; '
      'a stored 6 → level 1; a pin wins over the prefs', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_rq');
    addTearDown(() => dir.deleteSync(recursive: true));
    final a = GameSession(
      slicePath,
      timeSeed: fixedTimeSeed,
      store: UserStore(dir.path),
    )..boot();
    expect(a.renderQualityPref, 7);
    expect(a.apiCalls['RenderSetCurQualityLevel'], 1);
    expect(a.display.renderQuality, 0);
    a.changeRenderQuality(6);
    final b = GameSession(
      slicePath,
      timeSeed: fixedTimeSeed,
      store: UserStore(dir.path),
    )..boot();
    expect(b.renderQualityPref, 6);
    expect(b.display.renderQuality, 1);
    final c =
        GameSession(
            slicePath,
            timeSeed: fixedTimeSeed,
            store: UserStore(dir.path),
          )
          ..display.renderQualityPin = 9
          ..boot();
    expect(c.renderQualityPref, 6);
    expect(c.display.renderQuality, 0);
  }, skip: sliceSkip);
}
