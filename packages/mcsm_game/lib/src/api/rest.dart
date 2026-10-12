// The rest of the engine API the treehouse path calls (REPORT-api-rest C, D):
// the render-skip counter, saves and bundles, event logs, symbol and type
// helpers, chore lengths, dialog helpers, pathing without walk boxes, and the
// PC platform's fixed answers.
import 'dart:math' as math;

import 'package:mcsm_flow/mcsm_flow.dart'
    show ExchangeNode, TextNode, u64Decimal;
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show Controller;

import '../lua/objects.dart';
import '../math3d.dart';
import '../scenes.dart';
import '../session.dart';
import 'chores.dart' show choreFileOf;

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

  // --- The render-skip counter (0x72d630, 0x72cd90; D0 3) ------------------
  b('RenderDelay', (L) {
    final n = (L.toNumber(1) ?? 0).truncate();
    L.setTop(0);
    if (n > s.renderDelay) s.renderDelay = n;
    return 0;
  });
  b('RenderIsRendering', (L) {
    L.setTop(0);
    L.push(s.renderDelay <= 0);
    return 1;
  });

  // --- Saves (C6, C8) ---------------------------------------------------------
  b('SaveLoadPreSave', (L) {
    s.saveDepth++;
    L.setTop(0);
    return 0;
  });
  b('SaveLoadPostSave', (L) {
    L.setTop(0);
    if (s.saveDepth > 0 && --s.saveDepth == 0 && s.saveFinished.isNotEmpty) {
      // DoStringImpl, synchronously; the engine leaves the code set.
      ctx.sm.doString(s.saveFinished);
    }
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
    return (n.toLowerCase().endsWith('.bundle') ? n : '$n.bundle').toLowerCase();
  }

  b('SaveGameToBundle', (L) {
    final bundle = bundleName(L.arg(1));
    L.setTop(0);
    L.push(s.bundles.containsKey(bundle));
    return 1;
  });
  b('BundleCreateResource', (L) {
    final bundle = s.bundles[bundleName(L.arg(1))];
    final name = L.toStr(2) ?? '';
    L.setTop(0);
    final lower = name.toLowerCase();
    if (bundle == null || name.isEmpty) {
      L.push(null);
      return 1;
    }
    if (lower.endsWith('.bundle')) {
      s.bundles.putIfAbsent(lower, () => {});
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

  // --- Event logs (C8): an in-memory set of names --------------------------
  b('EventLogActive', (L) {
    final name = L.toStr(1) ?? '';
    L.setTop(0);
    L.push(s.eventLogs.contains(name.toLowerCase()));
    return 1;
  });
  b('EventLogCreate', (L) {
    s.eventLogs.add((L.toStr(1) ?? '').toLowerCase());
    L.setTop(0);
    return 0;
  });
  b('QueryEventLog', (L) {
    L.setTop(0);
    L.push(LuaTable());
    return 1;
  });

  // --- Symbols and types (C5) -------------------------------------------------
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

  // --- Chores and controllers (C3) ------------------------------------------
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
      // The master cut is the chore itself unless a resource embeds one.
      final cutName = name == 'ChoreGetMasterCut' ? d.masterCut.$1.name : file!;
      final shown = cutName.toLowerCase().endsWith('.chore') ? cutName : file!;
      L.push(o.handleTable(o.handleRef(symbolOfLua(shown), shown)));
      return 1;
    });
  }
  b('ControllerSetLength', (L) {
    final c = ctx.toController(L.arg(1));
    if (c != null) c.length = (L.toNumber(2) ?? 0);
    L.setTop(0);
    return 0;
  });
  b('ControllerSetSoundVolume', (L) {
    final c = ctx.toController(L.arg(1));
    if (c != null) s.soundVolume[c] = L.toNumber(2) ?? 0;
    L.setTop(0);
    return 0;
  });

  // --- Dialog helpers (C4) ----------------------------------------------------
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

  // --- Pathing without walk boxes (D6): nothing to path on ------------------
  b('PathAgentTo', (L) {
    L.setTop(0);
    L.push(null);
    return 1;
  });
  b('PathAgentToAndWait', (L) {
    L.setTop(0);
    return 0;
  });
  constant('PathAgentIsPathing', false);
  noop('PathAgentStop');
  noop('PathAgentSetSpeedScale');
  noop('PathAgentFacePos');
  constant('PathAgentGetWalkBoxes', null);

  // --- Input (D1) ---------------------------------------------------------------
  b('InputMapperIsActive', (L) {
    final h = o.handleOf(L.arg(1));
    final n = h?.file ?? L.toStr(1) ?? '';
    L.setTop(0);
    L.push(s.input.isActive(n.toLowerCase().endsWith('.imap') ? n : '$n.imap'));
    return 1;
  });
  for (final n in ['InputMapperClear', 'InputMapperQueueEvent']) {
    noop(n);
  }
  constant('InputPCIsVKeyPressed', false);
  constant('InputPCMouseButtonsAreSwapped', false);
  constant('IsJoystickXbox', false);

  // --- Screen (D0 1: a 16:9 render target equal to the window) -------------
  b('RenderGetScreenResolution', (L) {
    L.setTop(0);
    L.push(LuaTable()
      ..set('x', s.renderWidth.toDouble())
      ..set('y', s.renderHeight.toDouble()));
    return 1;
  });
  b('GetDeviceDimensions', (L) {
    L.setTop(0);
    L.push(o.vectors.push(s.renderWidth.toDouble(), s.renderHeight.toDouble(), 0));
    return 1;
  });
  b('RenderGetAspectRatio', (L) {
    L.setTop(0);
    L.push(f32(s.renderWidth / s.renderHeight));
    return 1;
  });
  b('GetDevicePhysicalSize', (L) {
    L.setTop(0);
    L.push(o.vectors.push(0, 0, 0));
    return 1;
  });
  constant('CursorGetPos', null);
  constant('CursorGetAgent', null);
  b('GetAverageFrameTime', (L) {
    L.setTop(0);
    L.push(f32(s.averageFrameTime));
    return 1;
  });

  // CameraGetFOV (0x7729c0): the Camera's FOV × FOV scale (the fields the
  // "Field of View" / "Field of View Scale" keys feed); 0 without a camera.
  b('CameraGetFOV', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.setTop(0);
    L.push(a == null || !a.isCamera ? 0.0 : cameraFov(s, a));
    return 1;
  });
  // --- Screen projection (D0 2, Camera::WorldToScreen 0x5f8430) ----------
  /// (sx, sy, z): normalized render-area coordinates and view depth.
  Vec? project(GameAgent? cam, Vec p) {
    if (cam == null || !cam.isCamera) return null;
    final (cp, cq) = cam.world;
    final v = cq.conj.rotate(p - cp);
    final z = v.z == 0 ? -1e-6 : v.z;
    final w = s.renderWidth.toDouble(), h = s.renderHeight.toDouble();
    final f = (h / 2) / math.tan(0.5 * cameraFov(s, cam) * 0.75 * math.pi / 180);
    return Vec(
      f32((w / 2 - v.x * f / z) / w),
      f32((h / 2 - v.y * f / z) / h),
      f32(z),
    );
  }

  b('AgentGetScreenPos', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.setTop(0);
    final r = a == null ? null : project(a.scene.camera, a.world.$1);
    L.push(r == null ? null : o.vectors.push(r.x, r.y, r.z));
    return 1;
  });
  b('AgentGetLogicalScreenPos', (L) {
    final a = ctx.toAgent(L.arg(1));
    final cam = L.getTop() >= 2 ? ctx.toAgent(L.arg(2)) : a?.scene.camera;
    L.setTop(0);
    final r = a == null ? null : project(cam, a.world.$1);
    L.push(r == null ? null : o.vectors.push(r.x, r.y, r.z));
    return 1;
  });
  b('CameraGetLogicalScreenPos', (L) {
    final cam = ctx.toAgent(L.arg(1));
    final v = o.vectors.of(L.arg(2));
    L.setTop(0);
    final r = v == null ? null : project(cam, Vec(v[0], v[1], v[2]));
    L.push(o.vectors.push(r?.x ?? 0, r?.y ?? 0, r?.z ?? 0));
    return 1;
  });
  // The exe tests the Selectable box against the frustum; this tests the
  // agent's origin (its uses are render-side).
  b('AgentIsOnScreen', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.setTop(0);
    final r = a == null ? null : project(a.scene.camera, a.world.$1);
    L.push(r != null && r.z > 0 && r.x >= 0 && r.x <= 1 && r.y >= 0 && r.y <= 1);
    return 1;
  });

  // ResourceSetNonPurgable: only gates Unload (no unloading modelled).
  noop('ResourceSetNonPurgable');

  // --- Platform, network, engine (D7, C7) ----------------------------------
  for (final n in [
    'PlatformIsConnectedToInternet',
    'PlatformVideoRecordingReady',
    'IsEditorMode',
    'NetworkAPICloudSyncUserData',
    'NetworkAPICloudSyncResolveLocationConflict',
  ]) {
    constant(n, false);
  }
  constant('ResourceGetURLAsLocal', null);
  constant('SavePrefs', true);
  constant('Execute', -1.0);
  for (final n in [
    'PlatformOpenURL',
    'PlatformOpenAchievementUI',
    'PlatformOpenHelpUI',
    'PlatformReportEpisodesCompleted',
    'PlatformReportIncrementTimesDied',
    'PlatformSetUserContext',
    'PlatformStartVideoRecording',
    'RegisterSuspendCallback',
    'ResourceAdvancePreloadBatch',
    'SoundStartMusicDriftForSceneChange',
    'CameraSettle',
    'ResetEngine',
  ]) {
    noop(n);
  }
  // EngineQuit never calls settop: it returns its own arguments.
  b('EngineQuit', (L) => L.getTop());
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
  final p = s.agentProps(cam.name);
  double value(String k, double d) {
    final v = p.get(symbolOfLua(k))?.value;
    return v is num ? v.toDouble() : d;
  }

  return f32(f32(value('Field of View', 0)) * f32(value('Field of View Scale', 1)));
}
