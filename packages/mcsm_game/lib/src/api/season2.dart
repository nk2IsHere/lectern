// Engine bindings only Minecraft2.exe's Lua gets (S2 sessions): the ones
// that need no S2 slice and no new subsystem, traced in the exe
// (formats/s2/bindings.md); the rest are the plan in docs/areas/s2.md.
import 'package:mcsm_chore/mcsm_chore.dart' show Controller;
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../lua/objects.dart';
import '../scenes/scenes.dart';
import '../session/session.dart';
import '../util/math3d.dart';
import 'math.dart' show luaToVec, pushVec;
import 'season2_boot.dart';
import 'season2_cursor.dart';
import 'season2_enlighten.dart';
import 'season2_localization.dart';
import 'season2_overlays.dart';
import 'season2_playback.dart';
import 'season2_scenes.dart';

/// Binds the S2-only engine functions into [ctx] (called for S2 sessions
/// only, so S1's state and its unbound names stay as they were).
void bindSeason2Api(LuaContext ctx) {
  final s = ctx.session;
  final b = ctx.api.bind;

  // `Agent::Find(name, scene)`: the agent of that name in that scene, as
  // AgentFind is for the open scenes (formats/s2/bindings.md, "On the
  // treasure room's path"). The name becomes a Symbol, so case does not
  // count: ui_panicMeter's scene agent is ui_panicmeter, which the sea
  // temple's light composer finds by its scene's name.
  GameAgent? inScene(LuaThread L) {
    final crc = ctx.objects.symbols.luaToSymbol(L.arg(1));
    final sc = ctx.toScene(L.arg(2));
    if (crc == 0 || sc == null) return null;
    final name = L.arg(1);
    final lower = name is String ? name.toLowerCase() : null;
    for (final a in sc.agents) {
      if (lower != null ? a.nameLower == lower : symbolOfLua(a.name) == crc) {
        return a;
      }
    }
    return null;
  }

  b('AgentFindInScene', (L) {
    final a = inScene(L);
    L.setTop(0);
    L.push(a == null ? null : ctx.agentTable(a));
    return 1;
  });
  b('AgentExistsInScene', (L) {
    final a = inScene(L);
    L.setTop(0);
    L.push(a != null);
    return 1;
  });

  // The agent's properties in that scene's own set, as
  // AgentGetSceneProperties has them for a live agent; the scene is a
  // resource handle, so a scene that is not open answers from its file
  // (Game_AddScene asks before adding one) [ORACLE2 ep201 new game].
  b('SceneGetAgentSceneProps', (L) {
    final a1 = L.arg(1);
    final sc = ctx.toScene(a1);
    final v = L.arg(2);
    final name = v is String ? v : ctx.toAgent(v)?.name;
    L.setTop(0);
    GameAgent? a;
    for (final x in sc?.agents ?? const <GameAgent>[]) {
      if (x.name == name) a = x;
    }
    if (a != null) {
      L.push(ctx.propSetTable(s.runtime.agentSceneSet(a.name, entry: a.data)));
      return 1;
    }
    final low = name?.toLowerCase();
    final entry = sc == null || sc.active || low == null
        ? null
        : sc.agentData.where((d) => d.name.toLowerCase() == low).firstOrNull;
    if (entry == null) {
      L.push(null);
      return 1;
    }
    final set = s.runtime.agentSceneSet(entry.name, entry: entry);
    if (set.ownKeys.isEmpty && set.parents.isEmpty) {
      s.runtime.fillAgentSet(set, entry.json);
    }
    L.push(ctx.propSetTable(set));
    return 1;
  });

  // AgentEnableMover(agent, on): the agent's Mover writes its node from the
  // chores again, or no longer (formats/s2/bindings.md, "Pathing and
  // movers").
  s.runtime.world.moverDisabled = (a) =>
      s.season2.disabledMovers.contains(a.toLowerCase());
  b('AgentEnableMover', (L) {
    final a = ctx.toAgent(L.arg(1));
    final on = L.getTop() >= 2 && L.arg(2) != null && L.arg(2) != false;
    L.setTop(0);
    if (a == null) return 0;
    on
        ? s.season2.disabledMovers.remove(a.nameLower)
        : s.season2.disabledMovers.add(a.nameLower);
    return 0;
  });

  // InputMapperKeyPressed(code): whether the mapper holds the event code as
  // pressed (formats/s2/bindings.md, "Input").
  b('InputMapperKeyPressed', (L) {
    final code = (L.toNumber(1) ?? 0).toInt();
    L.setTop(0);
    L.push(s.season2.pressedCodes.contains(code));
    return 1;
  });

  // GetTimeScale(): the engine's time scale, which only the debug HUD's
  // SetTimeScale changes, so 1 (formats/s2/bindings.md).
  b('GetTimeScale', (L) {
    L.setTop(0);
    L.push(1.0);
    return 1;
  });

  // AgentRotateToWorld(agent, v): v turned by the agent's world rotation
  // (no translation), nil without an agent (formats/s2/bindings.md,
  // "Pathing and movers").
  b('AgentRotateToWorld', (L) {
    final a = ctx.toAgent(L.arg(1));
    final v = luaToVec(ctx.objects, L.arg(2)) ?? Vec.zero;
    L.setTop(0);
    L.push(a == null ? null : pushVec(ctx.objects, a.world.$2.rotate(v)));
    return 1;
  });

  // DlgEvaluateGetNextChore(dlg, node): nil with no node, as the use paths
  // call it (formats/s2/bindings.md, "Pathing and movers"); the chore an
  // evaluation from a node answers is not traced yet, so that case logs.
  var nextChoreLogged = false;
  b('DlgEvaluateGetNextChore', (L) {
    final node = L.arg(2);
    L.setTop(0);
    if (node != null && !nextChoreLogged) {
      nextChoreLogged = true;
      s.log('ScriptError: DlgEvaluateGetNextChore with a node not implemented');
    }
    L.push(null);
    return 1;
  });

  // DlgPreSelectChoice(dialog, choice id): the reticle's verb, chosen before
  // its choices show (DialogChoices.lua's pre-selected path). The exe's is
  // DlgSelectChoice's selection followed by a pass over the instance's
  // pending and active choices, so the verb's child runs in that frame
  // (formats/s2/bindings.md, "Past CaveWonders"). Unbound, the dialog waited
  // on a choice no UI showed.
  b('DlgPreSelectChoice', (L) {
    final id = (L.toNumber(1) ?? 0).truncate();
    final choice = (L.toNumber(2) ?? 0).truncate();
    L.setTop(0);
    s.dlg.preSelectChoice(id, choice);
    return 0;
  });

  // AgentIsAncestor(agent, ancestor): whether the second is a parent, or a
  // parent's parent and so on, of the first; nil without both
  // (formats/s2/bindings.md,
  // "Past CaveWonders"). The end of the episode's cover flow asks it.
  b('AgentIsAncestor', (L) {
    final a = ctx.toAgent(L.arg(1));
    final up = ctx.toAgent(L.arg(2));
    L.setTop(0);
    if (a == null || up == null) {
      L.push(null);
      return 1;
    }
    var p = a.parent;
    while (p != null && p != up) {
      p = p.parent;
    }
    L.push(p != null);
    return 1;
  });

  // ControllerFind(chore name): the newest live controller playing that
  // chore, as the exe's list of controllers keeps them oldest first and the
  // search takes the last match; nil without one (formats/s2/bindings.md,
  // "Past CaveWonders"). The sea temple's peek and its centre's QTE prompts
  // ask it.
  b('ControllerFind', (L) {
    final want = ctx.objects.symbols.luaToSymbol(L.arg(1));
    L.setTop(0);
    Controller? hit;
    for (final c in s.runtime.engine.playing) {
      final f = s.choreOf[c.controller] ?? c.data.name;
      if (symbolOfLua(f) == want) hit = c.controller;
    }
    L.push(hit == null ? null : ctx.controllerTable(hit));
    return 1;
  });

  // Analytics_RecordEvent: takes its arguments and returns nothing in the
  // shipped exe (formats/s2/bindings.md, "Past CaveWonders").
  b('Analytics_RecordEvent', (L) {
    L.setTop(0);
    return 0;
  });

  // The adapter's dedicated memory in MB: a fixed 8 GB card for every
  // player (a ruling); Game.lua only tests it against 1024.
  b('PlatformGetGPUMemory', (L) {
    L.setTop(0);
    L.push(8192.0);
    return 1;
  });

  // Flushes the engine's performance monitor, which the port has none of.
  b('FlushPerformanceMonitor', (L) {
    L.setTop(0);
    return 0;
  });

  // `-v` in float (`mulss` by -1, so 0 gives -0); a non-vector is the
  // origin.
  b('VectorNegate', (L) {
    final v = luaToVec(ctx.objects, L.arg(1));
    L.setTop(0);
    final x = v?.x ?? 0.0, y = v?.y ?? 0.0, z = v?.z ?? 0.0;
    L.push(ctx.objects.vectors.push(-x * 1.0, -y * 1.0, -z * 1.0));
    return 1;
  });

  // The signed angle from a to c about an axis, all in float: both
  // normalised (a length below 1e-20 left as it is), axis · (a × c) and
  // a · c in the exe's order, then the CRT's atan2f (formats/s2/bindings.md,
  // "Vector deltas"). VectorGetYawDelta replaces S1's double version.
  for (final (name, ax, ay, az) in const [
    ('VectorGetYawDelta', 0.0, 1.0, 0.0),
    ('VectorGetRollDelta', 0.0, 0.0, 1.0),
  ]) {
    b(name, (L) {
      final a = luaToVec(ctx.objects, L.arg(1));
      final c = luaToVec(ctx.objects, L.arg(2));
      L.setTop(0);
      L.push(_delta(a, c, ax, ay, az));
      return 1;
    });
  }

  bindSeason2Boot(ctx);
  bindSeason2Localization(ctx);
  bindSeason2Scenes(ctx);
  bindSeason2Playback(ctx);
  bindSeason2Enlighten(ctx);
  bindSeason2Overlays(ctx);
  bindSeason2Cursor(ctx);

  // GameMode returns its arguments unchanged.
  b('GameMode', (L) => L.getTop());

  // Functions whose body clears the arguments and returns nothing.
  for (final n in _noOps) {
    b(n, (L) {
      L.setTop(0);
      return 0;
    });
  }
  // Functions whose body clears the arguments and returns a constant.
  for (final MapEntry(key: n, value: v) in _constants.entries) {
    b(n, (L) {
      L.setTop(0);
      L.push(v);
      return 1;
    });
  }
}

