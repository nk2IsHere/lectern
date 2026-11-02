part of 'shadows.dart';

extension _ShadowCasters on TtShadows {
  /// This frame's values to the receivers: the caster count, light intensity
  /// and direction when they change (the occlusion pass binds the info
  /// texture itself).
  void _push({bool? drawn}) {
    // x: whether receivers read this frame's buffer (casters drawn or a
    // projector on); the occlusion pass reads the caster count from the
    // info texture.
    final shadow = Vector4(
      (drawn ?? (count > 0 || _goboOn)) ? 1 : 0,
      1,
      light.intensity,
      0,
    );
    final toward = -light.direction;
    final shadowChanged = _lastShadow != shadow;
    final towardChanged = _lastToward != toward;
    _lastShadow = shadow;
    _lastToward = toward;
    if (!shadowChanged && !towardChanged) return;
    for (final r in _receivers) {
      final p = r.material.parameters;
      if (shadowChanged) {
        p.setVec4(
          'shadow',
          Vector4(
            shadow.x,
            r.shadowLight ? 1 : 2,
            light.intensity,
            r.doublesided,
          ),
        );
      }
      if (towardChanged) {
        p.setVec4(
          'shadow_light',
          Vector4(toward.x, toward.y, toward.z, r.intensity),
        );
      }
    }
  }

  /// This frame's screen tiles of every map row into [_tiles] (staged for
  /// the info ring's tiles): the receivers of each light rasterised by their spheres,
  /// each type-3 map's caster or each type-9 light's casters swept along
  /// the light ([LightGrid]), each map's [a, b] (shadow_tiles.dart).
  void _writeTiles(ScreenCamera camera, Vector3 up, int rows) {
    final r = camera.right, d = camera.depthRow, e = camera.eye;
    // Telltale world → the exe's view space (x right, y up, z depth):
    // flutter_scene's rows with z mirrored.
    final view = Matrix4.zero()
      ..setRow(0, Vector4(r.x, r.y, -r.z, -r.dot(e)))
      ..setRow(1, Vector4(up.x, up.y, -up.z, -up.dot(e)))
      ..setRow(2, Vector4(d.x, d.y, -d.z, d.w))
      ..setRow(3, Vector4(0, 0, 0, 1));
    final cam = TileCamera(
      view: view,
      near: camera.near,
      far: camera.far,
      tanHalfFovY: 1 / camera.p11,
      aspect: camera.p11 / camera.p00,
    );
    final receivers = <int, ReceiverGrid>{};
    ReceiverGrid receiversOf(int k) => receivers[k] ??= () {
      final g = ReceiverGrid(cam);
      final seen = <String>{};
      for (final rc in _receivers) {
        if (rc.lightMask & (1 << k) == 0 || !seen.add(rc.agent)) continue;
        final b = bounds.byAgent[rc.agent];
        if (b != null && !_visible(b.node)) continue;
        // No body or no mesh bounds (not in the shared bounds, a mesh
        // without its sliced box): it receives everywhere, uncull'd.
        final sphere = b == null ? null : bounds.receiverSphere(b);
        if (sphere case (final c, final rad)) {
          g.addSphere(c, rad);
        } else {
          g.addEverywhere();
        }
      }
      return g;
    }();
    final lightGrids = <int, LightGrid>{};
    for (final (row, k, caster, a, b) in _tileJobs) {
      if (row >= rows) continue;
      final travel = _lights[k].light.direction;
      LightGrid grid;
      if (caster != null) {
        grid = LightGrid(receiversOf(k), travel);
        final corners = _corners(caster);
        if (corners != null) {
          grid.markCaster((corners[0] + corners[6]) * 0.5, corners);
        }
      } else {
        grid = lightGrids[k] ??= () {
          final g = LightGrid(receiversOf(k), travel);
          for (final (c, corners)
              in _cascadeCasters[k] ?? const <(Vector3, List<Vector3>)>[]) {
            g.markCaster(c, corners);
          }
          return g;
        }();
      }
      grid.writeRow(_tiles, row * TtShadows.tileTexels * 4, a, b);
    }
    _tilesStaged = true;
  }

