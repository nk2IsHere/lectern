// The rest of the engine API the treehouse path calls:
// the render-skip counter, saves and bundles, event logs, symbol and type
// helpers, chore lengths, dialog helpers, pathing without walk boxes, and the
// PC platform's fixed answers.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_flow/mcsm_flow.dart'
    show ExchangeNode, TextNode, u64Decimal;
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show Controller;
import 'package:prismarine_math/libm.dart' as libm;

import '../input/input.dart';
import '../lua/objects.dart';
import '../scenes/scenes.dart';
import '../session/session.dart';
import '../util/math3d.dart';
import '../walk/nav_cam.dart' show navCamModes;
import 'chores.dart' show choreFileOf;
import 'math.dart' show luaToVec;

// alloc-setup: binds once; its closures are what the scripts call.
void bindRestApi(LuaContext ctx) {
  final s = ctx.session;
  final o = ctx.objects;
  final b = ctx.api.bind;

  void constant(String name, Object? value) => b(name, (L) {
    L.setTop(0);
    L.push(value);
    return 1;
  });
  void noop(String name) => b(name, (L) {
    L.setTop(0);
    return 0;
  });

  // --- The render-skip counter (see formats/telltale/engine-api/saves.md,
  // "The render-skip counter") ------------------------------------------------
  b('RenderDelay', (L) {
    final n = (L.toNumber(1) ?? 0).truncate();
    L.setTop(0);
    s.render.hold(n);
    return 0;
  });
  b('RenderIsRendering', (L) {
    L.setTop(0);
    L.push(!s.render.held);
    return 1;
  });

  // --- Saves -----------------------------------------------------------------
  b('SaveLoadPreSave', (L) {
    s.beginSave();
    L.setTop(0);
    return 0;
  });
  b('SaveLoadPostSave', (L) {
    L.setTop(0);
    s.endSave();
    return 0;
  });
  b('SetSaveFinishedCallback', (L) {
    s.saveFinished = L.toStr(1) ?? '';
    L.setTop(0);
    return 0;
  });
  String bundleName(Object? v) {
    final h = o.handleOf(v);
    final n = h?.file ?? (v is String ? v : '');
    return (n.toLowerCase().endsWith('.bundle') ? n : '$n.bundle')
        .toLowerCase();
  }

  // SaveGameToBundle, LoadGame and the bundle listing: saveload.dart.
  b('BundleCreateResource', (L) {
    final parent = bundleName(L.arg(1));
    final bundle = s.resources.bundles[parent];
    final name = L.toStr(2) ?? '';
    L.setTop(0);
    final lower = name.toLowerCase();
    if (bundle == null || name.isEmpty) {
      L.push(null);
      return 1;
    }
    if (lower.endsWith('.bundle')) {
      s.resources.bundles.putIfAbsent(lower, () => {});
      s.resources.bundleChildren.putIfAbsent(parent, () => {}).add(lower);
      L.push(o.handleTable(o.handleRef(symbolOfLua(name), name)));
      return 1;
    }
    if (!lower.endsWith('.prop')) {
      L.push(null);
      return 1;
    }
    final set = bundle.putIfAbsent(
      name,
      () => s.runtime.props.detached('bundle:${bundleName(L.arg(1))}/$name'),
    );
    L.push(ctx.propSetTable(set));
    return 1;
  });

  // --- Symbols and types -----------------------------------------------------
  b('CRCToSymbol', (L) {
    final text = (L.toStr(1) ?? '').trimLeft();
    L.setTop(0);
    final m = RegExp(r'^[+-]?\d+').firstMatch(text);
    var v = m == null ? BigInt.zero : BigInt.parse(m[0]!);
    if (v > BigInt.parse('18446744073709551615')) {
      v = BigInt.parse('18446744073709551615');
    }
    L.push(o.symbols.push(v.toUnsigned(64).toSigned(64).toInt()));
    return 1;
  });
  b('SymbolStringCompare', (L) {
    final a = o.symbols.luaToSymbol(L.arg(1));
    final t = L.arg(2) is String ? L.arg(2) as String : '';
    L.setTop(0);
    L.push(a == symbolOfLua(t));
    return 1;
  });
  b('TypeName', (L) {
    if (L.getTop() == 0) {
      L.push('');
      return 1;
    }
    final v = L.arg(1);
    final obj = o.cache.objectOf(v);
    L.setTop(0);
    L.push(switch (v) {
      null => 'nil',
      bool() => 'boolean',
      double() => 'number',
      String() => 'string',
      LuaFunction() => 'function',
      LuaThread() => 'thread',
      LuaUserdata() => 'userdata',
      LuaTable() => switch (obj) {
        GameAgent() => 'Agent',
        Controller() => 'PlaybackController',
        HandleRef(:final ext) => 'Handle<${_typeOfExt(ext)}>',
        null => 'table',
        _ => 'ContainerInterface',
      },
      _ => 'userdata',
    });
    return 1;
  });

  // --- Chores and controllers ----------------------------------------------
  b('ChoreGetLength', (L) {
    final file = choreFileOf(ctx, L.arg(1));
    L.setTop(0);
    L.push((file == null ? null : s.slice.chore(file))?.length ?? 0.0);
    return 1;
  });
  for (final name in ['ChoreGetMasterCut', 'ChoreGetBaseChore']) {
    b(name, (L) {
      final file = choreFileOf(ctx, L.arg(1));
      final d = file == null ? null : s.slice.chore(file);
      L.setTop(0);
      if (d == null) {
        L.push(null);
        return 1;
      }
      // The master cut is the chore itself unless a resource embeds one; a
      // master cut's base chore is its file [ORACLE ep106
      // freerun_tilingStageOne].
      final cutName = name == 'ChoreGetMasterCut'
          ? d.masterCut.$1.name
          : s.slice.masterCutOwner(file!) ?? file;
      final shown = cutName.toLowerCase().endsWith('.chore') ? cutName : file!;
      L.push(o.handleTable(o.handleRef(symbolOfLua(shown), shown)));
      return 1;
    });
  }
  // ChoreGetPropertyKeysAsStrings (see formats/telltale/engine-api/
  // combat.md, "Struggles, QTEs and the end of a slice"): the chore agent's
  // property resource
  // (the resource named like the agent), the first control named
  // [propertyName]; per key its time, tangent mode and value as a string, at
  // 3i+1…3i+3; nil without keys, agent, resource or control.
  b('ChoreGetPropertyKeysAsStrings', (L) {
    final file = choreFileOf(ctx, L.arg(1));
    final agent = L.arg(2) is String ? L.arg(2) as String : null;
    final prop = L.arg(3) is String ? L.arg(3) as String : null;
    L.setTop(0);
    final d = file == null ? null : s.slice.chore(file);
    if (d == null || agent == null || prop == null) {
      L.push(null);
      return 1;
    }
    final low = agent.toLowerCase();
    final agentSym = hex64(symbolOfLua(agent));
    final hasAgent = d.agents.any((a) => a.name.toLowerCase() == low);
    final res = !hasAgent
        ? null
        : d.resources
              .where(
                (r) =>
                    r.name?.toLowerCase() == low ||
                    r.nameCrc.toLowerCase() == agentSym,
              )
              .firstOrNull;
    final propSym = hex64(symbolOfLua(prop));
    final ctl = res?.controls.values
        .where((c) => c.name == prop || c.crc.toLowerCase() == propSym)
        .firstOrNull;
    final keys = ctl?.values;
    if (keys == null || keys.isEmpty) {
      L.push(null);
      return 1;
    }
    final t = LuaTable();
    var i = 1;
    for (var k = 0; k < keys.length; k++) {
      final v = switch (keys.valueAt(k)) {
        // [INF] the bool MetaOperation 0x17 text (the Lua compares
        // "True"/"False").
        final bool b => b ? 'True' : 'False',
        final int n => '$n',
        final double x when x == x.truncateToDouble() && x.abs() < 1e15 =>
          '${x.toInt()}',
        final double x => '$x',
        final String str => str,
        {r'$sym': _, 'name': final String n} => n,
        null => null,
        final o => '$o',
      };
      if (v == null) continue;
      t.setInt(i++, keys.timeAt(k));
      t.setInt(i++, keys.tangentAt(k).toDouble());
      t.setInt(i++, luaString(v));
    }
    L.push(t);
    return 1;
  });
  b('ControllerSetLength', (L) {
    final c = ctx.toController(L.arg(1));
    if (c != null) c.length = (L.toNumber(2) ?? 0);
    L.setTop(0);
    return 0;
  });
  b('ControllerSetSoundVolume', (L) {
    final c = ctx.toController(L.arg(1));
    if (c != null) c.ownSoundVolume = L.toNumber(2) ?? 0;
    L.setTop(0);
    return 0;
  });

  // --- Dialog helpers --------------------------------------------------------
  final dlgOf = ctx.dlgOf;
  b('DlgGetTextNodeText', (L) {
    final d = dlgOf(L.arg(1));
    final start = ctx.dlgStartOf(L.arg(2));
    L.setTop(0);
    final node = d == null || start == null ? null : s.dlg.resolve(d, start).$1;
    L.push(
      node is TextNode
          ? luaString(s.slice.lineById(node.langId)?.text ?? '')
          : '',
    );
    return 1;
  });
  b('DlgGetExchangeNodeSpeakerNames', (L) {
    final d = dlgOf(L.arg(1));
    final start = ctx.dlgStartOf(L.arg(2));
    L.setTop(0);
    final node = d == null || start == null ? null : s.dlg.resolve(d, start).$1;
    final names = <String>{};
    if (node is ExchangeNode) {
      final lines = node.lines?.lines ?? const [];
      for (final e in node.entries) {
        if (e.type != 1) continue;
        for (final l in lines) {
          if (l.key == e.id) {
            final v = s.slice.lineById(l.langId);
            if (v != null && v.speaker.isNotEmpty) names.add(v.speaker);
          }
        }
      }
    }
    final t = LuaTable();
    var i = 1;
    for (final n in names.toList()..sort()) {
      t.setInt(i++, luaString(n));
    }
    L.push(t);
    return 1;
  });
  b('DlgGetNodeName', (L) {
    L.setTop(0);
    L.push('?anonymous?');
    return 1;
  });
  b('DlgGetChainHeadNodes', (L) {
    final d = dlgOf(L.arg(1));
    final filter = L.getTop() > 1 && L.arg(2) != null
        ? symbolOfLua(L.toStr(2) ?? '')
        : null;
    L.setTop(0);
    if (d == null) return 0;
    final t = LuaTable();
    var i = 1;
    for (final folder in d.folders) {
      final fname = folder.name.crc;
      if (filter == null ? fname == symbolOfLua('cut') : fname != filter) {
        continue;
      }
      for (final c in folder.children) {
        if (c.link.isNull) continue;
        t.setInt(i++, 'dlg_id: ${u64Decimal(c.link.id)}');
      }
    }
    L.push(t);
    return 1;
  });

  b('ActorToAgent', (L) {
    final actor = L.toStr(1) ?? '';
    L.setTop(0);
    L.push(luaString(s.actorToAgent(actor) ?? ''));
    return 1;
  });

  // --- Input (see formats/telltale/engine-api/input.md) ------------------
  b('InputMapperIsActive', (L) {
    final h = o.handleOf(L.arg(1));
    final n = h?.file ?? L.toStr(1) ?? '';
    L.setTop(0);
    L.push(s.input.isActive(n.toLowerCase().endsWith('.imap') ? n : '$n.imap'));
    return 1;
  });
  // InputMapperQueueEvent(code, type [, agent [, n]]): queued
  // only for 1 ≤ code ≤ 0x402, at cursor 0, controller 4.
  b('InputMapperQueueEvent', (L) {
    final n = L.getTop();
    final code = (L.toNumber(1) ?? 0).truncate();
    final type = (L.toNumber(2) ?? 0).truncate();
    final a = n >= 3 ? ctx.toAgent(L.arg(3)) : null;
    L.setTop(0);
    if (code >= 1 && code <= 0x402) {
      s.enqueue(
        InputEvent(
          code,
          type,
          x: s.controls.cursor.x,
          y: s.controls.cursor.y,
          controller: 4,
          agent: a,
        ),
      );
    }
    return 0;
  });
  // InputMapperClear: every mapping destroyed; state unchanged.
  b('InputMapperClear', (L) {
    final h = o.handleOf(L.arg(1));
    final m = h?.file ?? L.toStr(1) ?? '';
    L.setTop(0);
    s.input.clear(m);
    return 0;
  });
  // InputPCIsVKeyPressed: the host's key state for the VK.
  b('InputPCIsVKeyPressed', (L) {
    final vk = (L.toNumber(1) ?? 0).truncate();
    L.setTop(0);
    L.push(s.controls.keysDown.contains(vk));
    return 1;
  });
  // InputPlatformSupportsEvent: a code the PC remap posts (its
  // target bitset) is supported, the pad's buttons only with a pad found
  // and touch gestures never; outside the set the sticks and the trigger go
  // with the pad, and the mouse move is always supported. Minecraft2.exe
  // answers the trigger codes for a Logitech pad only, which leaves S2's
  // Input.lua to turn the trigger axis into them.
  b('InputPlatformSupportsEvent', (L) {
    final c = (L.toNumber(1) ?? 0).truncate();
    L.setTop(0);
    L.push(
      platformSupportsEvent(
        c,
        hasJoystick: s.controls.padPoll.found,
        triggerButtons: !s.season.triggerCodesNeedButtons,
      ),
    );
    return 1;
  });
  constant('InputPCMouseButtonsAreSwapped', false);
  // --- Game pads (see formats/telltale/engine-api/input.md, "Game pads") ---
  // IsJoystickXbox: a pad found whose name marks it an Xbox pad.
  b('IsJoystickXbox', (L) {
    L.setTop(0);
    L.push(s.controls.padPoll.found && s.controls.padPoll.xbox);
    return 1;
  });
  // InputHasJoystick (Platform_PC +0x98): a pad found.
  b('InputHasJoystick', (L) {
    L.setTop(0);
    L.push(s.controls.padPoll.found);
    return 1;
  });
  // InputSupportsJoystick: true on PC.
  constant('InputSupportsJoystick', true);
  // InputEnableJoystick(b): the poll's left stick
  // posts 0x400 (on) or moves its own cursor (off). No results.
  b('InputEnableJoystick', (L) {
    final on = L.getTop() >= 1 && L.arg(1) != null && L.arg(1) != false;
    L.setTop(0);
    s.controls.padPoll.enabled = on;
    return 0;
  });
  // InputIsJoystickEnabled: the flag InputEnableJoystick sets.
  b('InputIsJoystickEnabled', (L) {
    L.setTop(0);
    L.push(s.controls.padPoll.enabled);
    return 1;
  });
  // InputSetJoystickDeadzone and InputSetVibration read their arguments and
  // do nothing on PC: the dead zones stay at the data's 9000/32767 and the
  // pad never rumbles.
  noop('InputSetJoystickDeadzone');
  noop('InputSetVibration');
  // InputSetCursorLimits(minX, minY, maxX, maxY): the disabled joystick's
  // cursor limits, each clamped to 0…1 and scaled by the render size [INF];
  // no S1 script calls it.
  b('InputSetCursorLimits', (L) {
    double n(int i) => f32((L.toNumber(i) ?? 0).clamp(0.0, 1.0));
    final (w, h) = (
      s.display.renderWidth.toDouble(),
      s.display.renderHeight.toDouble(),
    );
    s.controls.padPoll
      ..minX = f32(w * n(1))
      ..minY = f32(h * n(2))
      ..maxX = f32(w * n(3))
      ..maxY = f32(h * n(4));
    L.setTop(0);
    return 0;
  });

  // --- Screen: the render area inside the device (exeScreen; see formats/
  // telltale/visual/post.md, "Render area") ----------------------------------
  // RenderGetScreenResolution and GetDeviceDimensions read it;
  // RenderGetAspectRatio is its width / height (x87, then the Lua float).
  b('RenderGetScreenResolution', (L) {
    L.setTop(0);
    L.push(
      LuaTable()
        ..set('x', s.display.renderWidth.toDouble())
        ..set('y', s.display.renderHeight.toDouble()),
    );
    return 1;
  });
  b('GetDeviceDimensions', (L) {
    L.setTop(0);
    L.push(
      o.vectors.push(
        s.display.renderWidth.toDouble(),
        s.display.renderHeight.toDouble(),
        0,
      ),
    );
    return 1;
  });
  b('RenderGetAspectRatio', (L) {
    L.setTop(0);
    L.push(f32(s.display.renderWidth / s.display.renderHeight));
    return 1;
  });
  b('GetDevicePhysicalSize', (L) {
    L.setTop(0);
    L.push(o.vectors.push(0, 0, 0));
    return 1;
  });
  // --- Cursor 0 (see formats/telltale/engine-api/input.md, "Cursor") ------
  b('CursorGetPos', (L) {
    L.setTop(0);
    L.push(
      o.vectors.push(f32(s.controls.cursor.x), f32(s.controls.cursor.y), 0),
    );
    return 1;
  });
  // Cursor::SetPos: stored now (CursorGetPos sees it at once); the
  // host warps its pointer.
  void setCursor(double x, double y) {
    s.controls.cursor = (x: x, y: y);
    // The warp moves the host's pointer too, so the next resample reads it.
    if (s.controls.hostCursor != null) s.controls.hostCursor = (x: x, y: y);
    s.onCursorSet?.call(x, y);
  }

  b('CursorSetPos', (L) {
    final v = luaToVec(o, L.arg(1)) ?? Vec.zero;
    L.setTop(0);
    setCursor(v.x, v.y);
    return 0;
  });
  // (trunc(w·0.5), trunc(h·0.5)) of the render rect.
  b('CursorSetAtScreenCenter', (L) {
    L.setTop(0);
    final w = s.display.renderWidth, h = s.display.renderHeight;
    setCursor((w * 0.5).truncate() / w, (h * 0.5).truncate() / h);
    return 0;
  });
  // CursorGetAgent: the pick at cursor 0, selectable-only.
  b('CursorGetAgent', (L) {
    L.setTop(0);
    final a = s.pick(s.controls.cursor.x, s.controls.cursor.y);
    L.push(a == null ? null : ctx.agentTable(a));
    return 1;
  });
  // RolloverResetStatus: the rollover agent dropped, no roll-off.
  b('RolloverResetStatus', (L) {
    L.setTop(0);
    s.controls.rollover = null;
    return 0;
  });
  b('GetAverageFrameTime', (L) {
    L.setTop(0);
    L.push(f32(s.averageFrameTime));
    return 1;
  });

  // --- NavCams (see formats/telltale/engine-api/walking.md, "NavCams") ----

  /// A property write as Lua's (key callbacks included).
  void navKey(GameAgent cam, String key, Object? luaValue) =>
      o.properties?.set(ctx.agentPropsRef(cam), key, luaValue);

  // CameraSettle(cam [, b = true]): arg 2 only when there are exactly two;
  // the NavCam's snap flag = b, and with b an update now. No NavCam:
  // nothing.
  b('CameraSettle', (L) {
    final n = L.getTop();
    final a = ctx.toAgent(L.arg(1));
    final on = n == 2 ? L.arg(2) != null && L.arg(2) != false : true;
    L.setTop(0);
    final nc = a == null ? null : s.navCams[a];
    if (nc != null) {
      nc.reset = on;
      if (on) nc.update(s.dt);
    }
    return 0;
  });
  // CameraGetSettled(cam): true without a NavCam.
  b('CameraGetSettled', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.setTop(0);
    final nc = a == null ? null : s.navCams[a];
    L.push(nc == null || !nc.unsettled);
    return 1;
  });
  // CameraSetNavTarget(cam, agent): "NavCam - Target Agent" =
  // the agent's name; either missing → nothing.
  b('CameraSetNavTarget', (L) {
    final cam = ctx.toAgent(L.arg(1)), t = ctx.toAgent(L.arg(2));
    L.setTop(0);
    if (cam != null && t != null) navKey(cam, 'NavCam - Target Agent', t.name);
    return 0;
  });
  // CameraSetNavTargetOffset / CameraSetNavHome(cam, x, y, z): three numbers
  // → "NavCam - Target Offset" / "Home Position".
  for (final (name, key) in [
    ('CameraSetNavTargetOffset', 'NavCam - Target Offset'),
    ('CameraSetNavHome', 'NavCam - Home Position'),
  ]) {
    b(name, (L) {
      final cam = ctx.toAgent(L.arg(1));
      final v = [for (var i = 2; i <= 4; i++) L.toNumber(i) ?? 0.0];
      L.setTop(0);
      if (cam != null) navKey(cam, key, o.vectors.push(v[0], v[1], v[2]));
      return 0;
    });
  }
  // CameraSetNavMode(cam, name): eNone … eAnimation_Pos_
  // ProceduralLookAt → "NavCam - Mode".
  b('CameraSetNavMode', (L) {
    final cam = ctx.toAgent(L.arg(1));
    final mode = L.toStr(2) ?? '';
    L.setTop(0);
    final i = navCamModes.indexOf(mode);
    if (cam != null && i >= 0 && i < 6) navKey(cam, 'NavCam - Mode', mode);
    return 0;
  });
  // CameraSetNavResetOnActivate(cam, b): "NavCam - Reset on Activate".
  b('CameraSetNavResetOnActivate', (L) {
    final cam = ctx.toAgent(L.arg(1));
    final on = L.arg(2) != null && L.arg(2) != false;
    L.setTop(0);
    if (cam != null) navKey(cam, 'NavCam - Reset on Activate', on);
    return 0;
  });
  // CameraSetNavChore(cam, chore): LuaToHandle<Chore> →
  // "NavCam - Animation".
  b('CameraSetNavChore', (L) {
    final cam = ctx.toAgent(L.arg(1));
    final file = choreFileOf(ctx, L.arg(2));
    L.setTop(0);
    if (cam != null && file != null && s.slice.chore(file) != null) {
      navKey(
        cam,
        'NavCam - Animation',
        o.handleTable(o.handleRef(symbolOfLua(file), file)),
      );
    }
    return 0;
  });

  // CameraGetFOV: the Camera's FOV × FOV scale (the fields the
  // "Field of View" / "Field of View Scale" keys feed); 0 without a camera.
  b('CameraGetFOV', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.setTop(0);
    L.push(a == null || !a.isCamera ? 0.0 : cameraFov(s, a));
    return 1;
  });
  // --- Screen projection (no agent → nil; no scene camera → zero) ---------
  int pushScreen(LuaThread L, Object? a, Vec? r) {
    L.push(a == null ? null : o.vectors.push(r?.x ?? 0, r?.y ?? 0, r?.z ?? 0));
    return 1;
  }

  // An agent's screen position in scratch (perf: its world's and the
  // camera's vectors, quaternions and records, and the answer, per ask).
  final agentScreen = Float64List(3);
  int pushAgentScreen(LuaThread L, GameAgent? a, GameAgent? cam) {
    if (a == null) {
      L.push(null);
      return 1;
    }
    final r = agentScreen;
    if (!agentToScreenInto(s, cam, a, r)) r.fillRange(0, 3, 0);
    L.push(o.vectors.push(r[0], r[1], r[2]));
    return 1;
  }

  b('AgentGetScreenPos', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.setTop(0);
    return pushAgentScreen(L, a, a?.scene.camera);
  });
  b('AgentGetLogicalScreenPos', (L) {
    final a = ctx.toAgent(L.arg(1));
    final cam = L.getTop() >= 2 ? ctx.toAgent(L.arg(2)) : a?.scene.camera;
    L.setTop(0);
    return pushAgentScreen(L, a, cam);
  });
  // ScreenToViewport: the window point to render-area coordinates,
  // through whole pixels; our coordinates already are the render area.
  b('ScreenToViewport', (L) {
    final v = luaToVec(o, L.arg(1)) ?? Vec.zero;
    L.setTop(0);
    final w = s.display.renderWidth, h = s.display.renderHeight;
    L.push(
      o.vectors.push((v.x * w).truncate() / w, (v.y * h).truncate() / h, 0),
    );
    return 1;
  });
  b('CameraGetLogicalScreenPos', (L) {
    final cam = ctx.toAgent(L.arg(1));
    final v = o.vectors.of(L.arg(2));
    L.setTop(0);
    return pushScreen(
      L,
      true,
      v == null ? null : worldToScreen(s, cam, Vec(v[0], v[1], v[2])),
    );
  });

  // CameraGetScreenPosFromWorldPos(cam, worldPos): the same projection, but
  // no Camera → a silent error and nil
  // (ReticleSelection's occlusion test, AutoFocuser, ClickText).
  b('CameraGetScreenPosFromWorldPos', (L) {
    final cam = ctx.toAgent(L.arg(1));
    final v = o.vectors.of(L.arg(2));
    L.setTop(0);
    if (cam == null || !cam.isCamera) {
      L.push(null);
      return 1;
    }
    return pushScreen(
      L,
      true,
      v == null ? null : worldToScreen(s, cam, Vec(v[0], v[1], v[2])),
    );
  });

  // AgentSetWorldPosFromLogicalScreenPos(a, pos [, depth [, camAgent]]) and
  // AgentSetWorldPosFromScreenPos(a, pos [, depth]) (the scene camera): the
  // world point at the screen position and view depth — below 0.001 the
  // agent's own, then at least the near clip ("Clip Plane - Near", [INF]) —
  // written to the node now. No agent or camera: nothing (see formats/
  // telltale/engine-api/agents.md, "Screen projection").
  void setFromScreen(LuaThread L, {required bool logical}) {
    final n = L.getTop();
    final a = ctx.toAgent(L.arg(1));
    final pos = luaToVec(o, L.arg(2)) ?? Vec.zero;
    var depth = n >= 3 ? (L.toNumber(3) ?? 0) : 0.0;
    final cam = logical && n >= 4 ? ctx.toAgent(L.arg(4)) : a?.scene.camera;
    L.setTop(0);
    if (a == null || cam == null || !cam.isCamera) return;
    final (cp, cq) = cam.world;
    if (depth < 0.001) depth = cq.conj.rotate(a.world.$1 - cp).z;
    final near = s.propsOf(cam).get(symbolOfLua('Clip Plane - Near'));
    if (near?.value case final num v when depth < v) depth = v.toDouble();
    final w = s.display.renderWidth.toDouble(),
        h = s.display.renderHeight.toDouble();
    final f = screenFocal(s, cam);
    final v = Vec(
      f32((w / 2 - pos.x * w) * depth / f),
      f32((h / 2 - pos.y * h) * depth / f),
      f32(depth),
    );
    final world = cp + cq.rotate(v);
    final pw = a.parentFrame;
    a.localPos = pw == null ? world : pw.$2.conj.rotate(world - pw.$1);
  }

  b('AgentSetWorldPosFromLogicalScreenPos', (L) {
    setFromScreen(L, logical: true);
    return 0;
  });
  b('AgentSetWorldPosFromScreenPos', (L) {
    setFromScreen(L, logical: false);
    return 0;
  });

  // ResourceSetNonPurgable: only gates Unload (no unloading modelled).
  noop('ResourceSetNonPurgable');

  // --- Platform, network, engine --------------------------------------------
  // PlatformIsConnectedToInternet stays false on purpose: the exe resolves
  // www.google.com and online shows the stats cube at an episode's end; the
  // port shows the offline popup (see quirk Q-ui-stats-offline and formats/
  // telltale/engine-api/frame.md, "PC retail answers").
  for (final n in [
    'PlatformIsConnectedToInternet',
    // A license-server check: offline as above.
    'PlatformIsConnectedToLicenseServer',
    'PlatformVideoRecordingReady',
    'IsEditorMode',
    'NetworkAPICloudSyncUserData',
    'NetworkAPICloudSyncResolveLocationConflict',
  ]) {
    constant(n, false);
  }
  constant('ResourceGetURLAsLocal', null);
  // SavePrefs(): writes the prefs (ttcache:prefs.prop)
  // and returns whether it did; Settings_Commit (the options menus) calls it.
  b('SavePrefs', (L) {
    L.setTop(0);
    L.push(s.savePrefs());
    return 1;
  });
  constant('Execute', -1.0);
  for (final n in [
    'PlatformOpenURL',
    'PlatformOpenAchievementUI',
    // A platform (Galaxy) achievement unlock: no platform here. Reached
    // since IsRunningSteam is true (AchievementManager_Unlock's Steam id).
    'PlatformUnlockAchievement',
    'PlatformOpenHelpUI',
    'PlatformReportEpisodesCompleted',
    'PlatformReportIncrementTimesDied',
    'PlatformSetUserContext',
    'PlatformStartVideoRecording',
    'RegisterSuspendCallback',
    'ResourceAdvancePreloadBatch',
    'ResetEngine',
  ]) {
    noop(n);
  }
  // EngineQuit never calls settop: it returns its own arguments. It ends
  // the run, which the player takes as quitting the app.
  b('EngineQuit', (L) {
    s.sliceEnded ??= GameSession.sliceEndQuit;
    return L.getTop();
  });
}

