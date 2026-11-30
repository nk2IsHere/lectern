// Engine functions Ep101's Lua references beyond the other sets: random
// numbers, text agent keys, render queries, a mesh's diffuse texture, scene
// and container removals, Lua-side chore edits, the event-log end path,
// property key removal, device → viewport coordinates.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart' show ChoreData, LocationInfo;
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show PropSet;

import '../lua/containers.dart';
import '../lua/objects.dart';
import '../session/session.dart';
import '../util/math3d.dart';
import 'chores.dart' show choreFileOf;
import 'math.dart';

// The session id is `_time64(NULL)` once at engine init, formatted base 10
// by `GetSessionEventLogName` (GameSession.sessionIdValue; see
// formats/telltale/engine-api/saves.md, "Lua calls").

// `RenderSetFeatureEnabled`'s explicit settings (GameSession's
// display.renderFeatureMap). Nothing reads them yet.

/// The display modes that RenderGetDisplayResolutions lists when they fit
/// in the device, widths and heights in turn. They are the common modes a
/// desktop display offers from 800 × 600 up [INF].
const displayModes = [
  800, 600, 1024, 768, 1280, 720, 1280, 800, 1280, 1024, 1366, 768, //
  1440, 900, 1600, 900, 1680, 1050, 1920, 1080, 1920, 1200, 2560, 1440, //
  2560, 1600, 3840, 2160, //
];

/// The render feature names in index order (see formats/telltale/visual/
/// post.md, "Lua API").
const renderFeatureNames = [
  'normalmap',
  'shadows',
  'shadowshq',
  'dof',
  'glow',
  'motionblur',
  'brush',
  'lowresalpha',
  'lineardepth',
  'shadowlineardepth',
  'particlelineardepth',
];

/// [s]'s `RenderSetFeatureEnabled` settings (feature → enabled).
Map<String, bool> renderFeatures(GameSession s) => s.display.renderFeatureMap;