  /// A map's tag in its row's TtShadows.tile texel w: the atlas's rows plus 16 × its
  /// light's index plus 256 × (its cascade + 1) (0 for a type-3 caster's
  /// map); tt_shadow_occlusion.glsl takes it apart.
  double _tileTag(int light, int cascade) =>
      _atlas.rows + 16.0 * light + 256.0 * (cascade + 1);

  /// Light [k]'s cascades this frame into [out] (0x681250): the casters
  /// drawn (visible, with sets to cast), their world box, the camera's
  /// cascade intervals ([cascadeSplits]) and each cascade's fit
  /// ([fitCascade]), from the last cascade to the first as the exe walks
  /// them; a cascade whose window misses the casters' box draws nothing. No
  /// caster drawn: no cascade (0x6819b6). Every cascade holds every caster's
  /// sets.
  void _cascades(
    int k,
    _ShadowLight s,
    ScreenCamera camera,
    List<RenderItem> Function(AgentBody c) castingItems,
    List<(int, int, ShadowFit, List<RenderItem>, double, double)> out,
  ) {
    final l = s.light;
    Vector3? mn, mx;
    final items = <RenderItem>[];
    for (final c in s.casters) {
      if (!_visible(c.node)) continue;
      if (castNow?.call(c.agent, l) == false) continue;
      final its = castingItems(c);
      if (its.isEmpty) continue;
      final corners = _corners(c);
      if (corners == null) continue;
      items.addAll(its);
      (_cascadeCasters[k] ??= []).add((
        (corners[0] + corners[6]) * 0.5,
        corners,
      ));
      for (final p in corners) {
        if (mn == null || mx == null) {
          mn = p.clone();
          mx = p.clone();
        } else {
          Vector3.min(mn, p, mn);
          Vector3.max(mx, p, mx);
        }
      }
    }
    if (mn == null || mx == null) return;
    final near = camera.near, far = camera.far;
    if (!(near > 0) || !(far > near)) return;
    final splits = cascadeSplits(
      near,
      far,
      l.shadowMaxDistance,
      l.shadowCascades,
    );
    for (var j = splits.length - 1; j >= 0; j--) {
      final (a, b) = splits[j];
      final slice = [
        // flutter_scene frame → Telltale frame (z mirrored).
        for (final p in camera.sliceCorners(a, b)) Vector3(p.x, p.y, -p.z),
      ];
      final fit = fitCascade(slice, mn, mx, l.direction, l.shadowBias);
      if (fit != null) out.add((k, j, fit, items, a, b));
    }
  }

  /// The caster's box corners in the Telltale frame this frame
  /// ([AgentBounds.corners]); null (with a warning once) for a degenerate
  /// transform.
  List<Vector3>? _corners(AgentBody c) {
    final corners = bounds.corners(c);
    if (corners == null &&
        bounds.degenerate(c) &&
        _warnedDegenerate.add(c.agent)) {
      warn?.call(
        'look: shadow caster ${c.agent} has a degenerate transform; '
        'its map is not drawn',
      );
    }
    return corners;
  }

