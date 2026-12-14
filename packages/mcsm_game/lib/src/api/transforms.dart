// Agent transforms and attachments (see formats/telltale/engine-api/
// agents.md, "Transforms and math"). Setters write the
// node at once and no property; getters read the world through the parents.
// A bone-node parent places the child at that bone as posed now
// (GameAgent.world); a node argument (FindNode) reads the bones as posed.

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart' show LocationInfo;
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show locationEquals;
import 'package:prismarine_math/libm.dart' as libm;
import 'package:vector_math/vector_math.dart' show Quaternion;

import '../lua/objects.dart';
import '../scenes/scenes.dart';
import '../scenes/season.dart' show GameExe;
import '../session/session.dart';
import '../util/math3d.dart';
import 'math.dart';

final _location = symbolOfLua('Scene: Location Info');

/// [GameAgent.worldInto] and [GameAgent.nodeFrameInto] of an attach.
final _attachScratch = Float64List(14);
final _attachFrame = FrameAcc();

/// The node Symbol of the last attach in 16 hex digits.
int _hexNode = 0;
String? _hexNodeText;

String _hexOfNode(int node) {
  if (_hexNodeText == null || node != _hexNode) {
    _hexNode = node;
    _hexNodeText = hex64(node);
  }
  return _hexNodeText!;
}

/// The agent's skeleton node [name] (its name or Symbol, as FindNode
/// compares joint Symbols) in the agent's space as posed now (joints the
/// pose lacks at rest), or null without a skeleton or such a joint. The
/// node FindNode returns is the joint's live node (+0x60), so its transform
/// is the animated one (see formats/telltale/engine-api/walking.md, "The
/// look-at node") [ORACLE Maya's wrist_R moves with her animation].
(Vec, Quat)? _findNode(GameSession s, GameAgent a, String name) {
  if (name.isEmpty || a.data.skeleton == null) return null;
  final m = s.runtime.world.jointLocal(a.name, name);
  if (m == null) return null;
  final t = m.getTranslation();
  final q = Quaternion.fromRotation(m.getRotation())..normalize();
  return (Vec(t.x, t.y, t.z), Quat(q.x, q.y, q.z, q.w));
}

/// A node's offset from [a]'s root (FindNode: the bones as posed,
/// then the additional nodes), or null.
Vec? nodeOffset(GameSession s, GameAgent a, String name) =>
    _findNode(s, a, name)?.$1 ?? a.additionalNodes[name.toLowerCase()];