// alloc-setup: binds once; its closures are what the scripts call.
void bindEngineMiscApi(LuaContext ctx) {
  final s = ctx.session;
  final o = ctx.objects;
  final b = ctx.api.bind;
  bool truthy(Object? v) => v != null && v != false;
  int toInt(LuaThread L, int i) =>
      numberToInt(L.toNumber(i) ?? 0, ctx.vm.profile);

  // --- Random (the engine RNG, shared with math.random) ---------------------
  // RandomFloat(lo, hi): lo + (hi − lo) · u32 · 2⁻³², the u32 read unsigned,
  // stored as a float (see formats/telltale/lua-runtime.md, "The engine
  // generator").
  b('RandomFloat', (L) {
    final lo = f32(L.toNumber(1) ?? 0);
    final hi = f32(L.toNumber(2) ?? 0);
    L.setTop(0);
    final u = s.rng.next() * 2.3283064365386963e-10;
    L.push(f32((hi - lo) * u + lo));
    return 1;
  });
  // RandomInt(a, b): both truncated (_ftol2), swapped if a > b;
  // lo + u32 mod (hi − lo + 1), unsigned.
  b('RandomInt', (L) {
    var lo = toInt(L, 1);
    var hi = toInt(L, 2);
    if (lo > hi) (lo, hi) = (hi, lo);
    L.setTop(0);
    final span = (hi - lo + 1) & 0xFFFFFFFF;
    final r = s.rng.next();
    // span 0 (the full int32 range) divides by zero in the exe.
    L.push(((span == 0 ? r : r % span) + lo).toSigned(32).toDouble());
    return 1;
  });

  // --- Text agents: keys on the agent's props X, created if missing --------
  // (SetKeyValue with create; X's write target is R; see formats/telltale/
  // visual/text.md, "Text agent calls".)
  void textKey(
    String name,
    String key,
    Object? Function(LuaThread L) value,
    String type,
  ) {
    final crc = symbolOfLua(key);
    b(name, (L) {
      final a = ctx.toAgent(L.arg(1));
      final v = value(L);
      L.setTop(0);
      if (a != null) s.propsOf(a).setLocal(crc, type, v);
      return 0;
    });
  }

  // TextSet(a, s): a string or number, else "".
  textKey('TextSet', 'Text String', (L) => luaText(L.toStr(2) ?? ''), 'String');
  // TextSetScale / TextSetWidth: a float.
  textKey(
    'TextSetScale',
    'Text Scale',
    (L) => f32(L.toNumber(2) ?? 0),
    'float',
  );
  textKey(
    'TextSetWidth',
    'Text Width',
    (L) => f32(L.toNumber(2) ?? 0),
    'float',
  );
  // TextSetHorizAlign / TextSetVertAlign: truncated;
  // 1, 2, 3 kept, anything else 0.
  for (final (name, key, type) in [
    (
      'TextSetHorizAlign',
      'Text Alignment Horizontal',
      'EnumHTextAlignmentType',
    ),
    ('TextSetVertAlign', 'Text Alignment Vertical', 'EnumVTextAlignmentType'),
  ]) {
    textKey(name, key, (L) {
      final n = toInt(L, 2);
      return {
        r'$type': type,
        'mVal': n >= 1 && n <= 3 ? n : 0,
        'Baseclass_EnumBase': null,
      };
    }, type);
  }

  // --- Render queries -------------------------------------------------------
  // RenderSetFeatureEnabled(name, on): one of the 11 feature Symbols; an
  // unknown name only sets the ScriptError channel (see formats/telltale/
  // visual/post.md, "Lua API").
  b('RenderSetFeatureEnabled', (L) {
    final crc = symbolOfLua(L.toStr(1) ?? '');
    final on = truthy(L.arg(2));
    L.setTop(0);
    for (final f in renderFeatureNames) {
      if (symbolOfLua(f) == crc) renderFeatures(s)[f] = on;
    }
    return 0;
  });
  // RenderGetQualityLevels(): {1, …, n}, n = 9 with the render caps of
  // shader model 3 and four render targets, else 6. Desktop GPUs have them.
  b('RenderGetQualityLevels', (L) {
    L.setTop(0);
    final t = LuaTable();
    for (var i = 1; i <= 9; i++) {
      t.setInt(i, i.toDouble());
    }
    L.push(t);
    return 1;
  });
  // RenderSetCurQualityLevel(n): the level is ftol(n) < 7 ? 1 : 0.
  // Project.lua passes the prefs' "Render Quality" once per process;
  // `--render-quality` pins the value Lua passes.
  b('RenderSetCurQualityLevel', (L) {
    final v = L.arg(1);
    L.setTop(0);
    s.setRenderQuality(s.display.renderQualityPin ?? (v is num ? v : 0));
    return 0;
  });
  // RenderGetCurQualityLevel(): 9 at level 0, else 1.
  b('RenderGetCurQualityLevel', (L) {
    L.setTop(0);
    L.push(s.display.renderQuality == 0 ? 9.0 : 1.0);
    return 1;
  });
  // RenderGetDeviceResolution(): the device size as an {x, y} table: the
  // window's back buffer, around the screen (see formats/telltale/visual/
  // post.md, "Render area").
  b('RenderGetDeviceResolution', (L) {
    L.setTop(0);
    L.push(
      LuaTable()
        ..set('x', s.display.deviceWidth.toDouble())
        ..set('y', s.display.deviceHeight.toDouble()),
    );
    return 1;
  });
  // RenderGetDisplayResolutions(): the display's modes, a list of {x, y}
  // tables. The exe lists the adapter's modes, which on a desktop display
  // are many (the oracle's 1280×800 display under Wine lists that one mode
  // [ORACLE2 ep201 Treasure Room Intro]). The port has no mode list and
  // answers the common modes that fit in the device, then the device's own
  // size [INF]. Menu_Options' resolution slider runs from the first to the
  // last mode. With one mode its handle's place is 0/0, a NaN box that the
  // pick finds under every point of the Audio/Display page.
  b('RenderGetDisplayResolutions', (L) {
    L.setTop(0);
    final w = s.display.deviceWidth, h = s.display.deviceHeight;
    // alloc: the answer's list of modes, made per call (the menu's open)
    final modes = LuaTable();
    var n = 0, own = false;
    for (var i = 0; i <= displayModes.length; i += 2) {
      final last = i == displayModes.length;
      final x = last ? w : displayModes[i], y = last ? h : displayModes[i + 1];
      if (last ? own : x > w || y > h) continue;
      own = own || (x == w && y == h);
      // alloc: one mode's table
      final mode = LuaTable();
      // alloc: its width, a Lua number
      mode.set('x', x.toDouble());
      // alloc: its height, a Lua number
      mode.set('y', y.toDouble());
      modes.setInt(++n, mode);
    }
    L.push(modes);
    return 1;
  });
  // DeviceToViewport(v): window-normalised → render-area normalised:
  // p = trunc(window size · v), minus the render area's offset
  // ((device − screen) / 2), over the render area size; z 0. The window is
  // the device here, as the exe's windowed client area is its back buffer.
  b('DeviceToViewport', (L) {
    final v = L.arg(1);
    double x = 0, y = 0;
    final u = o.vectors.of(v);
    if (u != null) {
      x = u[0];
      y = u[1];
    } else if (v is LuaTable) {
      final t = luaToVec(o, v)!;
      x = t.x;
      y = t.y;
    }
    L.setTop(0);
    final (winW, winH) = (s.display.deviceWidth, s.display.deviceHeight);
    final (devW, devH) = (s.display.deviceWidth, s.display.deviceHeight);
    final (w, h) = (s.display.renderWidth, s.display.renderHeight);
    final px = f32(winW.toDouble() * x).truncate();
    final py = f32(winH.toDouble() * y).truncate();
    final ox = (devW - w) ~/ 2, oy = (devH - h) ~/ 2;
    L.push(o.vectors.push(f32((px - ox) / w), f32((py - oy) / h), 0));
    return 1;
  });

  // --- MeshGetDiffuseTexture(mesh) -------------------------------------------
  // The first triangle set's slot-0 texture, mTextures[0][set0.mTxIndex[0]];
  // nil for a missing mesh or a negative index (see formats/telltale/
  // engine-api/frame.md, "Resource handles from Lua values").
  b('MeshGetDiffuseTexture', (L) {
    final mesh = _meshFileOf(ctx, L.arg(1));
    L.setTop(0);
    final tex = mesh == null ? null : _diffuseOf(s, mesh);
    L.push(
      tex == null ? null : o.handleTable(o.handleRef(symbolOfLua(tex), tex)),
    );
    return 1;
  });

  // --- SceneDeleteAgent(scene, name) -----------------------------------------
  // A string or number name (an agent table is "", which matches nothing);
  // the AgentInfo by name Symbol; its agent destroyed and the info removed
  // at once (see formats/telltale/engine-api/scenes.md, "Open, add and
  // remove").
  b('SceneDeleteAgent', (L) {
    final scene = ctx.toScene(L.arg(1));
    final crc = symbolOfLua(L.toStr(2) ?? '');
    L.setTop(0);
    if (scene == null) return 0;
    final info = scene.agentData
        .where((d) => symbolOfLua(d.name) == crc)
        .firstOrNull;
    if (info != null) s.scenes.deleteNow(scene, info);
    return 0;
  });

  // --- PropertyGetKeyPropertySet(set, key) ----------------------------------
  b('PropertyGetKeyPropertySet', (L) {
    final set = ctx.toPropSet(L.arg(1));
    final crc = o.symbols.luaToSymbol(L.arg(2));
    L.setTop(0);
    final owner = set == null ? null : keyPropertySet(set, crc);
    L.push(owner == null ? null : ctx.propSetTable(owner));
    return 1;
  });

  // --- ContainerRemoveElement(c, k [, set]) (see formats/telltale/
  // engine-api/frame.md, "Containers") ---------------------------------------
  b('ContainerRemoveElement', (L) {
    final n = L.getTop();
    if (n == 3) {
      // The owning set is marked modified (+0x4 |= 0x100) unless 0x200.
      final set = ctx.toPropSet(L.arg(3));
      if (set != null && set.flags & 0x200 == 0) set.flags |= 0x100;
    }
    final c = switch (o.cache.objectOf(L.arg(1))) {
      final ContainerRef r => r,
      _ => null,
    };
    final k = L.arg(2);
    int? index;
    if (k is String && c != null && c.keyed) {
      // An exact, case-sensitive key (GetKey +0x34 as a String); a miss
      // removes nothing.
      for (var i = 0; i < c.length; i++) {
        if (c.keyAt(i) == k) {
          index = i;
          break;
        }
      }
    } else {
      index = toInt(L, 2);
    }
    L.setTop(0);
    if (c != null && index != null) containerRemoveAt(c, index);
    return 0;
  });

  // --- Chores -----------------------------------------------------------------
  ChoreData? choreOf(Object? v) {
    final f = choreFileOf(ctx, v);
    return f == null ? null : s.slice.chore(f);
  }

  // ChoreSetLength(chore, len): Chore::SetLength; true when the chore
  // loaded (see formats/telltale/chore.md, "Lua-side chore edits").
  b('ChoreSetLength', (L) {
    final c = choreOf(L.arg(1));
    final len = f32(L.toNumber(2) ?? 0);
    L.setTop(0);
    c?.setLength(len);
    L.push(c != null);
    return 1;
  });
  // ChoreRemoveAgent(chore, name): the agent by name Symbol removed (its
  // resources stay); true when removed.
  b('ChoreRemoveAgent', (L) {
    final c = choreOf(L.arg(1));
    final name = L.toStr(2) ?? '';
    L.setTop(0);
    final i = c?.findAgent(name) ?? -1;
    if (i >= 0) {
      c!
        ..markEdited()
        ..agents.removeAt(i);
    }
    L.push(i >= 0);
    return 1;
  });
  // ChoreAddAttachmentKey(chore, agent, time, attachTo, node [, tangent
  // [, transient [, pos, quat]]]): a "Scene: Location Info" key on
  // the agent's properties resource (the resource named after it; none →
  // nothing). The value is created as a property (kind 5, 0x500000; transient
  // 0x100000 or persistent 0x80000). The key's transform: pos/quat when
  // given, else the live agent's world transform (identity without one);
  // with an attachment agent it is taken relative to that agent (identity
  // when it isn't found); without one the node is the root. Returns nothing.
  b('ChoreAddAttachmentKey', (L) {
    final n = L.getTop();
    final c = choreOf(L.arg(1));
    final agent = L.toStr(2) ?? '';
    final time = f32(L.toNumber(3) ?? 0);
    final attachTo = L.toStr(4) ?? '';
    final node = L.toStr(5) ?? '';
    // LuaToTangentMode: 0..3 → 1..4; else 0 (AddSample: 2).
    var tangent = 1;
    if (n > 5) {
      final t = L.toNumber(6);
      final i = t == null ? -1 : numberToInt(t, ctx.vm.profile);
      tangent = i >= 0 && i <= 3 ? i + 1 : 0;
    }
    final transient = n > 6 && truthy(L.arg(7));
    (Vec, Quat)? given;
    if (n > 8) {
      given = (
        luaToVec(o, L.arg(8)) ?? Vec.zero,
        luaToQuat(o, L.arg(9)) ?? Quat.identity,
      );
    }
    L.setTop(0);
    if (c == null) return 0;
    final i = c.findAgent(agent);
    if (i < 0) return 0;
    final res = c.resourceNamed(c.agents[i].name);
    if (res == null) return 0;
    c.markEdited();
    final (Vec, Quat) world =
        given ??
        (s.scenes.findAgent(agent)?.world ?? (Vec.zero, Quat.identity));
    LocationInfo info;
    if (attachTo.isEmpty) {
      info = LocationInfo(
        '',
        LocationInfo.rootNode,
        _q(world.$2),
        _v(world.$1),
      );
    } else {
      final nodeSym = hex64(symbolOfLua(node));
      final parent = s.scenes.findAgent(attachTo);
      if (parent == null) {
        info = LocationInfo(
          attachTo,
          nodeSym,
          const [0, 0, 0, 1],
          const [0, 0, 0],
        );
      } else {
        final (pp, pq) = parent.world;
        final inv = pq.conj;
        info = LocationInfo(
          attachTo,
          nodeSym,
          _q(inv * world.$2),
          _v(inv.rotate(world.$1 - pp)),
        );
      }
    }
    res.addSample(
      'Scene: Location Info',
      'LocationInfo',
      time,
      info.toJson(),
      tangent: tangent,
      newFlags: transient ? 0x5500000 : 0x5480000,
    );
    return 0;
  });

  // --- Event logs (the end-of-episode path) ----------------------------------
  // GetSessionEventLogName(name): name .. "_" .. the session id in base 10.
  b('GetSessionEventLogName', (L) {
    final name = L.toStr(1) ?? '';
    L.setTop(0);
    // Taken on first use (the player's clock reads the session, which is
    // still being built at engine init); only its first use is observable.
    L.push('${name}_${s.sessionIdValue ??= s.time()}');
    return 1;
  });
  // ProcessLogsForUpload(b): true when an enabled manager with the upload
  // service up queued a log; there is no upload service here, so false.
  b('ProcessLogsForUpload', (L) {
    L.setTop(0);
    L.push(false);
    return 1;
  });

  // --- AgentRemovePropertyKeyValues(a, setA [, setB]) -----------------------
  // The keys of setB (setA unless exactly three arguments; with parents)
  // that setA has are removed from the agent's props, i.e. its runtime set
  // R (RemoveKey follows X's write target), so the scene and class values
  // show again. Extra arguments (Light Color, …) are ignored. Nothing when
  // setA is the agent's own props (see formats/telltale/engine-api/
  // properties.md, "PropertyRemove").
  b('AgentRemovePropertyKeyValues', (L) {
    final n = L.getTop();
    final a = ctx.toAgent(L.arg(1));
    final setA = ctx.toPropSet(L.arg(2));
    final setB = n == 3 ? ctx.toPropSet(L.arg(3)) : setA;
    L.setTop(0);
    if (a == null || setA == null || setB == null) return 0;
    final x = s.propsOf(a);
    if (identical(x, setA)) return 0;
    for (final k in setB.keys()) {
      if (setA.has(k)) x.endTarget.removeKey(k);
    }
    return 0;
  });
}