double _delta(Vec? a, Vec? c, double ax, double ay, double az) {
  double r(double v) => ucrt.r32(v);
  (double, double, double) unit(Vec? v) {
    final x = v?.x ?? 0.0, y = v?.y ?? 0.0, z = v?.z ?? 0.0;
    final len2 = r(r(r(y * y) + r(x * x)) + r(z * z));
    final s = r(
      1.0 / (r(len2 - 9.999999682655225e-21) >= 0 ? r(_sqrt(len2)) : 1.0),
    );
    return (r(x * s), r(y * s), r(z * s));
  }

  final (px, py, pz) = unit(a);
  final (qx, qy, qz) = unit(c);
  final k0 = r(r(qz * py) - r(qy * pz));
  final k1 = r(r(qx * pz) - r(qz * px));
  final k2 = r(r(qy * px) - r(qx * py));
  final dot = r(r(r(qy * py) + r(qx * px)) + r(qz * pz));
  final cross = r(r(r(ay * k1) + r(ax * k0)) + r(k2 * az));
  return ucrt.atan2f(cross, dot);
}

double _sqrt(double v) => ucrt.sqrtf(v);

/// No-ops in Minecraft2.exe (formats/s2/bindings.md, "No-ops and
/// constants").
const _noOps = [
  'CursorEnableRelativeMode', 'DisableEpisode', 'EffectDevResetEffect',
  'EffectDevToggleFeature', 'EffectEnableDevFeatures', 'EffectGetDevFeatures',
  'IOSStorePurchase', 'IOSStoreRestoreTransactions',
  'IOSStoreSetPaymentQueueCallback', 'IOSStoreVerifyReceipt',
  'PlatformHideActivityIndicator', 'PlatformRatingEventNotify',
  'PlatformRatingSetParameters', 'PlatformRatingSetStrings',
  'PlatformShowActivityIndicator', 'RenderGetDebugRenderModes',
  'SetBlockedAssetLogging', //
];

