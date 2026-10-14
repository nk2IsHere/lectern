// Platform, render, text, sound, input and boot-time calls whose PC retail
// effect on the logic is fixed or nil (REPORT-api-engine §D, §F;
// REPORT-engine Q8; REPORT-api-dialog §D).
import 'dart:convert';

import 'package:mcsm_look/mcsm_look.dart' show Text2Params;
import 'package:mcsm_lua/mcsm_lua.dart';

import '../lua/objects.dart' show symbolOfLua;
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

  // The Shader* texture calls (docs/formats/visual.md): one agent's slot-0
  // texture instances; a texture argument is a name or a handle table.
  String? texture(LuaThread L, int i) =>
      ctx.objects.handleOf(L.arg(i))?.file ?? L.toStr(i);
  void shader(String name, void Function(TextureOverrides t, LuaThread L) f) =>
      b(name, (L) {
        final a = ctx.toAgent(L.arg(1));
        if (a != null) {
          f(s.textureOverrides(a), L);
          s.textureOverrideVersion++;
        }
        L.setTop(0);
        return 0;
      });
  shader('ShaderOverrideTexture', (t, L) {
    final old = texture(L, 2), tex = texture(L, 3);
    if (old != null && tex != null) t.override(old, tex);
  });
  shader('ShaderOverrideAllTextures', (t, L) {
    if (texture(L, 2) case final tex?) t.overrideAll(tex);
  });
  shader('ShaderRestoreAllTextures', (t, L) => t.restoreAll());
  shader('ShaderHideTexture', (t, L) {
    if (texture(L, 2) case final tex?) {
      t.hide(tex, L.arg(3) != null && L.arg(3) != false);
    }
  });

  // TextGetExtents (0x732f00 → 0x6d2670): (min, max) of the agent's laid-out
  // text, × Non-Proportional · Text Scale (/ PPWU for WorldXYZ); the layout
  // resolves a pending dialog text synchronously. Zeros without a text
  // object or font (the exe's fallback).
  b('TextGetExtents', (L) {
    final a = ctx.toAgent(L.arg(1));
    var e = (minX: 0.0, minY: 0.0, maxX: 0.0, maxY: 0.0);
    if (a != null) {
      s.texts[a]?.resolve();
      final p = Text2Params.read(
        (k) => s.propsOf(a).get(symbolOfLua(k))?.value,
      );
      final font = p.fontFile == null ? null : s.fontOf(p.fontFile!);
      if (font != null) {
        // Lua strings are bytes: the text is UTF-8.
        final text = utf8.decode(
          latin1.encode(s.textOf(a)),
          allowMalformed: true,
        );
        e = p.extents(p.layout(text, font));
      }
    }
    L.setTop(0);
    L.push(
      LuaTable()
        ..set('x', f32(e.minX))
        ..set('y', f32(e.minY)),
    );
    L.push(
      LuaTable()
        ..set('x', f32(e.maxX))
        ..set('y', f32(e.maxY)),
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
