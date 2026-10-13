// Platform, render, text, sound, input and boot-time calls whose PC retail
// effect on the logic is fixed or nil (REPORT-api-engine §D, §F;
// REPORT-engine Q8; REPORT-api-dialog §D).
import 'package:mcsm_lua/mcsm_lua.dart';

import '../session.dart';

void bindMiscApi(LuaContext ctx) {
  final s = ctx.session;
  final b = ctx.api.bind;

  void constant(String name, Object? value) => b(name, (L) {
    L.setTop(0);
    L.push(value);
    return 1;
  });

  // Style (REPORT-style Q3): 0x78beb0 sets every index persistent;
  // 0x78bee0 one (1-based); 0x78bf30 manual control, which also makes all
  // persistent.
  // CursorHide(b) (REPORT-input): only the cursor's drawing (+0xd).
  b('CursorHide', (L) {
    s.cursorHidden = L.arg(1) != null && L.arg(1) != false;
    L.setTop(0);
    return 0;
  });
  b('StyleIdleUsePersistentBehavior', (L) {
    s.style.persistent.fillRange(0, 5, true);
    L.setTop(0);
    return 0;
  });
  b('StyleIdleSetPersistentBehavior', (L) {
    final i = (L.toNumber(1) ?? 0).truncate();
    if (i >= 1 && i <= 5) {
      s.style.persistent[i - 1] = L.arg(2) != null && L.arg(2) != false;
    }
    L.setTop(0);
    return 0;
  });
  b('StyleIdleSetManualControl', (L) {
    s.style.manual = L.arg(1) != null && L.arg(1) != false;
    if (s.style.manual) s.style.persistent.fillRange(0, 5, true);
    L.setTop(0);
    return 0;
  });

  /// Bound so the coverage report counts them; nothing to do headless.
  void noop(String name) => b(name, (L) {
    L.setTop(0);
    return 0;
  });

  constant('IsToolBuild', false);
  constant('IsRunningFromMaya', false);
  constant('GetUserSystemLanguage', 'english');
  for (final n in [
    'NoteAddCategory',
    'StartExternalPlatforms',
    'OverlayShowLoadingScreen',
    'RenderForce_16_by_9_AspectRatio',
    'RenderUseLightsRadiusForDistances',
    'TextRenderEmptyChars',
    'ProjectSetID',
    'Print',
    'CreateEventLogEvent',
    'PlatformReportIncrementChoiceMade',
    'TextAdvancePage',
    'ScenePreload',
    'ShaderOverrideAllTextures',
    'ShaderOverrideTexture',
    'ShaderRestoreAllTextures',
    'ShaderHideTexture',
    'ShaderSetLightGroup',
    'LightAddGroup',
    'LightRemoveGroup',
    'OverlayShow',
  ]) {
    noop(n);
  }
  // WalkAnimatorUse*: no settop, so they return their own arguments.
  for (final n in [
    'WalkAnimatorUsePrioritiesVer2',
    'WalkAnimatorUseCurrentPriorities',
  ]) {
    b(n, (L) {
      if (n == 'WalkAnimatorUsePrioritiesVer2') s.walkPrioritiesVer2 = true;
      return L.getTop();
    });
  }
  // RandomSeed (0x74e880): truncated; 0 seeds from time(NULL).
  b('RandomSeed', (L) {
    final n = (L.toNumber(1) ?? 0).truncate();
    L.setTop(0);
    s.rng.seed(n == 0 ? s.time() : n);
    return 0;
  });
  b('GameSetName', (L) {
    s.gameName = L.toStr(1) ?? '';
    L.setTop(0);
    return 0;
  });
  b('GameGetName', (L) {
    L.setTop(0);
    L.push(s.gameName);
    return 1;
  });
  b('Color', (L) {
    double c(int i) => f32(L.toNumber(i) ?? 0);
    final t = LuaTable()
      ..set('r', c(1))
      ..set('g', c(2))
      ..set('b', c(3))
      ..set('a', c(4));
    L.setTop(0);
    L.push(t);
    return 1;
  });

  // Text metrics (Q8): the exe's own fallbacks.
  b('TextGetExtents', (L) {
    // The layout resolves a pending dialog text synchronously (0x6d2670).
    final a = ctx.toAgent(L.arg(1));
    if (a != null) s.texts[a]?.resolve();
    L.setTop(0);
    L.push(
      LuaTable()
        ..set('x', 0.0)
        ..set('y', 0.0),
    );
    L.push(
      LuaTable()
        ..set('x', 0.0)
        ..set('y', 0.0),
    );
    return 2;
  });
  for (final n in ['TextGetWidth', 'TextGetHeight', 'TextGetLineHeight']) {
    constant(n, 0.0);
  }
  for (final n in ['TextGetNumLines', 'TextGetNumPages']) {
    constant(n, 1.0);
  }
  // No SoundData one-shots are in the slice: nothing loads.
  constant('SoundPlay', null);

  // Input maps (headless: activation state only).
  String imap(LuaThread L) {
    final h = ctx.objects.handleOf(L.arg(1));
    final n = h?.file ?? L.toStr(1) ?? '';
    return n.toLowerCase().endsWith('.imap') ? n : '$n.imap';
  }

  b('InputMapperActivate', (L) {
    final on = L.getTop() < 2 || (L.arg(2) != null && L.arg(2) != false);
    s.input.setActive(imap(L), on);
    L.setTop(0);
    return 0;
  });
  b('InputMapperDeactivate', (L) {
    s.input.setActive(imap(L), false);
    L.setTop(0);
    return 0;
  });
  b('InputMapperDeactivateAll', (L) {
    s.input.deactivateAll();
    return 0;
  });
}
