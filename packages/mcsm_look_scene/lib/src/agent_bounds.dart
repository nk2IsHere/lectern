// Agents' bounds read flutter_scene's render layer (0.24.3 is pinned).
// ignore_for_file: invalid_use_of_internal_member
import 'dart:typed_data';

import 'package:flutter_scene/scene.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/render/render_scene.dart'
    show RenderItem, RenderScene;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:vector_math/vector_math.dart';

/// One agent's drawables and its per-frame boxes.
class AgentBody {
  AgentBody(this.agent, this.node, this.meshes);
  final String agent;
  final Node node;
  final List<MeshBounds> meshes;

  /// The render items in the agent's own subtree (not under another agent).
  final items = <RenderItem>[];
  final skins = <Skin>[];

  // [AgentBounds._collect]: this collect's items, and whether [items] and
  // what derives from them were built yet.
  final _fresh = <RenderItem>[];
  bool _collected = false;

  /// Palette bone (name or Symbol hex) → (joint, inverse bind matrix).
  final bones = <String, (Node, Matrix4)>{};

  /// The items [AgentBounds.outside] may cull: the agent's skinned meshes
  /// with [SkinnedMeshBounds].
  final bounded = Set<RenderItem>.identity();

  // Per frame (AgentBounds.beginFrame): the exe's corners.
  int _frame = -1;
  List<Vector3>? _corners;
  bool _degenerate = false;

  // The palette entries with vertices whose bone resolves, by bone slot.
  final _entries = <(int, PaletteSphere, Vector3)>[];

  // [AgentBounds._computeCorners]' per-frame bone matrices and which slots
  // this frame computed (a stamp per slot).
  final _skinScratch = <Matrix4>[];
  Int32List _skinDone = Int32List(0);
  int _skinStamp = 0;
  final _slots = <(Node, Matrix4)>[];

  // The cull box: each joint's box (joint space) over the bounded meshes,
  // placed per frame (flutter_scene's world frame).
  final _cullJoints = <(Node, Float64List)>[];
  int _cullFrame = -1;
  final _cull = Aabb3();

  // [AgentBounds.outside]'s last answer and the frustum it was for.
  Frustum? _outFrustum;
  int _outFrame = -1;
  bool _out = false;
}

/// Every agent's render items and the box the exe bounds it by: skinned —
/// its bone-palette spheres under the current pose (0x6a8910 → 0x69dac0,
/// research/2026-10-10/sp3e3/REPORT-caster-bounds.md Q1); rigid — the union
/// of its meshes' stored boxes. TtShadows fits its maps to it ([corners]).
///
/// [outside] lets a pass skip a skinned agent wholly outside its frustum:
/// flutter_scene can't bound a posed skinned mesh (unculledSkinned), so it
/// draws them all. That test uses its own box, not the exe's: the palette
/// spheres don't hold every vertex weighted to their bone ([LOCAL]: up to
/// 0.29 out in the S1 rigs), so culling by them could drop pixels. The cull
/// box is exact and conservative instead: each skinned mesh's per-joint
/// vertex boxes ([SkinnedMeshBounds]) placed by the joints' current world
/// transforms, plus a margin for float rounding. A linear-blend vertex lies
/// in their hull, so an agent outside the frustum by that box draws nothing
/// there: skipping it changes no pixel.
class AgentBounds {
  AgentBounds(
    Iterable<(String, Node, List<MeshBounds>)> agents, {
    Set<Node> agentNodes = const {},
    this.scaleOf,
    SkinnedMeshBounds? Function(String mesh)? skinnedOf,
    bool Function(RenderItem item)? cullable,
  }) : _agentNodes = agentNodes,
       _skinnedOf = skinnedOf,
       _cullable = cullable,
       bodies = [for (final (a, n, m) in agents) AgentBody(a, n, m)] {
    for (final b in bodies) {
      byAgent[b.agent] = b;
    }
  }

  /// A skinned mesh's per-joint bounds by its D3DMesh name (null: none, the
  /// mesh is never culled).
  final SkinnedMeshBounds? Function(String mesh)? _skinnedOf;

  final List<AgentBody> bodies;
  final byAgent = <String, AgentBody>{};
  final Set<Node> _agentNodes;

  /// Items besides skinned TtMesh surfaces that may not be culled (the
  /// outline hulls, pushed out in clip space): false keeps the item drawn.
  final bool Function(RenderItem item)? _cullable;

  /// The agent's render scale (Render Axis × Global Scale, sp3e3 Q1); 1 when
  /// null.
  final Vector3 Function(String agent)? scaleOf;

