part of 'look_passes.dart';

/// An agent's caster skin and the mesh list and binds that made it.
final class _CasterSkinMemo {
  _CasterSkinMemo(this.meshes, this.binds, this.skin);
  final List<MeshBounds> meshes;
  final Map<String, Matrix4>? binds;
  final CasterSkin skin;
}

/// The caster boxes of a builder's views. They are the store, the store that
/// the entities by view and agent name are of, and the entities and casters
/// of the view being built that asked for them.
final class _CasterBoxes {
  final store = AgentBoxes();
  int stores = -1;
  final ids = <String, KeptMap<String, int>>{};
  final wants = KeptList<int>();
  final casters = KeptList<_ShadowAgent>();
}

/// Each agent's caster skin by name and one palette list per joint set. The
/// frame source keeps joint indices per palette list, by identity.
final _casterSkins = <String, _CasterSkinMemo>{};
final _casterPalettes = <String, List<String>>{};

/// [_TtCasterBoxes]'s scratch.
final _boxWorld = Float32List(16),
    _boxScratch = Float32List(6),
    _cornerScratch = Float32List(24);
final _posedMin = Vector3.zero(), _posedMax = Vector3.zero();
final _posedBox = (_posedMin, _posedMax);
final _casterWorld = Matrix4.zero();

/// [a]'s caster skin for [meshes] and [binds], null for an unskinned agent.
/// It is last frame's while they are the same objects.
CasterSkin _casterSkinOf(
  String agent,
  List<MeshBounds> meshes,
  Map<String, Matrix4>? binds,
) {
  final had = _casterSkins[agent];
  if (had != null &&
      identical(had.binds, binds) &&
      had.meshes.length == meshes.length) {
    var same = true;
    for (var i = 0; i < meshes.length && same; i++) {
      same = identical(had.meshes[i], meshes[i]);
    }
    if (same) return had.skin;
  }
  final skin = _newCasterSkin(meshes, binds);
  // alloc: an agent whose meshes or rig changed
  _casterSkins[agent] = _CasterSkinMemo(List.of(meshes), binds, skin);
  return skin;
}

// alloc-cold: an agent whose meshes or rig changed
/// The caster skin of [meshes] under [binds]: the bones with vertices that
/// the binds know, each palette sphere with its bone, and the union of the
/// meshes' stored boxes.
CasterSkin _newCasterSkin(
  List<MeshBounds> meshes,
  Map<String, Matrix4>? binds,
) {
  final bones = <String>{
    if (binds != null)
      for (final m in meshes)
        for (final e in m.palettes)
          if (e.verts > 0 && binds.containsKey(e.bone)) e.bone,
  }.toList();
  final palette = _casterPalettes[bones.join(' ')] ??= bones;
  final slot = {for (final (i, b) in bones.indexed) b: i};
  final entries = [for (final m in meshes) ...m.palettes];
  final spheres = Float32List(entries.length * 4);
  final entryBones = Int32List(entries.length);
  for (final (i, e) in entries.indexed) {
    spheres
      ..[i * 4] = e.center.x
      ..[i * 4 + 1] = e.center.y
      ..[i * 4 + 2] = e.center.z
      ..[i * 4 + 3] = e.radius;
    entryBones[i] = e.verts > 0 ? slot[e.bone] ?? -1 : -1;
  }
  final bindFloats = Float32List(bones.length * 16);
  for (final (i, b) in bones.indexed) {
    bindFloats.setAll(i * 16, binds![b]!.storage);
  }
  // The union of the stored boxes, as Vector3.min and max take it.
  final union = Float32List(6);
  for (final (i, m) in meshes.indexed) {
    if (i == 0) {
      union
        ..[0] = m.min.x
        ..[1] = m.min.y
        ..[2] = m.min.z
        ..[3] = m.max.x
        ..[4] = m.max.y
        ..[5] = m.max.z;
      continue;
    }
    union
      ..[0] = math.min(union[0], m.min.x)
      ..[1] = math.min(union[1], m.min.y)
      ..[2] = math.min(union[2], m.min.z)
      ..[3] = math.max(union[3], m.max.x)
      ..[4] = math.max(union[4], m.max.y)
      ..[5] = math.max(union[5], m.max.z);
  }
  return CasterSkin(
    palette,
    spheres,
    entryBones,
    bindFloats,
    union: union,
    hasUnion: meshes.isNotEmpty,
  );
}

/// The caster boxes of S1's agents (formats/telltale/visual/shadows.md "View
/// culling") as entities of the builder's [AgentBoxes]. A box is a skinned
/// agent's posed box, else the union of its meshes' stored boxes, through its
/// world × render scale. A view's walk of its agents asks for the boxes of its
/// casters ([_wantCorners]), and [_casterBoxes] makes them before the
/// shadows read them.
extension _TtCasterBoxes on LookPasses {
  /// Starts the view's asks for caster boxes.
  void _beginCasterBoxes() {
    final b = _boxes, store = b.store..beginFrame();
    if (store.stores != b.stores) {
      b.stores = store.stores;
      b.ids.clear();
    }
    b.wants.clear();
    b.casters.clear();
  }