List<double> _v(Vec v) => [v.x, v.y, v.z];
List<double> _q(Quat q) => [q.x, q.y, q.z, q.w];

/// `PropertySet::GetKeyPropertySet`: the first parent (in order)
/// that has [crc] — itself when none of its parents does, else that
/// parent's own answer — and [set] only when no parent has the key.
PropSet? keyPropertySet(PropSet set, int crc, [Set<PropSet>? seen]) {
  seen ??= {};
  if (!seen.add(set)) return null;
  for (final p in set.parents) {
    if (!p.has(crc)) continue;
    return p.parents.any((q) => q.has(crc)) ? keyPropertySet(p, crc, seen) : p;
  }
  return set.own(crc) != null ? set : null;
}

/// A container's `RemoveElement(i)` (vtable +0x48): a DCArray shifts down
/// from i and drops its last element, so i ≥ size − 1 drops the last (i < 0
/// is taken as element 0); a List erases the i-th node, the first for i < 0
/// and nothing for i ≥ size; a Set or Map erases the i-th entry, nothing
/// out of range.
void containerRemoveAt(ContainerRef c, int i) {
  final e = c.entries;
  if (e.isEmpty) return;
  if (c.isArray) {
    e.removeAt(i < 0 ? 0 : (i >= e.length - 1 ? e.length - 1 : i));
  } else if (c.isList) {
    if (i < e.length) e.removeAt(i < 0 ? 0 : i);
  } else if (i >= 0 && i < e.length) {
    e.removeAt(i);
  }
  c.mutated();
}