  /// Whether [b]'s transform (with its render scale) was degenerate this
  /// frame: it has no corners.
  bool degenerate(AgentBody b) {
    corners(b);
    return b._degenerate;
  }

  /// Each agent's last local box (Telltale agent space; tests).
  final debugBoxes = <String, (Vector3, Vector3)>{};

  int? _collectedAt;
  int _frame = 0;

  /// Whether a frame is open: [beginFrame] ran since the scene last
  /// rendered (LookBinding.afterRender clears it); passes inside
  /// `Scene.render` cull only then.
  bool live = false;

  /// Starts a frame: transforms and joints are final (after
  /// `Scene.update`). Items are re-collected when the render layer's
  /// structure changed.
  void beginFrame(RenderScene renderScene) {
    final revision = renderScene.structureRevision;
    if (_collectedAt != revision) {
      _collectedAt = revision;
      _collect(renderScene.items);
    }
    _frame++;
    live = true;
  }

  static final _f = Matrix4.diagonal3Values(1, 1, -1);

  /// [b]'s box corners in the Telltale frame (sp3e3 Q1) this frame:
  /// skinned — every palette sphere with vertices through its bone's
  /// skinning matrix in the agent's root space, hidden meshes included; rigid
  /// (or no palette contributed) — the union of the stored mBoundingBoxes;
  /// then the 8 corners in the exe's order through the agent's world
  /// transform. Null for a degenerate transform or no meshes.
  List<Vector3>? corners(AgentBody b) {
    if (b._frame != _frame) {
      b._frame = _frame;
      b._corners = _computeCorners(b);
    }
    return b._corners;
  }

  static final _center = Vector3.zero();
  static final _lo = Vector3.zero();
  static final _hi = Vector3.zero();

  List<Vector3>? _computeCorners(AgentBody b) {
    final f = _f;
    // The agent's render root: its world transform × the render scale
    // (diagonal, so the same in either frame).
    final agent =
        b.node.globalTransform *
        Matrix4.diagonal3(scaleOf?.call(b.agent) ?? Vector3(1, 1, 1));
    b._degenerate = agent.determinant().abs() < 1e-12;
    if (b._degenerate) return null;
    (Vector3, Vector3)? box;
    if (b._entries.isNotEmpty) {
      // Telltale mesh space → flutter mesh space (F) → skinned world →
      // the agent's root space (flutter frame) → Telltale (F): each bone's
      // f · toAgent · joint · inverseBind · f (paletteBox's skinning
      // matrix, the same products in the same order), once per bone.
      final fa = f * Matrix4.inverted(agent);
      // Per-body scratch: each bone's matrix once per frame (the same
      // products in the same order as `fa * joint * inv * f`, in place), and
      // the sphere's center and bounds (as `transformed3`, `c - r`, `c + r`).
      final skin = b._skinScratch;
      while (skin.length < b._slots.length) {
        skin.add(Matrix4.zero());
      }
      if (b._skinDone.length < b._slots.length) {
        b._skinDone = Int32List(b._slots.length);
      }
      final stamp = ++b._skinStamp;
      final c = _center, lo = _lo, hi = _hi;
      Vector3? mn, mx;
      for (final (slot, e, r) in b._entries) {
        final s = skin[slot];
        if (b._skinDone[slot] != stamp) {
          b._skinDone[slot] = stamp;
          final (j, inv) = b._slots[slot];
          s
            ..setFrom(fa)
            ..multiply(j.globalTransform)
            ..multiply(inv)
            ..multiply(f);
        }
        s.transform3(c..setFrom(e.center));
        lo
          ..setFrom(c)
          ..sub(r);
        hi
          ..setFrom(c)
          ..add(r);
        if (mn == null || mx == null) {
          mn = lo.clone();
          mx = hi.clone();
        } else {
          Vector3.min(mn, lo, mn);
          Vector3.max(mx, hi, mx);
        }
      }
      if (mn != null && mx != null) box = (mn, mx);
    }
    if (box == null) {
      Vector3? mn, mx;
      for (final m in b.meshes) {
        if (mn == null || mx == null) {
          mn = m.min.clone();
          mx = m.max.clone();
        } else {
          Vector3.min(mn, m.min, mn);
          Vector3.max(mx, m.max, mx);
        }
      }
      if (mn == null || mx == null) return null;
      box = (mn, mx);
    }
    debugBoxes[b.agent] = box;
    // The agent's world transform in the Telltale frame (F·M·F).
    return exeCorners(box.$1, box.$2, f * agent * f);
  }

