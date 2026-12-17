part of 'look_passes.dart';

// Stage duplicates: two agents in one place showing the same blocks, whose
// faces lie exactly in one plane (Ep104's launch: the build animation's
// obj_redstoneMachineCowapultLauncherWitherCBlocks and the assembled
// obj_redstoneMachineLauncherWitherC). GameApp.exe's 24-bit depth makes
// such faces tie, and the agent earlier in the scene's agent list wins
// (formats/telltale/visual/shadows.md "Equal-depth surfaces"); float depth
// puts two triangulations of one plane a rounding step apart pixel by pixel.

/// Each later duplicate draws a few 24-bit depth steps further back: its
/// view's FrameInfo with the projection's depth row moved
/// ([_duplicateInfo]). Duplicates are rigid agents (no skeleton) with the
/// same world matrix, bounds of nearly one sphere (under 60 m across), a
/// diffuse texture in common and no mesh in common (copies of one prop
/// share their meshes and are moved apart once spawned).
extension _TtDuplicates on LookPasses {
  /// [a]'s duplicate level in the view being built: 0, or one more than
  /// the highest level of the earlier agents it duplicates. Agents are
  /// asked in the scene's agent order; [_duplicatesSeen] holds this view's
  /// earlier rigid agents.
  int _duplicateLevel(
    SceneAgent a,
    List<(String, TtMaterial, int, LookObject, _Prim)> sets,
    _Bounds bounds,
  ) {
    if (a.bones != null || bounds.objects.isEmpty) return 0;
    var level = 0;
    _DuplicateShape? shape;
    final seen = _duplicatesSeen;
    // The earlier agents at the same translation x. The x sets most agents
    // apart.
    final x = a.world[12];
    for (var i = seen.firstAt[x] ?? -1; i >= 0; i = seen.next[i]) {
      final b = seen.agents[i];
      if (!LookPasses._sameBits(a.world, b.world)) continue;
      shape ??= _shapeOf(a, sets, bounds);
      if (_sameShape(shape, _shapeOf(b, seen.sets[i], seen.bounds[i]))) {
        level = math.max(level, seen.levels[i] + 1);
      }
    }
    level = math.min(level, _maxDuplicateLevel);
    final at = seen.agents.length;
    seen.agents.add(a);
    seen.sets.add(sets);
    seen.bounds.add(bounds);
    seen.levels.add(level);
    // A NaN x is the same as no other agent's.
    if (x == x) {
      seen.next.add(seen.firstAt[x] ?? -1);
      seen.firstAt[x] = at;
    } else {
      seen.next.add(-1);
    }
    return level;
  }

  /// [a]'s shape, kept while its sets are (the agent memo's).
  _DuplicateShape _shapeOf(
    SceneAgent a,
    List<(String, TtMaterial, int, LookObject, _Prim)> sets,
    _Bounds bounds,
  ) => _duplicateShapes[sets] ??= _newShape(a, sets, bounds);

  // alloc-cold: once per agent's sets, and only for agents in one place
  _DuplicateShape _newShape(
    SceneAgent a,
    List<(String, TtMaterial, int, LookObject, _Prim)> sets,
    _Bounds bounds,
  ) {
    // The objects' spheres in the view's rows ([SetBounds]).
    final t = _rows.store.t.setBounds, e0 = bounds.ids[0];
    final c = Vector3(t.center(e0, 0), t.center(e0, 1), t.center(e0, 2));
    var r = t.radius(e0);
    final ci = Vector3.zero();
    for (var i = 1; i < bounds.objects.length; i++) {
      final e = bounds.ids[i];
      ci.setValues(t.center(e, 0), t.center(e, 1), t.center(e, 2));
      r = mergeSphere(c, r, ci, t.radius(e));
    }
    return _DuplicateShape(
      c,
      r,
      {for (final m in a.meshes) m.toLowerCase()},
      {for (final (_, tt, _, _, _) in sets) ?tt.diffuseTexture},
    );
  }

  static bool _sameShape(_DuplicateShape a, _DuplicateShape b) {
    final big = math.max(a.radius, b.radius);
    if (big <= 0 || big > 30) return false;
    if (math.min(a.radius, b.radius) < 0.75 * big) return false;
    if (a.centre.distanceTo(b.centre) > 0.25 * big) return false;
    if (a.meshes.any(b.meshes.contains)) return false;
    return a.textures.any(b.textures.contains);
  }

  /// The view's FrameInfo role for duplicate [level]: the camera's with
  /// each clip z moved by [level] × [_duplicateStep] × w, so depth grows by
  /// that much everywhere and nothing else of the draw changes. One role
  /// per view and level, its bytes set once a view.
  Uint8List _duplicateInfo(int level, MirroredCamera camera) {
    if (_duplicateInfos[level] case final b?) return b;
    final b = Float32List(28);
    final m = camera.transform.storage;
    b.setAll(0, m);
    for (var c = 0; c < 4; c++) {
      b[c * 4 + 2] = m[c * 4 + 2] + level * _duplicateStep * m[c * 4 + 3];
    }
    b[16] = camera.position.x;
    b[17] = camera.position.y;
    b[18] = camera.position.z;
    // alloc: a role name per view and level a duplicate draws at
    return _duplicateInfos[level] = _role(
      'S1 FrameInfo $_view +$level',
      b.buffer.asUint8List(),
    );
  }
}

/// Eight steps of a 24-bit depth buffer: past the rounding of two
/// triangulations of one plane in float depth, as the exe's depth settles
/// them.
const double _duplicateStep = 8 / 16777216;
const int _maxDuplicateLevel = 4;

/// The rigid agents drawn so far in the view being built, with their sets,
/// bounds and duplicate levels (lists kept from view to view).
final class _DuplicatesSeen {
  final agents = KeptList<SceneAgent>();
  final sets = KeptList<List<(String, TtMaterial, int, LookObject, _Prim)>>();
  final bounds = KeptList<_Bounds>();
  final levels = KeptList<int>();

  /// The last agent at each world x. [next] holds each agent's earlier one
  /// at its x, or −1.
  final firstAt = KeptMap<double, int>();
  final next = KeptList<int>();

  void clear() {
    agents.clear();
    sets.clear();
    bounds.clear();
    levels.clear();
    firstAt.clear();
    next.clear();
  }
}

/// An agent's place and contents for the duplicate test: its bounds as one
/// sphere, its mesh stems and its diffuse textures.
final class _DuplicateShape {
  _DuplicateShape(this.centre, this.radius, this.meshes, this.textures);
  final Vector3 centre;
  final double radius;
  final Set<String> meshes, textures;
}