  /// Whether nothing [c] shadows can be in the camera's view: its box and the
  /// box moved [TtShadows._shadowReach] along the light's [travel] (the convex volume
  /// its shadow can fall in) are wholly outside one plane of the view
  /// (left, right, bottom, top, or behind the eye). The exe culls no caster
  /// by the view: 0x680450 walks the frame's render list, which holds every
  /// render object (0x481860 adds the main view to each entry the camera's
  /// exclusion set doesn't name, 0x5f9d90), and the map pass has no frustum
  /// test (pass +0x48 = 0, 0x6aa970). So this only skips maps that change no
  /// pixel. Testing the box alone (until 2026-10-24) dropped casters standing
  /// just outside the frame whose shadows fall inside it: they popped in as
  /// the camera drifted (Ep103 sorenValleyDestroyed `cs_shellShock_12` at
  /// 12.26 s, Axel's shadow over Magnus; run 20261022-150129 dump 9).
  ///
  /// The shadow is followed only as far as a receiver can be: to the far
  /// side, along the light, of the box that holds every opaque item this
  /// frame ([_opaqueBox]); past it no surface reads the map, so that part
  /// of the volume changes no pixel either (perf: with the 1 km reach a
  /// caster anywhere above the ground and up-light of the view kept its map;
  /// TownFair's crowd drew 266 map items against 97 before 2026-10-24).
  bool _outOfView(AgentBody c, Matrix4 vp, Vector3 travel, Scene scene) {
    final corners = _corners(c);
    if (corners == null) return false;
    var left = 0, right = 0, below = 0, above = 0, behind = 0;
    final p = TtShadows._corner;
    var reach = TtShadows._shadowReach;
    if (_opaqueBox(scene) case final r?) {
      // The receivers' farthest extent along the light (Telltale frame: z
      // mirrored), less the caster's nearest.
      var far = double.negativeInfinity;
      for (var i = 0; i < 8; i++) {
        final x = i & 1 == 0 ? r.min.x : r.max.x;
        final y = i & 2 == 0 ? r.min.y : r.max.y;
        final z = -(i & 4 == 0 ? r.min.z : r.max.z);
        final d = x * travel.x + y * travel.y + z * travel.z;
        if (d > far) far = d;
      }
      var near = double.infinity;
      for (final t in corners) {
        final d = t.x * travel.x + t.y * travel.y + t.z * travel.z;
        if (d < near) near = d;
      }
      reach = (far - near).clamp(0.0, TtShadows._shadowReach);
    }
    final dx = travel.x * reach, dy = travel.y * reach, dz = travel.z * reach;
    for (var i = 0; i < 2 * corners.length; i++) {
      final t = corners[i % corners.length];
      final k = i < corners.length ? 0.0 : 1.0;
      // Telltale frame → flutter_scene's (z mirrored); the clip-space
      // half-spaces x + w ≥ 0 … hold for points behind the eye too.
      vp.transform(
        p..setValues(t.x + k * dx, t.y + k * dy, -(t.z + k * dz), 1),
      );
      if (p.w <= 0) behind++;
      if (p.x + p.w < 0) left++;
      if (p.w - p.x < 0) right++;
      if (p.y + p.w < 0) below++;
      if (p.w - p.y < 0) above++;
    }
    final n = 2 * corners.length;
    return behind == n || left == n || right == n || below == n || above == n;
  }