/// Constant results in Minecraft2.exe (same section).
const _constants = <String, Object?>{
  'BeginOffersEnumeration': false,
  'BeginPurchaseEpisode': false,
  'BeginUpdateEpisodes': false,
  'DlgSetNodeIdle': false,
  'DlgSetObjUserPropsValue': false,
  'EffectHasDeveloperOptions': false,
  'GetEpisodePriceString': false,
  'IOSStoreCanMakePayments': false,
  'InstallEpisode': false,
  'IsEngineWin10': false,
  'IsEpisodeAvailable': false,
  'IsEpisodeDownloaded': false,
  'IsEpisodePurchased': false,
  'IsEpisodeUnlicensed': false,
  'IsEpisodesUpdateAvailable': false,
  'IsStoreEmpty': false,
  'MountAllEpisodes': false,
  'OffersEnumerationReady': false,
  'PlatformCanUserMakePurchases': false,
  'RenderGetDebugRenderEnabled': false,
  'InputHasMouse': true,
  'IsRegistered': true,
  'LocalContentEnumerationReady': true,
  'DlgAddNode': null,
  'DlgCollectAllNodesInChain': null,
  'DlgGetActorAgentNames': null,
  'DlgObjectPropsGetToolProps': null,
  'ResourceGetURL': null,
};
