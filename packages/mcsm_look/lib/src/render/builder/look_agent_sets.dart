part of 'look_passes.dart';

/// An agent's sets as its walk finds them (the meshes shown, their
/// primitives and materials, the outline hulls), kept while what they read
/// holds: the look, the texture swaps and their version, the mesh list, the
/// rig and the `Mesh <stem> - Visible` keys read (the one-builder spec's
/// G1.6: the walk keeps an agent's batches while its keys hold, as S2's
/// does; perf: a skinned agent's sets were made anew each frame).
final class _AgentSets {
  // alloc-cold: an agent whose sets changed
  _AgentSets(SceneAgent a, this.look, this.textures, this.meshes, this.rig)
    : reads = KeyReads(a);
  final AgentLook look;
  final TextureSwaps? textures;
  int texturesVersion = -1;
  final List<String> meshes;
  final String? rig;

  /// The keys read (the meshes' Visible keys), their values as read; the
  /// agent's keys version and set they were read at, when it has them.
  final KeyReads reads;
  int? keysVersion;
  Object? keysSet;

  final sets = <(String, TtMaterial, int, LookObject, _Prim)>[];

  /// The light groups of the sets' diffuse textures under [castGroupsLook]
  /// (LookPasses._castsAny).
  Set<String>? castGroups;
  AgentLook? castGroupsLook;

  /// The bits of the view's lights that cast that [castGroups] cast into,
  /// of the masks of [castStamp] ([_GroupMasks]).
  int castBits = 0, castStamp = -1;
  Set<String>? castBitsOf;

  /// Each set's texture instance epoch when its mode was read
  /// (AgentLook.textureInstanceEpochOf: a texture instance's keys read
  /// again with the look kept, its alpha mode among them).
  final epochs = <int>[];

  /// The glowing blocks of the sets in the look and at the texture epoch that
  /// they were found for (look_lamps.dart).
  List<_Lamp> lamps = const [];
  Object? lampsFrom;
  int lampsEpoch = -1;
  final hulls = <(String, TtMaterial, _Prim, String)>[];
  final setIndex = <String, int>{};
  final meshBounds = <String, MeshBounds>{};
  Map<String, Matrix4>? binds;

  /// The agent's manifest entry in the frame that last asked for these sets.
  SliceAgent? entry;

  /// The agent object, its mesh list and its look's texture epoch that the
  /// sets last held for. [rigid] is set when the agent had no skeleton then.
  SceneAgent? agent;
  List<String>? meshesOf;
  int lookEpoch = -1;
  bool rigid = true;

  /// Whether these sets hold for [a] with [look] by the versions alone. The
  /// agent object, keys, texture swaps, mesh list and look are those that
  /// they last held for. A false answer says nothing.
  bool heldBy(SceneAgent a, AgentLook look) {
    final v = a.keysVersion;
    final swaps = a.textures;
    return identical(agent, a) &&
        identical(this.look, look) &&
        v != null &&
        v == keysVersion &&
        identical(a.keysSet, keysSet) &&
        identical(meshesOf, a.meshes) &&
        rigid == (a.bones == null) &&
        identical(textures, swaps) &&
        (swaps == null || swaps.version == texturesVersion) &&
        look.textureEpoch == lookEpoch;
  }

  /// Takes [a] and [look] as the ones these sets hold for.
  void heldFor(SceneAgent a, AgentLook look) {
    agent = a;
    meshesOf = a.meshes;
    lookEpoch = look.textureEpoch;
    rigid = a.bones == null;
  }

  /// The bounds of the meshes of the entry's mesh list [casterMeshesOf],
  /// for the caster box.
  List<MeshBounds>? casterMeshes;
  Object? casterMeshesOf;