// alloc-setup: binds once; its closures are what the scripts call.
void bindTransformApi(LuaContext ctx) {
  final s = ctx.session;
  final o = ctx.objects;
  final b = ctx.api.bind;
  GameAgent? agent(LuaThread L) => ctx.toAgent(L.arg(1));
  Vec vec(LuaThread L, int i) => luaToVec(o, L.arg(i)) ?? Vec.zero;
  int pushV(LuaThread L, Vec? v) {
    L.setTop(0);
    L.push(v == null ? null : pushVec(o, v));
    return 1;
  }

  int none(LuaThread L) {
    L.setTop(0);
    return 0;
  }

  Vec deg(Quat q) {
    final (x, y, z) = q.toEuler();
    return Vec(f32(x * radToDeg), f32(y * radToDeg), f32(z * radToDeg));
  }

  Quat euler(Vec d) => Quat.fromEuler(
    f32(d.x * degToRad),
    f32(d.y * degToRad),
    f32(d.z * degToRad),
  );

  /// The world frame [a]'s local transform is in (its parent's node, or
  /// the parent), or null without a parent.
  (Vec, Quat)? parentWorld(GameAgent a) => a.parentFrame;

  b('AgentGetWorldPos', (L) {
    final a = agent(L);
    final node = L.toStr(2) ?? '';
    if (a == null) return pushV(L, null);
    final (wp, wq) = a.world;
    if (node.isEmpty) return pushV(L, wp);
    // FindNode: the bones, then the additional nodes.
    final r = nodeOffset(s, a, node);
    if (r == null) s.log('ScriptError: AgentGetWorldPos: no node $node');
    return pushV(L, r == null ? null : wp + wq.rotate(r));
  });
  // AgentDistanceToAgent: both agents' world positions (each
  // node's world transform brought up to date first), then sqrtss of
  // (dy² + dx²) + dz² of the first minus the second, in float32; 0 when
  // either agent is missing. Ep103's CombatCreeperAI.lua is the caller.
  b('AgentDistanceToAgent', (L) {
    final a = ctx.toAgent(L.arg(1));
    final c = ctx.toAgent(L.arg(2));
    L.setTop(0);
    if (a == null || c == null) {
      L.push(0.0);
      return 1;
    }
    final d = a.world.$1 - c.world.$1;
    L.push(f32(math.sqrt(d.lengthSqYx)));
    return 1;
  });
  b('AgentSetWorldPos', (L) {
    final a = agent(L);
    final v = luaToVec(o, L.arg(2)) ?? Vec.zero;
    if (a != null) {
      final pw = parentWorld(a);
      a.localPos = pw == null ? v : pw.$2.conj.rotate(v - pw.$1);
    }
    return none(L);
  });
  b('AgentGetRot', (L) {
    final a = agent(L);
    final node = L.toStr(2) ?? '';
    if (a == null) return pushV(L, null);
    if (node.isEmpty) return pushV(L, deg(a.localQuat));
    final r = _findNode(s, a, node);
    return pushV(L, r == null ? Vec.zero : deg(r.$2));
  });
  b('AgentSetRot', (L) {
    final a = agent(L);
    final v = luaToVec(o, L.arg(2));
    if (a != null && (L.toStr(3) ?? '').isEmpty) {
      a.localQuat = v == null ? Quat.identity : euler(v);
    }
    return none(L);
  });
  b('AgentGetQuat', (L) {
    final a = agent(L);
    L.setTop(0);
    L.push(a == null ? null : quatTable(a.localQuat));
    return 1;
  });
  b('AgentSetRotFromQuat', (L) {
    final a = agent(L);
    final q = luaToQuat(o, L.arg(2)) ?? Quat.identity;
    if (a != null && (L.toStr(3) ?? '').isEmpty) a.localQuat = q;
    return none(L);
  });
  b('AgentGetWorldRot', (L) {
    final a = agent(L);
    return pushV(L, a == null ? null : deg(a.world.$2));
  });
  void setWorldRot(GameAgent a, Quat w) {
    final pw = parentWorld(a);
    a.localQuat = pw == null ? w : pw.$2.conj * w;
  }

  b('AgentSetWorldRot', (L) {
    final a = agent(L);
    final v = luaToVec(o, L.arg(2));
    if (a != null) setWorldRot(a, v == null ? Quat.identity : euler(v));
    return none(L);
  });
  b('AgentGetWorldRotQuat', (L) {
    final a = agent(L);
    L.setTop(0);
    L.push(a == null ? null : quatTable(a.world.$2));
    return 1;
  });
  b('AgentSetWorldRotFromQuat', (L) {
    final a = agent(L);
    final q = luaToQuat(o, L.arg(2)) ?? Quat.identity;
    if (a != null) setWorldRot(a, q);
    return none(L);
  });
  b('AgentLocalToWorld', (L) {
    final a = agent(L);
    if (a == null) return pushV(L, null);
    final (wp, wq) = a.world;
    return pushV(L, wp + wq.rotate(vec(L, 2)));
  });
  b('AgentWorldToLocal', (L) {
    final a = agent(L);
    if (a == null) return pushV(L, null);
    final (wp, wq) = a.world;
    return pushV(L, wq.conj.rotate(vec(L, 2) - wp));
  });
  // AgentRotateToLocal: conj(worldQuat)·v.
  b('AgentRotateToLocal', (L) {
    final a = agent(L);
    if (a == null) return pushV(L, null);
    return pushV(L, a.world.$2.conj.rotate(vec(L, 2)));
  });
  for (final (name, axis) in [
    ('AgentGetForwardVec', const Vec(0, 0, 1)),
    ('AgentGetRightVec', const Vec(-1, 0, 0)),
  ]) {
    b(name, (L) {
      final a = agent(L);
      final world = L.getTop() == 2 && L.arg(2) != null && L.arg(2) != false;
      if (a == null) return pushV(L, null);
      return pushV(L, (world ? a.world.$2 : a.localQuat).rotate(axis));
    });
  }
  b('AgentIncYRot', (L) {
    final a = agent(L);
    final ang = f32((L.toNumber(2) ?? 0) * degToRad);
    if (a != null) {
      a.localQuat = a.localQuat * axisAngle(const Vec(0, 1, 0), f32(ang * 0.5));
    }
    return none(L);
  });
  b('AgentIncRot', (L) {
    final a = agent(L);
    final axis = vec(L, 2);
    final ang = f32((L.toNumber(3) ?? 0) * degToRad);
    if (a != null) a.localQuat = a.localQuat * axisAngle(axis, f32(ang * 0.5));
    return none(L);
  });
  b('AgentGetAnglesTo', (L) {
    final a = agent(L);
    final target = vec(L, 2);
    final offset = L.getTop() >= 3 ? vec(L, 3) : Vec.zero;
    L.setTop(0);
    if (a == null) {
      L.push(0.0);
      L.push(0.0);
      return 2;
    }
    final (wp, wq) = a.world;
    final d = wq.conj.rotate(target - (wp + offset));
    final n = d.normalized();
    L.push(f32(f32(libm.atan2(n.x, n.z)) * radToDeg));
    L.push(f32(-f32(libm.asin(n.y)) * radToDeg));
    return 2;
  });
  // AgentGetLookAtPosition: "Look-at Target Node Name", else nil; a
  // skeleton, else nil; the node found or created
  // (FindOrCreateAdditionalNode) → its world position.
  b('AgentGetLookAtPosition', (L) {
    final a = agent(L);
    if (a == null) return pushV(L, null);
    final v = s.propsOf(a).get(symbolOfLua('Look-at Target Node Name'));
    final name = v?.value;
    if (name is! String || name.isEmpty || a.data.skeleton == null) {
      return pushV(L, null);
    }
    final r =
        _findNode(s, a, name)?.$1 ??
        a.additionalNodes.putIfAbsent(name.toLowerCase(), () => Vec.zero);
    final (wp, wq) = a.world;
    return pushV(L, wp + wq.rotate(r));
  });
  b('AgentHasNode', (L) {
    final a = agent(L);
    final name = L.toStr(2) ?? '';
    L.setTop(0);
    L.push(a != null && _findNode(s, a, name) != null);
    return 1;
  });
  b('AgentGetCamera', (L) {
    final cam = agent(L)?.scene.camera;
    L.setTop(0);
    L.push(cam == null ? null : ctx.agentTable(cam));
    return 1;
  });

  // --- Attachments: through the runtime Location Info (see formats/telltale/
  // scene.md, "One attach channel") -----------------------------------------

  void attach(GameAgent child, GameAgent? parent, int node, bool keepWorld) {
    final rt = s.runtime.agentRuntimeSet(child.name, entry: child.data);
    final cur = s.propsOf(child).get(_location)?.value;
    final stored = cur is Map ? cur['mInitialLocalTransform'] : null;
    final t = child.localTransform;
    var px = t[0], py = t[1], pz = t[2];
    var qx = t[3], qy = t[4], qz = t[5], qw = t[6];
    if (keepWorld) {
      // Kept in world space under the new frame: the node's when attached to
      // a node. WeaponRanged.lua attaches a hit arrow to the target's "root"
      // bone, reads its place there back and clamps it; measured against the
      // agent's own frame the arrow would float beside the target under the
      // bone.
      final w = _attachScratch, f = _attachFrame;
      child.worldInto(w, 0);
      if (parent == null) {
        f.set(0, 0, 0, 0, 0, 0, 1);
      } else {
        parent.nodeFrameInto(node, w, 7);
        f.set(w[7], w[8], w[9], w[10], w[11], w[12], w[13]);
      }
      f
        ..toLocal(w[0], w[1], w[2])
        ..toLocalRotation(w[3], w[4], w[5], w[6]);
      px = f.lx;
      py = f.ly;
      pz = f.lz;
      qx = f.lqx;
      qy = f.lqy;
      qz = f.lqz;
      qw = f.lqw;
    } else if (stored is Map) {
      List<double> l(Object? v) => [
        for (final x in (v as List? ?? const [])) (x as num).toDouble(),
      ];
      final r = l(stored['mRot']), t = l(stored['mTrans']);
      if (r.length == 4) {
        qx = r[0];
        qy = r[1];
        qz = r[2];
        qw = r[3];
      }
      if (t.length == 3) {
        px = t[0];
        py = t[1];
        pz = t[2];
      }
    }
    final agent = parent?.name ?? '';
    final nodeHex = _hexOfNode(node);
    // An equal value writes nothing (PropSet.setLocal) and is not made.
    if (!locationEquals(
      rt.localTarget(_location)?.value,
      agent,
      nodeHex,
      qx,
      qy,
      qz,
      qw,
      px,
      py,
      pz,
    )) {
      rt.setLocal(_location, 'LocationInfo', {
        r'$type': 'LocationInfo',
        'mAttachmentAgent': agent,
        'mAttachmentNode': {r'$sym': nodeHex},
        'mInitialLocalTransform': {
          r'$type': 'Transform',
          'mRot': [qx, qy, qz, qw],
          'mTrans': [px, py, pz],
        },
      });
    }
    // The Location Info key callback re-parents the node now;
    // the agent props' pending callback runs here too, so a later flush
    // doesn't re-apply this transform over Lua's next moves.
    child
      ..attachTo(parent, node: node)
      ..placeLocal(px, py, pz, qx, qy, qz, qw);
    s.runtime.props.flushSet(rt, s.keyCallbackRunner);
    s.runtime.props.flushKey(s.propsOf(child), _location, s.keyCallbackRunner);
    // AgentAttach moves the node itself, so the world model (our mirror of
    // the node tree) records the attachment now, also for an
    // agent not set up yet, whose Location Info key has no callback: a
    // target GenerateLookAtTargets makes and attaches inside its owner's
    // setup is set up only at the end of the pass (SceneManager.setUp), and
    // the owner's face chore holds it at face height from the first frame
    // [ORACLE ep107 Town Excavated Dawn: the first active frame has every
    // obj_lookAtTownsperson<n> at (0, 1.7979, 1.5) under its owner].
    if (LocationInfo.parse(rt.get(_location)?.value) case final li?) {
      s.runtime.world.noteLocation(
        child.name,
        parent == null ? li.detached : li,
      );
    }
  }

  bool keep(LuaThread L, int i) =>
      L.getTop() < i || (L.arg(i) != null && L.arg(i) != false);

  b('AgentAttach', (L) {
    final child = agent(L), parent = ctx.toAgent(L.arg(2));
    final k = keep(L, 3);
    if (child != null && parent != null) attach(child, parent, 0, k);
    return none(L);
  });
  b('AgentAttachToNode', (L) {
    final child = agent(L), parent = ctx.toAgent(L.arg(2));
    final node = o.symbols.luaToSymbol(L.arg(3));
    final k = keep(L, 4);
    if (child != null && parent != null) attach(child, parent, node, k);
    return none(L);
  });
  b('AgentDetach', (L) {
    final a = agent(L);
    final k = keep(L, 2);
    if (a != null) attach(a, null, 0, k);
    return none(L);
  });
  b('AgentGetParent', (L) {
    final p = agent(L)?.parent;
    L.setTop(0);
    L.push(p == null || !p.alive ? null : ctx.agentTable(p));
    return 1;
  });
  b('AgentGetParentNode', (L) {
    final a = agent(L);
    L.setTop(0);
    final p = a?.parent;
    L.push(
      p == null
          ? null
          : o.symbols.push(
              a!.parentNode == 0 ? symbolOfLua(p.name) : a.parentNode,
            ),
    );
    return 1;
  });
  int rootJoints(GameAgent a) {
    final stem = a.data.skeleton;
    final sk = stem == null ? null : s.slice.skeleton(stem);
    return sk == null ? 0 : sk.joints.where((j) => j.parent < 0).length;
  }

  b('AgentGetChildren', (L) {
    final a = agent(L);
    L.setTop(0);
    final kids = [
      for (final c in a?.children ?? const <GameAgent>[])
        if (c.alive) c,
      // A skeletal agent's root bone nodes hang under its node, owned by the
      // agent, attached at creation (so last, the list being newest-first).
      // [INF] The shipped QuickTimeEvent_UI does
      // ipairs(AgentGetChildren(<skinned arrow>)) with no nil check.
      if (a != null) ...List.filled(rootJoints(a), a),
    ];
    if (kids.isEmpty) {
      L.push(null);
      return 1;
    }
    final t = LuaTable();
    for (var i = 0; i < kids.length; i++) {
      t.setInt(i + 1, ctx.agentTable(kids[i]));
    }
    L.push(t);
    return 1;
  });
  // AgentGetAttachments: the attached agents breadth-first, as a table,
  // empty without attachments (the table is made whatever the walk found);
  // nil only without an agent (see formats/telltale/engine-api/agents.md,
  // "Other agent calls").
  b('AgentGetAttachments', (L) {
    final a = agent(L);
    L.setTop(0);
    if (a == null) {
      L.push(null);
      return 1;
    }
    final out = <GameAgent>[];
    final queue = [...a.children];
    while (queue.isNotEmpty) {
      final c = queue.removeAt(0);
      if (c.alive) out.add(c);
    }
    final t = LuaTable();
    for (var i = 0; i < out.length; i++) {
      t.setInt(i + 1, ctx.agentTable(out[i]));
    }
    L.push(t);
    return 1;
  });

  // --- Scene AgentInfo bindings (see formats/telltale/engine-api/scenes.md,
  // "Open, add and remove") -------------------------------------------------

  b('SceneCaptureAgentInfo', (L) {
    final a = ctx.toAgent(L.arg(2));
    final n = L.getTop() >= 3 ? (L.toNumber(3) ?? 0).truncate() : 0;
    final mask = n == 1 || n == 2 ? n : 0x0fffffff;
    if (a != null) {
      final sp = s.runtime.agentSceneSet(a.name, entry: a.data);
      if (mask & 1 != 0) {
        final p = a.localPos, q = a.localQuat;
        final cur = s.propsOf(a).get(_location)?.value;
        sp.forceLocal(_location, 'LocationInfo', {
          r'$type': 'LocationInfo',
          'mAttachmentAgent': cur is Map ? cur['mAttachmentAgent'] ?? '' : '',
          'mAttachmentNode': cur is Map
              ? cur['mAttachmentNode'] ?? {r'$sym': '0000000000000000'}
              : {r'$sym': '0000000000000000'},
          'mInitialLocalTransform': {
            r'$type': 'Transform',
            'mRot': [q.x, q.y, q.z, q.w],
            'mTrans': [p.x, p.y, p.z],
          },
        });
      }
      if (mask & 2 != 0) {
        sp.forceLocal(
          symbolOfLua('Scene: Start Visibility'),
          'bool',
          !a.hidden,
        );
      }
    }
    return none(L);
  });
  b('SceneSetAgentStartPosition', (L) {
    final scene = ctx.toScene(L.arg(1));
    final name = L.toStr(2) ?? '';
    final p = Vec(
      f32(L.toNumber(3) ?? 0),
      f32(L.toNumber(4) ?? 0),
      f32(L.toNumber(5) ?? 0),
    );
    final low = name.toLowerCase();
    final entry = scene?.agentData.where((d) => d.nameLower == low).firstOrNull;
    if (entry != null) {
      final sp = s.runtime.agentSceneSet(name, entry: entry);
      final cur = sp.get(_location)?.value;
      final m = cur is Map
          ? Map<String, Object?>.from(cur)
          : <String, Object?>{r'$type': 'LocationInfo', 'mAttachmentAgent': ''};
      final tr = Map<String, Object?>.from(
        (m['mInitialLocalTransform'] as Map?) ??
            {
              r'$type': 'Transform',
              'mRot': [0.0, 0.0, 0.0, 1.0],
            },
      )..['mTrans'] = [p.x, p.y, p.z];
      m['mInitialLocalTransform'] = tr;
      sp.setLocal(_location, 'LocationInfo', m);
    }
    return none(L);
  });

  // Traced in Minecraft2.exe only (formats/s2/bindings.md); on another exe
  // the names keep the bindings above or their stubs.
  final mc2 = ctx.api.tracedIn(GameExe.minecraft2);
  // AgentRotateToWorld(agent, v): v turned by the agent's world rotation
  // (no translation), nil without an agent (formats/s2/bindings.md,
  // "Pathing and movers").
  mc2('AgentRotateToWorld', (L) {
    final a = ctx.toAgent(L.arg(1));
    final v = luaToVec(ctx.objects, L.arg(2)) ?? Vec.zero;
    L.setTop(0);
    L.push(a == null ? null : pushVec(ctx.objects, a.world.$2.rotate(v)));
    return 1;
  });
  // AgentIsAncestor(agent, ancestor): whether the second is a parent, or a
  // parent's parent and so on, of the first; nil without both
  // (formats/s2/bindings.md,
  // "Past CaveWonders"). The end of the episode's cover flow asks it, in
  // both exes [ORACLE ep101 adv_forestTreehouse].
  ctx.api.bind('AgentIsAncestor', (L) {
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
}
