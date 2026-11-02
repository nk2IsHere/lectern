// Draw ordering helpers: coplanar duplicates' depth layers, the glow
// test and an agent's alpha-sort depth.
part of 'look_binding.dart';

extension _LookLayers on LookBinding {
  /// Stage duplicates: two agents in the same place showing the same
  /// blocks (Ep104's `obj_redstoneMachineCowapultLauncherWitherCBlocks`, the
  /// build animation's 200 block meshes, and `obj_redstoneMachineLauncherWitherC`,
  /// the assembled launcher, both shown 583.8–598.9 s), whose faces are
  /// exactly coplanar. The exe's 24-bit depth makes such faces tie, and the
  /// tie settles the same way every frame: the agent first in the scene's
  /// agent list wins (ORACLE 2026-10-26, VM 1: the Blocks agent, index 184,
  /// over the launcher, 186, seen from the user's view and from above, so not
  /// by depth order). Our float depth interpolates the two triangulations
  /// to values a step apart, so the winner changed pixel by pixel as the
  /// camera moved: the obsidian pattern switched every frame (run
  /// 20261025-082517 dump 5). Each later duplicate's opaque sets draw one
  /// depth layer behind the one before it (a sub-pixel offset). Duplicates:
  /// rigid (unskinned) agents whose root transforms are equal, whose world
  /// boxes overlap by more than half, that share a diffuse texture but no
  /// mesh, skipping level-sized meshes (over 60 m across).
  static void _assignCoplanarLayers(
    Iterable<_Object> objects,
    Map<String, int> agentIndex,
  ) {
    final draws = <String, List<_Draw>>{};
    final roots = <String, Node>{};
    for (final o in objects) {
      for (final d in o.draws) {
        (draws[d.agent] ??= []).add(d);
        if (o.agentNode case final n?) roots[d.agent] = n;
      }
    }
    final boxes = <(String, int, Matrix4, Vector3, Vector3)>[];
    // Each agent's mesh stems and diffuse textures: a duplicate shows the
    // same blocks through other meshes (copies of one prop, which share
    // their meshes, are spawned together and moved apart).
    String stem(_Draw d) {
      final i = d.tt.name.indexOf('#');
      return i < 0 ? d.tt.name : d.tt.name.substring(0, i);
    }

    final meshes = {
      for (final MapEntry(key: a, value: ds) in draws.entries)
        a: {for (final d in ds) stem(d)},
    };
    final textures = {
      for (final MapEntry(key: a, value: ds) in draws.entries)
        a: {for (final d in ds) ?d.tt.diffuseTexture},
    };
    final c = Vector3.zero(), w = Vector3.zero();
    for (final MapEntry(key: agent, value: ds) in draws.entries) {
      final root = roots[agent];
      final index = agentIndex[agent];
      if (root == null || index == null || index < 0) continue;
      // Rigid props only: skinned agents (crowds, bats, endermen) often
      // share a spawn point and then move.
      if (ds.any((d) => d.tt.family == Family.skinned || d.node.skin != null)) {
        continue;
      }
      final lo = Vector3.all(double.infinity);
      final hi = Vector3.all(double.negativeInfinity);
      for (final d in ds) {
        final b = d.prim?.geometry.localBounds;
        if (b == null) continue;
        final m = d.node.globalTransform;
        for (var i = 0; i < 8; i++) {
          c.setValues(
            i & 1 == 0 ? b.min.x : b.max.x,
            i & 2 == 0 ? b.min.y : b.max.y,
            i & 4 == 0 ? b.min.z : b.max.z,
          );
          m.transformed3(c, w);
          Vector3.min(lo, w, lo);
          Vector3.max(hi, w, hi);
        }
      }
      if (!lo.x.isFinite || (hi - lo).length > 60) continue;
      boxes.add((agent, index, root.globalTransform.clone(), lo, hi));
    }
    boxes.sort((a, b) => a.$2.compareTo(b.$2));
    double volume(Vector3 lo, Vector3 hi) =>
        math.max(0.0, hi.x - lo.x) *
        math.max(0.0, hi.y - lo.y) *
        math.max(0.0, hi.z - lo.z);
    bool sameRoot(Matrix4 a, Matrix4 b) {
      for (var i = 0; i < 16; i++) {
        if ((a.storage[i] - b.storage[i]).abs() > 1e-4) return false;
      }
      return true;
    }

    final layer = <String, int>{};
    for (var j = 0; j < boxes.length; j++) {
      final (agent, _, root, lo, hi) = boxes[j];
      var l = 0;
      for (var i = 0; i < j; i++) {
        final (other, _, oRoot, oLo, oHi) = boxes[i];
        if (!sameRoot(root, oRoot)) continue;
        if (meshes[agent]!.any(meshes[other]!.contains)) continue;
        if (!textures[agent]!.any(textures[other]!.contains)) continue;
        final iLo = Vector3.copy(lo)
          ..setValues(
            math.max(lo.x, oLo.x),
            math.max(lo.y, oLo.y),
            math.max(lo.z, oLo.z),
          );
        final iHi = Vector3.zero()
          ..setValues(
            math.min(hi.x, oHi.x),
            math.min(hi.y, oHi.y),
            math.min(hi.z, oHi.z),
          );
        final inter = volume(iLo, iHi);
        final union = volume(lo, hi) + volume(oLo, oHi) - inter;
        if (union <= 0 || inter / union <= 0.5) continue;
        l = math.min(l, (layer[other] ?? 0) - 1);
      }
      if (l == 0) continue;
      layer[agent] = math.max(l, -8);
    }
    for (final MapEntry(key: agent, value: l) in layer.entries) {
      for (final d in draws[agent]!) {
        d.coplanarLayer = l;
        for (final m in d.variants.values) {
          m.depthLayer = l;
        }
        d.material.depthLayer = l;
      }
    }
  }