String _typeOfExt(String ext) => switch (ext) {
  'chore' => 'Chore',
  'prop' => 'PropertySet',
  'scene' => 'Scene',
  'dlog' => 'Dlg',
  'imap' => 'InputMapper',
  'bundle' => 'ResourceBundle',
  _ => ext,
};

/// A camera's FOV × FOV scale (`CameraGetFOV`, the fields the "Field of
/// View" and "Field of View Scale" keys feed).
double cameraFov(GameSession s, GameAgent cam) {
  final p = s.propsOf(cam);
  final fov = p.get(_fovKey)?.value, scale = p.get(_fovScaleKey)?.value;
  return f32(
    f32(fov is num ? fov.toDouble() : 0) *
        f32(scale is num ? scale.toDouble() : 1),
  );
}

final _fovKey = symbolOfLua('Field of View');
final _fovScaleKey = symbolOfLua('Field of View Scale');

/// A camera's clip planes: "Clip Plane - Near" and "Clip Plane - Far" feed
/// Camera +0x174 and +0x178, which the projection uses. The defaults are
/// module_camera's as Project.lua sets them (0.25, 600); TownFair's cameras
/// set far 750 to reach its skydome (see formats/telltale/visual/frame.md,
/// "Clip planes").
({double near, double far}) cameraClipPlanes(GameSession s, GameAgent cam) =>
    (near: cameraNearOf(s, cam), far: cameraFarOf(s, cam));