  /// [b]'s receiver sphere this frame in the Telltale frame (centre,
  /// radius), or null when it has no meshes: its meshes' spheres merged as
  /// 0x69c080 merges them (0x999ff0), placed as 0x69dd00 places it (the
  /// node's rotation and translation; neither the node's nor the render
  /// scale). A mesh sliced before fx4 has no stored sphere: its box's centre
  /// and half diagonal stand in.
  (Vector3, double)? receiverSphere(AgentBody b) {
    Vector3? c;
    var r = 0.0;
    for (final m in b.meshes) {
      final (mc, mr) =
          m.sphere ?? ((m.min + m.max) * 0.5, (m.max - m.min).length * 0.5);
      if (c == null) {
        c = mc.clone();
        r = mr;
        continue;
      }
      (c, r) = mergeSpheres(c, r, mc, mr);
    }
    if (c == null) return null;
    final g = b.node.globalTransform;
    final rot = g.getRotation()..scale(1.0);
    // Strip the node's scale: rotation columns normalised.
    for (var k = 0; k < 3; k++) {
      final col = Vector3(rot.entry(0, k), rot.entry(1, k), rot.entry(2, k));
      final l = col.length;
      if (l > 0) {
        rot
          ..setEntry(0, k, col.x / l)
          ..setEntry(1, k, col.y / l)
          ..setEntry(2, k, col.z / l);
      }
    }
    final t = g.getTranslation();
    // Telltale → flutter (z mirrored), placed, back.
    final p = rot.transformed(Vector3(c.x, c.y, -c.z))..add(t);
    return (Vector3(p.x, p.y, -p.z), r);
  }

  /// 0x999ff0: sphere a merged with sphere b. A zero radius takes b; a
  /// sphere holding the other (× 1.0001) wins; else the smallest sphere
  /// holding both.
  static (Vector3, double) mergeSpheres(
    Vector3 ac,
    double ar,
    Vector3 bc,
    double br,
  ) {
    if (ar == 0) return (bc.clone(), br);
    final d = (bc - ac).length;
    if (br * 1.0001 >= d + ar) return (bc.clone(), br);
    if (br == 0 || ar * 1.0001 >= d + br) return (ac, ar);
    final k = (br + d - ar) * 0.5 / d;
    final c = ac + (bc - ac) * k;
    return (c, (ar + d + br) * 0.5);
  }

  /// [b]'s cull box this frame (flutter_scene's world frame), or null when
  /// it has no bounded items.
  Aabb3? cullBox(AgentBody b) {
    if (b._cullJoints.isEmpty) return null;
    if (b._cullFrame != _frame) {
      b._cullFrame = _frame;
      final out = _scratch
        ..[0] = double.infinity
        ..[1] = double.infinity
        ..[2] = double.infinity
        ..[3] = double.negativeInfinity
        ..[4] = double.negativeInfinity
        ..[5] = double.negativeInfinity;
      for (final (joint, box) in b._cullJoints) {
        SkinnedMeshBounds.placeBox(box, joint.globalTransform, out);
      }
      // Float rounding (float32 matrices and GPU skinning): a margin.
      var d = 0.0;
      for (var a = 0; a < 3; a++) {
        final e = out[3 + a] - out[a];
        d = e > d ? e : d;
      }
      final pad = d * 1e-4 + 1e-3;
      b._cull.min.setValues(out[0] - pad, out[1] - pad, out[2] - pad);
      b._cull.max.setValues(out[3] + pad, out[4] + pad, out[5] + pad);
    }
    return b._cull;
  }

  final _scratch = Float64List(6);

  /// Whether passes skip agents [outside] their frustum (`--cull=off`
  /// draws every skinned agent, as before the culling; `--cull=ab` captures
  /// both from one state to prove they match).
  static bool enabled = true;

  /// Whether [b]'s skinned items ([AgentBody.bounded]) are wholly outside
  /// [frustum] this frame (false without bounded items).
  bool outside(AgentBody b, Frustum frustum) {
    if (!enabled) return false;
    if (b._outFrame == _frame && identical(b._outFrustum, frustum)) {
      return b._out;
    }
    final box = cullBox(b);
    b
      .._outFrame = _frame
      .._outFrustum = frustum
      .._out =
          (box != null &&
              box.min.x.isFinite &&
              box.max.x.isFinite &&
              !frustum.intersectsWithAabb3(box)) ||
          exeBoxOutside(b, frustum);
    return b._out;
  }