  static bool _isOpaqueAsset(String asset) =>
      asset == ttMeshMaterialAsset(blend: false);

  /// Whether [d] draws into the glow mask under [look]: a glow (the
  /// material's or its texture instance's) or an emissive map on the
  /// opaque path.
  static bool _glows(_Draw d, AgentLook look) {
    d.readKeys(look);
    return d.glow(look) > 0 ||
        (d.emissiveMap != null && _isOpaqueAsset(d.asset));
  }

  /// The centre of [nodes]' world bounds (an agent's mesh nodes; their
  /// first node's origin when no mesh is bounded), null without nodes: the
  /// alpha key's depth is its view depth (along the camera's forward from
  /// the eye), clamped to 0–200 units.
  static Vector3? _agentMid(List<Node> nodes) {
    // The corners go through scratch vectors (the same float32 steps as a
    // new Vector3 per corner; perf: 8 allocations per primitive per blended
    // agent each frame).
    var lo = _depthLo
          ..setValues(double.infinity, double.infinity, double.infinity),
        hi = _depthHi
          ..setValues(
            double.negativeInfinity,
            double.negativeInfinity,
            double.negativeInfinity,
          );
    final corner = _depthCorner, c = _depthPoint;
    var any = false;
    for (final n in nodes) {
      final m = n.globalTransform;
      for (final p in n.mesh?.primitives ?? const <MeshPrimitive>[]) {
        final b = p.geometry.localBounds;
        if (b == null) continue;
        for (var i = 0; i < 8; i++) {
          corner.setValues(
            i & 1 == 0 ? b.min.x : b.max.x,
            i & 2 == 0 ? b.min.y : b.max.y,
            i & 4 == 0 ? b.min.z : b.max.z,
          );
          m.transformed3(corner, c);
          Vector3.min(lo, c, lo);
          Vector3.max(hi, c, hi);
          any = true;
        }
      }
    }
    if (!any) {
      if (nodes.isEmpty) return null;
      lo = nodes.first.globalTransform.getTranslation();
      hi = lo;
    }
    return (lo + hi)..scale(0.5);
  }

  static final _depthLo = Vector3.zero(),
      _depthHi = Vector3.zero(),
      _depthCorner = Vector3.zero(),
      _depthPoint = Vector3.zero();
}

/// The render order [LookBindingUpdate.update] keeps per agent.
class _LayerOrder {
  _LayerOrder(this.layered);

  /// Each agent's mesh nodes, whose renderOrder is its Render Layer.
  final Map<String, List<Node>> layered;

  /// What the update last ordered each agent's [layered] nodes from: the
  /// sort keys' version, the layer, the node count and its blended nodes
  /// with their sub keys.
  final kept =
      <
        String,
        ({int version, double layer, int count, List<(Node, int)> blended})
      >{};

  /// Each blended agent's bounds centre and what it was computed from.
  final depths = <String, _KeptMid>{};
}