/// The near plane of [cameraClipPlanes].
double cameraNearOf(GameSession s, GameAgent cam) =>
    _clipPlane(s, cam, _nearKey, 0.25);

/// The far plane of [cameraClipPlanes].
double cameraFarOf(GameSession s, GameAgent cam) =>
    _clipPlane(s, cam, _farKey, 600);

double _clipPlane(GameSession s, GameAgent cam, int key, double d) {
  final v = s.propsOf(cam).get(key)?.value;
  return v is num ? v.toDouble() : d;
}

final _nearKey = symbolOfLua('Clip Plane - Near');
final _farKey = symbolOfLua('Clip Plane - Far');

/// Camera::WorldToScreen: (sx, sy, z), normalized render-area
/// coordinates and view depth; null without a camera.
Vec? worldToScreen(GameSession s, GameAgent? cam, Vec p) {
  final o = _screen;
  if (!worldToScreenInto(s, cam, p.x, p.y, p.z, o)) return null;
  return Vec(o[0], o[1], o[2]);
}

/// [worldToScreen] of (x, y, z) into out[0..2]; false without a camera.
/// The camera's world and the point's view in scratch (perf: the camera's
/// world vectors, quaternion and record, and the answer, per ask).
bool worldToScreenInto(
  GameSession s,
  GameAgent? cam,
  double x,
  double y,
  double z,
  Float64List out,
) {
  if (cam == null || !cam.isCamera) return false;
  final c = _camWorld;
  cam.worldInto(c, 0);
  final v = _local;
  Quat.toLocalOf(c[3], c[4], c[5], c[6], c[0], c[1], c[2], x, y, z, v, 0);
  final vz = v[2] == 0 ? -1e-6 : v[2];
  final w = s.display.renderWidth.toDouble(),
      h = s.display.renderHeight.toDouble();
  final f = screenFocal(s, cam);
  out
    ..[0] = f32((w / 2 - v[0] * f / vz) / w)
    ..[1] = f32((h / 2 - v[1] * f / vz) / h)
    ..[2] = f32(vz);
  return true;
}

/// [a]'s world position's [worldToScreenInto] through [cam].
bool agentToScreenInto(
  GameSession s,
  GameAgent? cam,
  GameAgent a,
  Float64List out,
) {
  final w = _agentWorld;
  a.worldInto(w, 0);
  return worldToScreenInto(s, cam, w[0], w[1], w[2], out);
}

final _local = Float64List(3), _screen = Float64List(3);
final _camWorld = Float64List(7), _agentWorld = Float64List(7);

/// The projection's focal length in pixels: `(H/2) / tan(½ · FOV · 0.75π/180)`.
double screenFocal(GameSession s, GameAgent cam) =>
    (s.display.renderHeight / 2) /
    libm.tan(0.5 * cameraFov(s, cam) * 0.75 * math.pi / 180);