/// `LuaToHandle<D3DMesh>`: a handle table's file, or a name with
/// `.d3dmesh` set when it has no extension.
String? _meshFileOf(LuaContext ctx, Object? v) {
  final h = ctx.objects.handleOf(v);
  if (h != null) return h.file ?? ctx.session.fileOfCrc(h.crc);
  final name = v is String
      ? v
      : v is double
      ? numberToString(v, ctx.vm.profile)
      : null;
  if (name == null || name.isEmpty) return null;
  return name.split('/').last.contains('.') ? name : '$name.d3dmesh';
}

final _diffuse = Expando<Map<String, String?>>('mesh diffuse');

/// The `.d3dtx` name of [mesh]'s first triangle set's diffuse texture, from
/// the slice glb (material `<mesh>#0`: `mTxIndex[0]`, its base colour
/// image's sidecar name); null without the mesh or the texture.
String? _diffuseOf(
  GameSession s,
  String mesh,
) => (_diffuse[s] ??= {}).putIfAbsent(mesh.toLowerCase(), () {
  final stem = mesh.substring(
    0,
    mesh.toLowerCase().endsWith('.d3dmesh') ? mesh.length - 8 : mesh.length,
  );
  var f = File(sliceFile(s.slice.root, 'meshes/$stem.glb'));
  if (!f.existsSync()) {
    final want = '$stem.glb'.toLowerCase();
    final hit = sliceListing(s.slice.root, 'meshes')
        .whereType<File>()
        .where((e) => e.uri.pathSegments.last.toLowerCase() == want)
        .firstOrNull;
    if (hit == null) return null;
    f = hit;
  }
  final j = _glbJson(f.readAsBytesSync());
  if (j == null) return null;
  final materials = (j['materials'] as List?) ?? const [];
  final m = materials
      .cast<Map>()
      .where((m) => (m['name'] as String? ?? '').endsWith('#0'))
      .firstOrNull;
  if (m == null) return null;
  final tt = ((m['extras'] as Map?)?['telltale'] as Map?) ?? const {};
  final tx = tt['mTxIndex'];
  if (tx is List && tx.isNotEmpty && (tx[0] as num) < 0) return null;
  final bct = (m['pbrMetallicRoughness'] as Map?)?['baseColorTexture'] as Map?;
  if (bct == null) return null;
  final texture = (j['textures'] as List)[bct['index'] as int] as Map;
  final uri =
      ((j['images'] as List)[texture['source'] as int] as Map)['uri'] as String;
  final png = File.fromUri(f.uri.resolve(uri));
  final side = File('${png.path.substring(0, png.path.length - 4)}.json');
  if (side.existsSync()) {
    final n = (jsonDecode(side.readAsStringSync()) as Map)['name'];
    if (n is String) return n;
  }
  final last = png.uri.pathSegments.last;
  return '${last.substring(0, last.length - 4)}.d3dtx';
});

Map<String, Object?>? _glbJson(Uint8List b) {
  if (b.length < 20) return null;
  final d = ByteData.sublistView(b);
  if (d.getUint32(0, Endian.little) != 0x46546c67) return null;
  final n = d.getUint32(12, Endian.little);
  return jsonDecode(utf8.decode(b.sublist(20, 20 + n))) as Map<String, Object?>;
}