  /// The exe's view test of a render object's box (0x6aa970 at
  /// 0x6ac309–0x6ac437): the stored, unposed mesh box (+0x2f4..+0x308) in
  /// the agent's own frame, without its render scale, culls the object when
  /// all eight corners lie outside one frustum plane. So an agent drawn
  /// bigger than its meshes (Render Global Scale) or posed away from them
  /// can vanish at the frame's edge while some of it would show: World
  /// Chicken Zombie's chickens (scale 2.2) are culled when their unscaled
  /// boxes sink below the frame [ORACLE 2026-11-02, Wine, ep108a: Chicken38
  /// placed under the camera at y −0.3 with scale 2.2 or 6 draws nothing,
  /// at y 0.13 it fills the frame], so Chicken38 running past the camera in
  /// `auto_acted_4` at 13.33 s is never drawn (run 20261101-195923
  /// dump 25). The port's own exact box only ever skipped what wouldn't
  /// show. [EXE; ORACLE]
  bool exeBoxOutside(AgentBody b, Frustum frustum) {
    if (b.meshes.isEmpty) return false;
    final mn = _ebMin..setFrom(b.meshes.first.min);
    final mx = _ebMax..setFrom(b.meshes.first.max);
    for (final m in b.meshes.skip(1)) {
      Vector3.min(mn, m.min, mn);
      Vector3.max(mx, m.max, mx);
    }
    if (!mn.x.isFinite || !mx.x.isFinite) return false;
    // Telltale mesh space → flutter (F) → the agent node's world transform
    // (no render scale).
    final m = b.node.globalTransform;
    final corners = _ebCorners;
    for (var i = 0; i < 8; i++) {
      corners[i]
        ..setValues(
          i & 1 == 0 ? mn.x : mx.x,
          i & 2 == 0 ? mn.y : mx.y,
          -(i & 4 == 0 ? mn.z : mx.z),
        )
        ..applyMatrix4(m);
    }
    for (final plane in [
      frustum.plane0,
      frustum.plane1,
      frustum.plane2,
      frustum.plane3,
      frustum.plane4,
      frustum.plane5,
    ]) {
      var all = true;
      for (final c in corners) {
        if (plane.distanceToVector3(c) >= 0) {
          all = false;
          break;
        }
      }
      if (all) return true;
    }
    return false;
  }

  static final _ebMin = Vector3.zero(), _ebMax = Vector3.zero();
  static final _ebCorners = List.generate(8, (_) => Vector3.zero());

  final _owner = <RenderItem, AgentBody>{};

  /// The agent whose palette box bounds [item] (null: not cullable).
  AgentBody? ownerOf(RenderItem item) => _owner[item];

  /// Each agent's render items (those in its own subtree, not under another
  /// agent), skins, palette bones and cullable skinned items, from the
  /// render layer's [items].
  void _collect(List<RenderItem> items) {
    final byNode = _byNode ??= {for (final b in bodies) b.node: b};
    for (final b in bodies) {
      b._fresh.clear();
      b._frame = -1;
      b._cullFrame = -1;
      b._outFrame = -1;
    }
    // Each item to the agent whose subtree holds it (not under another).
    for (final it in items) {
      var n = it.sourceNode is Node ? it.sourceNode! as Node : null;
      while (n != null) {
        if (byNode[n] case final b?) {
          b._fresh.add(it);
          break;
        }
        if (_agentNodes.contains(n)) break;
        n = n.parent;
      }
    }
    _owner.clear();
    for (final b in bodies) {
      _freshSkins.clear();
      _skins(b.node, b.node, _agentNodes, _freshSkins);
      // A body whose items (in order) and skins are the ones it was built
      // from keeps what it derived from them: a change elsewhere in the
      // scene (a world text's rebuilt meshes) re-derives nothing here.
      if (!b._collected ||
          !_sameList(b.items, b._fresh) ||
          !_sameList(b.skins, _freshSkins)) {
        b._collected = true;
        _rebuild(b);
      }
      for (final it in b.bounded) {
        _owner[it] = b;
      }
    }
  }

  Map<Node, AgentBody>? _byNode;
  final _freshSkins = <Skin>[];

