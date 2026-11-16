// Platform, render, text, sound, input and boot-time calls whose PC retail
// effect on the logic is fixed or nil.
import 'dart:convert';

import 'package:mcsm_look/mcsm_look.dart' show Text2Params, layoutText;
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show LuaSound;

import '../lua/objects.dart' show symbolOfLua;
import '../scenes/season.dart' show GameExe;
import '../session/session.dart';

// alloc-setup: binds once; its closures are what the scripts call.
void bindMiscApi(LuaContext ctx) {
  final s = ctx.session;
  final b = ctx.api.bind;

  void constant(String name, Object? value) => b(name, (L) {
    L.setTop(0);
    L.push(value);
    return 1;
  });

  // Style: StyleIdleUsePersistentBehavior sets every index persistent,
  // StyleIdleSetPersistentBehavior one (1-based), and
  // StyleIdleSetManualControl manual control, which also makes all
  // persistent (see formats/telltale/engine-api/walking.md, "Persistence
  // and apply").
  // CursorHide(b): only the cursor's drawing (+0xd).
  b('CursorHide', (L) {
    s.controls.cursorHidden = L.arg(1) != null && L.arg(1) != false;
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
    'RenderUseLightsRadiusForDistances',
    'TextRenderEmptyChars',
    'ProjectSetID',
    'Print',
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
  // RandomSeed: the number truncated to 64 bits (x87 fistp with chop; out
  // of range gives 0x8000000000000000), its low 32 bits kept; 0 there seeds
  // from time(NULL), so 2^32 does too. Then Seed(n, 0, 0, 0) and srand(n).
  // The time is never 0, so the exe can't seed the all-zero state that
  // sticks the generator at 0 (see formats/telltale/lua-runtime.md,
  // "Seeding") [ORACLE harness RandomSeed(0)].
  b('RandomSeed', (L) {
    final v = L.toNumber(1) ?? 0;
    final n =
        (v.isFinite && v.abs() < 9223372036854775807.0 ? v.truncate() : 0) &
        0xFFFFFFFF;
    L.setTop(0);
    s.rng.seed(n == 0 ? s.pinnedSeed ?? s.time() : n);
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
    if (old != null && tex != null) t.overrideTexture(old, tex);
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

  // TextGetExtents: (min, max) of the agent's laid-out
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
        e = p.extents(
          p.layout(
            text,
            font,
            imageSize: s.textureSize,
            fontOf: s.season.markupFonts ? s.fontOf : null,
            shrink: s.runtime.engine.rules.textShrinksToFit,
          ),
        );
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
  // TextGetNumLines(agent [, text]): the Text2 object's laid-out lines
  // summed over its pages, or those of [text] laid out in its place; 0
  // without a text object or font. Credits.lua scrolls the closing credits
  // by it (see formats/telltale/engine-api/frame.md, "Boot-time and
  // platform calls (PC retail)").
  b('TextGetNumLines', (L) {
    final a = ctx.toAgent(L.arg(1));
    final given = L.getTop() >= 2 ? L.toStr(2) : null;
    var n = 0;
    if (a != null) {
      s.texts[a]?.resolve();
      final p = Text2Params.read(
        (k) => s.propsOf(a).get(symbolOfLua(k))?.value,
      );
      final font = p.fontFile == null ? null : s.fontOf(p.fontFile!);
      if (font != null) {
        final text = utf8.decode(
          latin1.encode(given ?? s.textOf(a)),
          allowMalformed: true,
        );
        // Every page's lines: Max Lines To Display only splits them.
        n = layoutText(
          text,
          font,
          p.style,
          width: p.width,
          hAlign: p.hAlign,
          vAlign: p.vAlign,
          imageSize: s.textureSize,
          fontOf: s.season.markupFonts ? s.fontOf : null,
        ).lines.length;
      }
    }
    L.setTop(0);
    L.push(n.toDouble());
    return 1;
  });
  constant('TextGetNumPages', 1.0);
  // No SoundData one-shots are in the slice: nothing loads.
  constant('SoundPlay', null);
  // SoundPlayEventByName(name [, volume = 1 [, f = 0 [, agent]]]) (see
  // formats/telltale/engine-api/scenes.md, "SoundPlayEventByName"): plays
  // the FMOD event "event:" .. name
  // (BadlandsTownExcavated.lua's VR overlay sounds, "/107/107 SFX/…") at the
  // volume, from the agent when given, else owned by the topmost shown
  // scene. The exe returns the event's playback controller; ours returns
  // nil (no script reads it).
  b('SoundPlayEventByName', (L) {
    final name = L.toStr(1) ?? '';
    final volume = L.getTop() >= 2 && L.arg(2) is num
        ? (L.arg(2) as num).toDouble()
        : 1.0;
    final a = L.getTop() >= 4 ? ctx.toAgent(L.arg(4)) : null;
    L.setTop(0);
    if (name.isNotEmpty) {
      final event = name.startsWith('event:') ? name : 'event:$name';
      final (wp, _) = a?.world ?? (null, null);
      s.runtime.luaSounds.add(
        LuaSound(
          event,
          volume,
          agent: a?.name,
          position: wp == null ? null : [wp.x, wp.y, wp.z],
        ),
      );
      s.runtime.log.add(s.runtime.time, 'sound', {
        'event': event,
        'state': 'start',
        'agent': a?.name,
      });
    }
    L.push(null);
    return 1;
  });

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

  // Traced in Minecraft2.exe only (formats/s2/bindings.md); on another exe
  // the names keep the bindings above or their stubs.
  final mc2 = ctx.api.tracedIn(GameExe.minecraft2);
  // InputMapperKeyPressed(code): whether the mapper holds the event code as
  // pressed (formats/s2/bindings.md, "Input").
  mc2('InputMapperKeyPressed', (L) {
    final code = (L.toNumber(1) ?? 0).toInt();
    L.setTop(0);
    L.push(s.input.pressedCodes.contains(code));
    return 1;
  });
}
