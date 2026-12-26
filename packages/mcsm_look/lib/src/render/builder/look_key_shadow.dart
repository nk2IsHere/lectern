part of 'look_passes.dart';

// The shadows that characters throw from the light that shows them, in a scene
// that a look lights anew. The baked light of such a scene has no shadow of
// them. The map holds the characters and what moves with them alone, thus the
// ceiling of a room does not hide its light.

const _keyMap = 'key_shadow', _keyDepth = 'key_shadow_depth';
const _keyTexture = TargetTexture(_keyMap);
const _keyColours = [
  Attachment(_keyMap, clear: [1, 1, 1, 1]),
];
const _keyDepths = Attachment(_keyDepth, clearDepth: 1, clearStencil: 0);

/// The texels across the map and half of its reach in units of length.
const _keyTexels = 2048, _keyReach = 24.0;

/// The place of the map among the maps of a view ([_TtShadowKeep._casterDraw]).
const _keyIndex = _TtShadowPlan._maxCasters + 2;

/// The largest radius of a set in the map. A larger one is no person but a
/// monster or a moving part of the scene.
const _keyLargest = 4.0;

/// The least reach of a light that shows a whole shot. A smaller one is a lamp.
const _keyLeast = 30.0;

/// The sines of the lowest and of the highest direction to the light. A lower
/// one draws shadows without end and a higher one none beside the feet.
const _keyLow = 0.15, _keyHigh = 0.5;

/// The cosines of the least and of the largest angle over the ground between
/// the light and the way back to the camera. A light from behind the characters
/// throws their shadows out of the shot and one from the camera hides them.
const _keyAside = 0.94, _keySide = 0.45;

/// The cosine of the turn of the character's light that gives the shadow a new
/// direction within a shot, and the frames after a cut that do so too.
const _keyTurn = 0.94;
const _keySettles = 3;

/// The light that shows the characters of a shot, with its map.
final class _KeyShadow {
  final toward = Vector3.zero();

  /// The direction to the light of the character that [toward] was made from,
  /// and the frames since the cut.
  final from = Vector3.zero(), now = Vector3.zero();
  int age = 0;
  final map = _SunMap();
  final casters = KeptList<_ShadowSet>();
  final cut = CameraCut();

  /// The light group and the place of the character that the shot shows, found
  /// at its cut.
  String? group;
  final at = Float64List(3);
}

extension _TtKeyShadow on LookPasses {
  /// The pass of the map, or null in a frame without a character near the
  /// camera or a light that shows it. Writes the light's rows of the block.
  PassPlan? _keyPass(
    _Sunlit lit,
    LookFrame frame,
    MirroredCamera camera,
    Map<String, TargetSpec> targets,
  ) {
    final k = lit.key, b = lit.block, from = lit.casters, l = lit.light;
    targets
      ..[_keyMap] = _spec(_keyTexels, _keyTexels, 'R32_FLOAT')
      ..[_keyDepth] = _spec(_keyTexels, _keyTexels, 'D32_FLOAT_S8X24_UINT');
    if (k.cut.next(_sunlitState.camera!) || k.group == null) {
      _findPerson(k, from, camera);
      k.age = 0;
    }
    final found =
        l.cast > 0 && k.group != null && _takeKey(k, l, frame, camera);
    final list = k.casters..clear();
    if (found) {
      _fitLight(k.toward, k.map, _keyReach, 0, b, _Sunlit.keyRow * 4, camera);
      final m = k.map.toNdc.storage, sets = from.sets, s = from.spheres;
      for (var i = 0; i < sets.length; i++) {
        final r = s[4 * i + 3];
        if (from.rests[i] == _SunCasters.still || r > _keyLargest) continue;
        if (_SunCasters.isIn(m, s, 4 * i, r / _keyReach)) list.add(sets[i]);
      }
    }
    // The sky lights a scene with a real sun in the shade, else the room does.
    final sun = l.sun, bright = 0.3 * sun[0] + 0.59 * sun[1] + 0.11 * sun[2];
    _TtShadowPlan._put4(
      b,
      _Sunlit.castRow * 4,
      list.isEmpty ? 0 : l.cast,
      bright < 0.5 ? 0.6 : 0,
      l.occlusion,
      ViewOcclusion.scaleOf(_windowLines) + l.skinOcclusion / 10,
    );
    if (list.isEmpty) return null;
    final map = k.map;
    _drawCasters(map, list, _keyIndex, _keyTexels);
    return _pass(_keyMap, _keyColours, _keyDepths, map.draws, onces: map.onces);
  }