  static bool _sameList<T extends Object>(List<T> a, List<T> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  /// [b]'s items ([AgentBody._fresh]), skinned boxes, skins
  /// ([_freshSkins]), bones and palette entries.
  void _rebuild(AgentBody b) {
    b.items
      ..clear()
      ..addAll(b._fresh);
    b.skins.clear();
    b.bones.clear();
    b.bounded.clear();
    b._entries.clear();
    b._slots.clear();
    b._cullJoints.clear();
    // Each joint's merged box over the agent's bounded meshes.
    Map<Node, Float64List>? merged;
    for (final it in b.items) {
      final source = it.sourceNode is Node ? it.sourceNode! as Node : null;
      final skin = source?.skin;
      if (source != null && skin != null && (_cullable?.call(it) ?? true)) {
        final sb = _skinnedOf?.call('${source.name}.d3dmesh');
        if (sb != null && _mergeJoints(sb, skin, merged ??= {})) {
          b.bounded.add(it);
        }
      }
    }
    if (merged != null) {
      for (final MapEntry(:key, :value) in merged.entries) {
        b._cullJoints.add((key, value));
      }
    }
    b.skins.addAll(_freshSkins);
    for (final sk in b.skins) {
      for (final (i, j) in sk.joints.indexed) {
        if (j == null) continue;
        final entry = (j, sk.inverseBindMatrices[i]);
        b.bones[j.name] = entry;
        b.bones[symbolOf(j.name)] = entry;
      }
    }
    // The palette entries (paletteBox's walk: meshes, palettes, entries
    // with vertices whose bone resolves), each with its bone's slot.
    final slotOf = Map<Node, List<(Matrix4, int)>>.identity();
    for (final m in b.meshes) {
      for (final e in m.palettes) {
        if (e.verts <= 0) continue;
        final bone = b.bones[e.bone];
        if (bone == null) continue;
        final (joint, inv) = bone;
        final known = slotOf.putIfAbsent(joint, () => []);
        var slot = -1;
        for (final (m, i) in known) {
          if (identical(m, inv)) slot = i;
        }
        if (slot < 0) {
          slot = b._slots.length;
          b._slots.add(bone);
          known.add((inv, slot));
        }
        b._entries.add((slot, e, Vector3.all(e.radius)));
      }
    }
  }

  /// Merges [sb]'s joint boxes into [into] by [skin]'s joint nodes; false
  /// (nothing merged) when the skin doesn't match the mesh's (a joint count
  /// or an inverse bind that differs, or a skinning joint missing).
  /// Merges [sb]'s joint boxes into [into] by [skin]'s joint nodes; false
  /// (nothing merged) when the skin doesn't skin with the mesh's inverse
  /// binds — as read, or mirrored as flutter_scene's importer bakes them
  /// into its native frame (with the positions; the boxes then mirror) — or
  /// lacks a skinning joint.
  static bool _mergeJoints(
    SkinnedMeshBounds sb,
    Skin skin,
    Map<Node, Float64List> into,
  ) {
    if (skin.joints.length != sb.boxes.length) return false;
    bool? mirrored;
    for (var i = 0; i < sb.boxes.length; i++) {
      if (sb.boxes[i] == null) continue;
      if (skin.joints[i] == null) return false;
      final inv = skin.inverseBindMatrices[i];
      final m = inv == sb.inverseBinds[i]
          ? false
          : inv == SkinnedMeshBounds.mirrorZ(sb.inverseBinds[i])
          ? true
          : null;
      // A symmetric inverse bind matches both: the other joints decide.
      if (m == null) return false;
      if (inv == sb.inverseBinds[i] &&
          inv == SkinnedMeshBounds.mirrorZ(sb.inverseBinds[i])) {
        continue;
      }
      if (mirrored != null && mirrored != m) return false;
      mirrored = m;
    }
    // Every inverse bind symmetric under the mirror: the positions' frame is
    // unknown, so both boxes count.
    for (var i = 0; i < sb.boxes.length; i++) {
      final b = sb.boxes[i];
      final joint = skin.joints[i];
      if (b == null || joint == null) continue;
      for (final box in switch (mirrored) {
        true => [SkinnedMeshBounds.mirrorBox(b)],
        false => [b],
        null => [b, SkinnedMeshBounds.mirrorBox(b)],
      }) {
        final m = into[joint];
        if (m == null) {
          into[joint] = Float64List.fromList(box);
        } else {
          for (var a = 0; a < 3; a++) {
            if (box[a] < m[a]) m[a] = box[a];
            if (box[3 + a] > m[3 + a]) m[3 + a] = box[3 + a];
          }
        }
      }
    }
    return true;
  }

  static void _skins(Node n, Node root, Set<Node> agents, List<Skin> out) {
    if (!identical(n, root) && agents.contains(n)) return;
    final s = n.skin;
    if (s != null && !out.contains(s)) out.add(s);
    for (final c in n.children) {
      _skins(c, root, agents, out);
    }
  }
}