  /// The world box (flutter_scene frame) holding every opaque item this
  /// frame: their bounds, and a skinned agent's culling box for its items;
  /// null when an opaque item has neither (then shadows reach the full
  /// [TtShadows._shadowReach]). Made once per [render], when first asked. The bounded
  /// items' part, the agents and whether an item has neither are kept while
  /// no item's bounds or material changed (flutter_scene P29's
  /// boundsRevision, [noteMaterials]; perf: a walk over every item each
  /// frame); the agents' boxes are taken each frame.
  Aabb3? _opaqueBox(Scene scene) {
    if (identical(_opaqueBoxFrame, scene)) return _opaqueBoxNow;
    _opaqueBoxFrame = scene;
    final rs = scene.renderScene;
    // The opaque items, by agent box or own bounds, kept while the item set
    // and the materials stay (no lookup per item per frame); their bounds'
    // union kept while no item's bounds changed.
    if (!identical(_keptScene, rs) ||
        _keptStructure != rs.structureRevision ||
        _keptMaterials != _materialsVersion ||
        _keptChanges != RenderItem.materialChanges) {
      _keptScene = rs;
      _keptStructure = rs.structureRevision;
      _keptMaterials = _materialsVersion;
      _keptChanges = RenderItem.materialChanges;
      _keptBounds = -1;
      final owners = <AgentBody>{};
      final boxed = <RenderItem>[];
      var loose = false;
      for (final it in rs.items) {
        if (!_opaque.containsKey(it.material)) continue;
        if (it.worldBounds != null) {
          boxed.add(it);
        } else if (bounds.ownerOf(it) case final ob?) {
          owners.add(ob);
        } else {
          // Unbounded now; a later bounds change moves it to the boxed list
          // (the bounds revision covers bounded ↔ unbounded too: P29).
          boxed.add(it);
        }
      }
      _keptOwners = owners.toList();
      _keptItems = boxed;
      _keptLoose = loose;
    }
    if (_keptBounds != rs.boundsRevision) {
      _keptBounds = rs.boundsRevision;
      final kept = _keptBox;
      kept.min.setValues(double.infinity, double.infinity, double.infinity);
      kept.max.setValues(
        double.negativeInfinity,
        double.negativeInfinity,
        double.negativeInfinity,
      );
      var usable = !_keptLoose;
      for (final it in _keptItems) {
        final b = it.worldBounds;
        if (b == null) {
          // No bounds of its own: an agent's box must hold it.
          final ob = bounds.ownerOf(it);
          if (ob == null) {
            usable = false;
            break;
          }
          if (!_keptOwners.contains(ob)) _keptOwners = [..._keptOwners, ob];
          continue;
        }
        if (!b.min.x.isFinite ||
            !b.min.y.isFinite ||
            !b.min.z.isFinite ||
            !b.max.x.isFinite ||
            !b.max.y.isFinite ||
            !b.max.z.isFinite) {
          usable = false;
          break;
        }
        Vector3.min(kept.min, b.min, kept.min);
        Vector3.max(kept.max, b.max, kept.max);
      }
      _keptUsable = usable;
    }
    if (!_keptUsable) return _opaqueBoxNow = null;
    final box = _opaqueBoxScratch
      ..min.setFrom(_keptBox.min)
      ..max.setFrom(_keptBox.max);
    for (final ob in _keptOwners) {
      final b = bounds.cullBox(ob);
      if (b == null ||
          !b.min.x.isFinite ||
          !b.min.y.isFinite ||
          !b.min.z.isFinite ||
          !b.max.x.isFinite ||
          !b.max.y.isFinite ||
          !b.max.z.isFinite) {
        return _opaqueBoxNow = null;
      }
      Vector3.min(box.min, b.min, box.min);
      Vector3.max(box.max, b.max, box.max);
    }
    if (!box.min.x.isFinite) return _opaqueBoxNow = null;
    return _opaqueBoxNow = box;
  }

  /// The scene's items with an opaque TtMesh material ([_opaque]), in scene
  /// order: what the occlusion passes walk. Kept while the item set, the
  /// materials registered here and every item's material hold (flutter_scene
  /// P31; perf: no material lookup per scene item per frame).
  List<RenderItem> _opaqueItemsIn(RenderScene rs) {
    if (!identical(_listScene, rs) ||
        _listStructure != rs.structureRevision ||
        _listMaterials != _materialsVersion ||
        _listChanges != RenderItem.materialChanges) {
      _listScene = rs;
      _listStructure = rs.structureRevision;
      _listMaterials = _materialsVersion;
      _listChanges = RenderItem.materialChanges;
      _opaqueList = [
        for (final it in rs.items)
          if (_opaque.containsKey(it.material)) it,
      ];
    }
    return _opaqueList;
  }

  /// Whether [n] and its ancestors are visible, memoized for the frame.
  bool _visible(Node n) {
    final known = _visibleMemo[n];
    if (known != null) return known;
    final p = n.parent;
    final v = n.visible && (p == null || _visible(p));
    _visibleMemo[n] = v;
    return v;
  }
}