  /// Finds the character nearest to [camera] in the view among [from].
  void _findPerson(_KeyShadow k, _SunCasters from, MirroredCamera camera) {
    final p = camera.position, f = camera.forward, s = from.spheres;
    var best = double.infinity;
    k.group = null;
    for (var i = 0; i < from.sets.length; i++) {
      if (!from.sets[i].person || s[4 * i + 3] > _keyLargest) continue;
      final x = s[4 * i] - p.x, y = s[4 * i + 1] - p.y, z = s[4 * i + 2] + p.z;
      if (x * f.x + y * f.y - z * f.z < 0) continue;
      final far = x * x + y * y + z * z;
      if (far >= best) continue;
      best = far;
      k
        ..group = from.sets[i].group
        ..at[0] = s[4 * i]
        ..at[1] = s[4 * i + 1]
        ..at[2] = s[4 * i + 2];
    }
  }

  /// Gives [k] its direction. It is that of the look, or the one to the light of
  /// the character as far as the shot shows the shadow then. It stays for the
  /// shot, also when the camera turns. Returns false without a light.
  bool _takeKey(
    _KeyShadow k,
    BakedSceneLight l,
    LookFrame frame,
    MirroredCamera camera,
  ) {
    if (l.key case final d?) {
      k.toward
        ..setValues(d[0], d[1], d[2])
        ..normalize();
      return true;
    }
    if (!_lightOf(k, frame)) return false;
    if (k.age++ >= _keySettles && k.now.dot(k.from) > _keyTurn) return true;
    return _aimKey(k, camera);
  }

  // alloc-cold: a cut, or a light that turned within a shot.
  /// Turns the direction to the light of the character of [k] to where [camera]
  /// sees the shadow.
  bool _aimKey(_KeyShadow k, MirroredCamera camera) {
    final n = k.now, to = k.toward;
    k.from.setFrom(n);
    var x = n.x, z = n.z;
    final f = camera.forward;
    // The way back to the camera over the ground, in the frame of the scene.
    var bx = -f.x, bz = f.z;
    final back = math.sqrt(bx * bx + bz * bz);
    final across = math.sqrt(x * x + z * z);
    if (back < 0.2) {
      if (across < 1e-3) return false;
      bx = x / across;
      bz = z / across;
    } else {
      bx /= back;
      bz /= back;
    }
    // The part towards the camera and the one beside it.
    final along = across < 1e-3 ? 1.0 : (x * bx + z * bz) / across;
    final beside = x * bz - z * bx < 0 ? -1.0 : 1.0;
    final c = along.clamp(_keySide, _keyAside);
    final s = beside * math.sqrt(1 - c * c);
    final up = n.y.clamp(_keyLow, _keyHigh), by = math.sqrt(1 - up * up);
    x = c * bx + s * bz;
    z = c * bz - s * bx;
    to.setValues(x * by, up, z * by);
    return true;
  }

  /// Sets [_KeyShadow.now] to the direction to the strongest light of the
  /// character, or to the scene's shadow light when no light reaches the whole
  /// shot. Returns false without any.
  bool _lightOf(_KeyShadow k, LookFrame frame) {
    var most = 0.0;
    final to = k.now, lights = frame.lights, q = k.at;
    for (var i = 0; i < lights.length; i++) {
      final s = lights[i], kind = s.kind;
      if (!s.on || !s.groups.contains(k.group)) continue;
      if (kind == LightKind.shadow && most == 0) {
        to.setValues(-s.direction.x, -s.direction.y, -s.direction.z);
        most = 1e-6;
        continue;
      }
      final far = kind == LightKind.point;
      if (!far && kind != LightKind.directional) continue;
      if (far && s.maxDistance < _keyLeast) continue;
      final c = s.finalColor;
      var strength = 0.3 * c.x + 0.59 * c.y + 0.11 * c.z;
      final d = s.direction;
      var x = d.x, y = d.y, z = d.z;
      if (far) {
        x = s.position.x - q[0];
        y = s.position.y - q[1];
        z = s.position.z - q[2];
        final m = s.maxDistance, share = 1 - (x * x + y * y + z * z) / (m * m);
        strength *= share > 0 ? share : 0;
      } else if (y > 0.95 || y < 0) {
        // The light of the sky or of the ground has no shadow.
        continue;
      }
      if (strength <= most) continue;
      most = strength;
      to.setValues(x, y, z);
    }
    if (most == 0) return false;
    to.normalize();
    return true;
  }
}
