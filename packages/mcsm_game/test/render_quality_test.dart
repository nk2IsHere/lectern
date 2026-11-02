// Render Quality (formats/telltale/visual/post.md, "Render Quality"): S1
// keeps it in the prefs ("Render Quality", 1–9, 7 in project_settings.prop);
// Project.lua passes it to RenderSetCurQualityLevel once per process, which
// picks the exe's level (ftol(n) < 7 → 1, else 0). The player's control
// writes the pref, saves the prefs (SavePrefs) and applies the level;
// --render-quality pins the value without touching the prefs.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

void main() {
  test('RenderSetCurQualityLevel / RenderGetCurQualityLevel as the exe has '
      'them', () {
    final f = SessionFixture();
    addTearDown(f.close);
    expect(f.session.display.renderQuality, 0);
    for (final (v, level, get) in [
      ('6', 1, '1'),
      ('7', 0, '9'),
      ('6.9', 1, '1'),
      ('9.5', 0, '9'),
      ('1', 1, '1'),
      ('-1', 1, '1'),
    ]) {
      f.run('RenderSetCurQualityLevel($v) rec(RenderGetCurQualityLevel())');
      expect(f.session.display.renderQuality, level, reason: v);
      expect(f.out.last, get, reason: v);
    }
  });

  test('a pin replaces what Lua passes', () {
    final f = SessionFixture();
    addTearDown(f.close);
    f.session.display.renderQualityPin = 3;
    f.run('RenderSetCurQualityLevel(9)');
    expect(f.session.display.renderQuality, 1);
  });

  test('the control writes the pref, saves the prefs and applies; a new '
      'session on the store reads it back', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_rq');
    addTearDown(() => dir.deleteSync(recursive: true));
    final a = SessionFixture(store: UserStore(dir.path));
    addTearDown(a.close);
    expect(a.session.renderQualityPref, 7);
    a.session.changeRenderQuality(5);
    expect(a.session.display.renderQuality, 1);
    expect(a.session.renderQualityPref, 5);
    final saved = File('${dir.path}/props/prefs.prop.json');
    expect(saved.existsSync(), isTrue);
    final b = SessionFixture(store: UserStore(dir.path));
    addTearDown(b.close);
    expect(b.session.renderQualityPref, 5);
    b.run('rec(GetPreferences()["Render Quality"])');
    expect(b.out.last, '5');
    // What Project.lua does with it at boot.
    b.run('RenderSetCurQualityLevel(GetPreferences()["Render Quality"])');
    expect(b.session.display.renderQuality, 1);
  });

  test('without a store (--saves=off, captures) nothing is written', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_rq');
    addTearDown(() => dir.deleteSync(recursive: true));
    final a = SessionFixture();
    addTearDown(a.close);
    a.session.changeRenderQuality(4);
    expect(a.session.display.renderQuality, 1);
    expect(dir.listSync(), isEmpty);
    // A read-only store (a replay's snapshot) writes nothing either.
    final ro = SessionFixture(store: UserStore(dir.path, writable: false));
    addTearDown(ro.close);
    ro.session.changeRenderQuality(4);
    expect(dir.listSync(), isEmpty);
  });

  test('SavePrefs (Settings_Commit) writes the prefs; the debug god mode\'s '
      'own pref stays out', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_rq');
    addTearDown(() => dir.deleteSync(recursive: true));
    final a = SessionFixture(store: UserStore(dir.path));
    addTearDown(a.close);
    a.session.godMode = true;
    a.tick();
    a.run('''
      local prefs = GetPreferences()
      PropertyCreate(prefs, "Mcsm Test Pref", "float", 2)
      rec(tostring(PropertyGet(prefs, "Enable God Mode")), SavePrefs())
    ''');
    expect(a.out.last, 'true true');
    final j =
        jsonDecode(File('${dir.path}/props/prefs.prop.json').readAsStringSync())
            as Map;
    final keys = [
      for (final p in (j['set'] as Map)['props'] as List)
        ((p as Map)['key'] as Map)[r'$sym'],
    ];
    String hex(int v) => v.toUnsigned(64).toRadixString(16).padLeft(16, '0');
    expect(keys, contains(hex(symbolOfLua('Mcsm Test Pref'))));
    expect(keys, isNot(contains(hex(symbolOfLua('Enable God Mode')))));
  });
}