  /// Asks for [caster]'s corners this frame, [a]'s box from [meshes] and
  /// [binds] through its world × render [scale]. They are null for a world
  /// that places no box or an agent without one.
  void _wantCorners(
    SceneAgent a,
    Vector3 scale,
    List<MeshBounds> meshes,
    Map<String, Matrix4>? binds,
    _ShadowAgent caster,
  ) {
    final skin = _casterSkinOf(a.name, meshes, binds);
    // A copy of the world's bytes. Its floats are read from a list of one
    // kind.
    final w = _boxWorld..setAll(0, a.world);
    CasterBoxMath.scaleWorld(w, scale.x, scale.y, scale.z);
    var joints = unplacedBox;
    Float32List? table;
    var at = 0;
    Int32List? idx;
    if (CasterBoxMath.places(w)) {
      final t = binds == null || skin.palette.isEmpty ? null : a.jointTable;
      if (t == null) {
        joints = unposedBox;
      } else {
        idx = t.poseJoints(skin.palette);
        // Without a pose every joint is the identity.
        table = idx == null ? null : t.joints;
        at = idx == null ? 0 : t.jointsAt;
        joints = idx == null ? -1 : t.jointsVersion.toDouble();
      }
    }
    final id = _boxIdOf(a.name);
    if (id < 0) {
      // A full store gives the box now. The next view's store has room.
      final kinds = AgentBoxes.boxOf(
        skin,
        joints,
        table,
        at,
        idx,
        w,
        _boxScratch,
        _cornerScratch,
      );
      _cornersInto(caster, kinds, _cornerScratch);
      return;
    }
    _boxes.store.pose(id, w, skin, joints, table, at, idx);
    _boxes.wants.add(id);
    _boxes.casters.add(caster);
  }

  /// [agent]'s entity in the view's store, -1 when the store is full.
  int _boxIdOf(String agent) {
    // alloc: once per view
    final ids = _boxes.ids[_view] ??= KeptMap<String, int>();
    final had = ids[agent];
    if (had != null) return had;
    final id = _boxes.store.spawn();
    if (id >= 0) ids[agent] = id;
    return id;
  }

  /// Runs [PoseBounds] over the boxes asked for and gives each caster its
  /// corners.
  void _casterBoxes() {
    final b = _boxes, store = b.store..run();
    final corners = _cornerScratch;
    for (var i = 0; i < b.wants.length; i++) {
      final id = b.wants[i];
      final has = store.hasCorners(id);
      if (has) store.readCorners(id, corners);
      _cornersInto(b.casters[i], has ? 2 : 0, corners);
    }
    b.wants.clear();
    b.casters.clear();
  }

  /// Gives [caster] the corners of [floats] when [kinds] has them, else
  /// none.
  static void _cornersInto(_ShadowAgent caster, int kinds, Float32List floats) {
    if (kinds & 2 == 0) {
      caster.corners = null;
      return;
    }
    // alloc: a caster's first corners
    final c = caster.corners ??= [for (var i = 0; i < 8; i++) Vector3.zero()];
    for (var i = 0; i < 8; i++) {
      c[i].setValues(floats[i * 3], floats[i * 3 + 1], floats[i * 3 + 2]);
    }
  }

  /// [a]'s posed box in its root space from [meshes] and [binds] (Telltale
  /// frame) into kept vectors, or null when no palette sphere gives one.
  (Vector3, Vector3)? _posedBoxOf(
    SceneAgent a,
    List<MeshBounds> meshes,
    Map<String, Matrix4> binds,
  ) {
    final skin = _casterSkinOf(a.name, meshes, binds);
    final t = skin.palette.isEmpty ? null : a.jointTable;
    if (t == null) return null;
    final idx = t.poseJoints(skin.palette);
    // Without a pose every joint is the identity.
    final posed = skin.posedFor(
      idx == null ? null : t.joints,
      idx == null ? 0 : t.jointsAt,
      idx == null ? -1 : t.jointsVersion,
      idx,
    );
    if (!posed) return null;
    final b = skin.box;
    _posedMin.setValues(b[0], b[1], b[2]);
    _posedMax.setValues(b[3], b[4], b[5]);
    return _posedBox;
  }
}

/// [a]'s world × render [scale] in a kept matrix that the next call
/// overwrites.
Matrix4 _scaledWorld(SceneAgent a, Vector3 scale) => _casterWorld
  ..storage.setAll(0, a.world)
  ..scaleByVector3(scale);