  /// Whether these sets hold for [a] with [look] and [rig].
  bool holds(SceneAgent a, AgentLook look, String? rig) {
    if (!identical(this.look, look) ||
        this.rig != rig ||
        !identical(textures, a.textures) ||
        (textures != null && textures!.version != texturesVersion) ||
        !_sameStems(meshes, a.meshes)) {
      return false;
    }
    // A set whose texture instance's keys moved holds while its draw mode
    // does: an instance's Alpha alone moving keeps the sets (perf: the
    // escape's fading clouds made their sets again in every frame).
    for (var i = 0; i < sets.length; i++) {
      final (_, tt, mode, _, _) = sets[i];
      final epoch = look.textureInstanceEpochOf(tt.diffuseTexture);
      if (epoch == epochs[i]) continue;
      if (ttDrawMode(tt, look) != mode) return false;
      epochs[i] = epoch;
    }
    final v = a.keysVersion;
    if (v != null && v == keysVersion && identical(keysSet, a.keysSet)) {
      return true;
    }
    if (!reads.holds(a)) return false;
    keysVersion = v;
    keysSet = a.keysSet;
    return true;
  }

  static bool _sameStems(List<String> a, List<String> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Each scene's kept sets by agent name.
final _agentSetsBy = Expando<Map<String, _AgentSets>>('S1 agent sets');

extension _TtAgentSets on LookPasses {
  /// [a]'s sets in [frame] with [look]: last frame's while they hold, else
  /// made anew and kept.
  _AgentSets _agentSets(SceneAgent a, AgentLook look, LookFrame frame) {
    // A skinned agent's meshes are its rig's (the manifest's outputs.rig:
    // one glTF mesh per Telltale mesh, with the rig's skin).
    final entry = frame.entry(a.name);
    final rig = switch (entry?.json['outputs']) {
      {'rig': final String r} when a.bones != null => r,
      _ => null,
    };
    // alloc: once per scene
    final byName = _agentSetsBy[frame] ??= {};
    final had = byName[a.name];
    if (had != null && had.holds(a, look, rig)) {
      return had
        ..entry = entry
        ..heldFor(a, look);
    }
    return byName[a.name] = _makeSets(a, look, frame, rig)
      ..entry = entry
      ..heldFor(a, look);
  }

  /// Whether the texture of [tt] shows on [a]: neither its Visible key nor a
  /// Shader* call, by either name of the texture, hides it.
  bool _shownTexture(SceneAgent a, AgentLook look, TtMaterial tt) =>
      look.textureVisible(tt.diffuseTexture) &&
      !(a.textures != null &&
          _TtTextures._textureNames(tt).any(a.textures!.hidden));

  // alloc-cold: an agent whose sets changed
  _AgentSets _makeSets(
    SceneAgent a,
    AgentLook look,
    LookFrame frame,
    String? rig,
  ) {
    final entry = frame.entry(a.name);
    final k = _AgentSets(a, look, a.textures, List.of(a.meshes), rig)
      ..texturesVersion = a.textures?.version ?? -1
      ..keysVersion = a.keysVersion
      ..keysSet = a.keysSet;
    final sets = k.sets, hulls = k.hulls, setIndex = k.setIndex;
    // The meshes shown: each one's `Mesh <stem> - Visible` key when set
    // (S1's Mouth.lua swaps the mouths with them; chores hide a head), else
    // as the scene loads it (the manifest's visible flag: a rig's other
    // mouths and helmets start hidden), as the look's binding applies them.
    final loaded = entry == null
        ? const <String, bool>{}
        : _loaded[entry] ??= {
            for (final m
                in ((entry.json['meshes'] as List?) ?? const []).cast<Map>())
              if (m['mesh'] case final String file)
                file.toLowerCase().replaceFirst(_d3dmesh, ''):
                    m['visible'] != false,
          };
    bool shown(String stem) {
      final key = meshVisibleKey(stem);
      final v = a.keys(key);
      k.reads.put(key, snapRead(v));
      return switch (v) {
        final bool v => v,
        _ => loaded[stem.toLowerCase()] ?? true,
      };
    }

    final wanted = {
      for (final m in a.meshes)
        if (shown(m)) m.toLowerCase(),
    };
    for (final stem in rig == null ? a.meshes : [rig]) {
      final file = rig == null ? 'meshes/$stem.glb' : stem;
      final mesh = file.substring(0, file.length - 4);
      final key = mesh.toLowerCase();
      final glb = _glbs.containsKey(key)
          ? _glbs[key]
          : _glbs[key] = _Glb.read(sliceGameFile(slice, file));
      if (glb == null || glb.skinned != (rig != null)) continue;
      k.meshBounds.addAll(glb.bounds);
      if (rig != null) k.binds = glb.binds;
      if (rig == null && !wanted.contains(stem.toLowerCase())) continue;
      for (final (i, prim) in glb.primitives.indexed) {
        if (rig != null && !wanted.contains(prim.mesh)) continue;
        final name = prim.material;
        final tt = name == null ? null : glb.materials[name];
        if (tt == null) continue;
        // An outline hull draws after its set ([_hullDraw]), and not at all
        // while the texture of its set is hidden. The alpha of a hull is
        // read from the draw of its set, which a hidden set has not.
        if (tt.outlineHull || name!.endsWith(' hull')) {
          if (!_shownTexture(a, look, tt)) continue;
          hulls.add((
            rig == null ? '$stem#$i' : '$mesh#$i',
            tt,
            prim,
            '${rig == null ? stem : prim.mesh}|${name!.substring(0, name.length - 5)}',
          ));
          continue;
        }
        if (!_shownTexture(a, look, tt)) continue;
        setIndex['${rig == null ? stem : prim.mesh}|$name'] = sets.length;
        final mode = ttDrawMode(tt, look);
        final group = look.groupFor(tt.diffuseTexture);
        final lightmapped = ttLightmapped(tt, look);
        final o = _objects.putIfAbsent(
          '${a.name}|$group|$lightmapped',
          () => LookObject(a.name, group, lightmapped: lightmapped),
        );
        sets.add((rig == null ? '$stem#$i' : '$mesh#$i', tt, mode, o, prim));
        k.epochs.add(look.textureInstanceEpochOf(tt.diffuseTexture));
      }
    }
    return k;
  }
}

/// A palette set's world matrix (flutter_scene's frame), as the look
/// places it each frame (LookBinding._placePaletteSets,
/// formats/telltale/visual/meshes.md "How the exe draws a
/// local-transform palette set"): type 0 faces the camera at
/// p + g·R·t (p, R the agent's world position and rotation, g its Render
/// Global Scale, t the entry's translation), scaled by the agent's render
/// scale; other types take the entry's transform under the agent's world.
Matrix4 _paletteSet(
  LocalTransformEntry entry,
  Matrix4 world,
  Vector3 scale,
  String agent,
  LookFrame frame,
  MirroredCamera camera,
) {
  final p = world.getTranslation();
  final r = world.getRotation();
  for (var i = 0; i < 3; i++) {
    final c = r.getColumn(i);
    final l = c.length;
    if (l > 0) r.setColumn(i, c / l);
  }
  final g = switch (frame.valueOf(agent, 'Render Global Scale')) {
    final num v => v.toDouble(),
    _ => 1.0,
  };
  final t = entry.translation;
  if (entry.cameraFacing == 0) {
    final f = camera.forward.clone();
    final right = camera.up.cross(-f)..normalize();
    final up = (-f).cross(right);
    final at = p + r.transformed(Vector3(t.x, t.y, -t.z) * g);
    return Matrix4.identity()
      ..setTranslation(at)
      ..setRotation(Matrix3.columns(-right, up, f))
      ..scaleByVector3(scale);
  }
  final q = entry.rotation;
  final local = Matrix4.compose(
    Vector3(t.x, t.y, -t.z),
    Quaternion(-q.x, -q.y, q.z, q.w),
    Vector3.all(1),
  );
  return world.clone()
    ..scaleByVector3(scale)
    ..multiply(local);
}
