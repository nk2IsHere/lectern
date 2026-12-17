part of 'look_passes.dart';

/// The light groups of a list of shadow lights as bits: a group's mask has
/// bit k when light k of the list lights it. The masks are made again when a
/// light of the list or its groups change, and [stamp] moves with them.
final class _GroupMasks {
  // alloc: once per builder
  final _masks = KeptMap<String, int>();

  /// The lights and their groups that the masks were made from.
  // alloc: once per builder
  final _lights = KeptList<TtLight>();
  // alloc: once per builder
  final _groups = KeptList<Set<String>>();

  int stamp = -1;
  static int _stamps = 0;

  /// The most lights that the masks hold a bit for. The lights past them
  /// have none.
  static const maxLights = 62;

  /// The mask of group [g].
  int of(String g) => _masks[g] ?? 0;

  /// Makes the masks of [lights] unless they are the last ones.
  void update(List<TtLight> lights) {
    final n = lights.length < maxLights ? lights.length : maxLights;
    var same = n == _lights.length && stamp >= 0;
    for (var k = 0; same && k < n; k++) {
      same =
          identical(lights[k], _lights[k]) &&
          identical(lights[k].groups, _groups[k]);
    }
    if (!same) _make(lights);
  }

  // alloc-cold: shadow lights or light groups that changed
  void _make(List<TtLight> lights) {
    _masks.clear();
    _lights.clear();
    _groups.clear();
    for (var k = 0; k < lights.length && k < maxLights; k++) {
      final l = lights[k];
      _lights.add(l);
      _groups.add(l.groups);
      for (final g in l.groups) {
        _masks[g] = of(g) | 1 << k;
      }
    }
    stamp = ++_stamps;
  }
}

/// Caster and receiver bits of the shadow lights (castsFor and receivesFor
/// as [_GroupMasks] bits), kept on the casters and sets while the masks
/// hold.
extension _TtShadowMasks on LookPasses {
  /// The shadow lights of [masks] that [c] casts into ([castsFor]), light k
  /// at bit k.
  static int _castBits(_ShadowAgent c, _GroupMasks masks) {
    if (c.castStamp == masks.stamp) return c.castBits;
    c.castStamp = masks.stamp;
    return c.castBits = _castBitsOf(c.look, c.groups, masks);
  }

  // alloc-cold: a caster's first frame or shadow lights that changed
  static int _castBitsOf(
    AgentLook look,
    Set<String> groups,
    _GroupMasks masks,
  ) {
    if (!look.castShadow) return 0;
    if (look.castGroup case final g?) return masks.of(g);
    var bits = 0;
    for (final g in groups) {
      bits |= masks.of(g);
    }
    return bits;
  }

  /// The lights of [masks] whose shadows [s] receives ([receivesFor]), light
  /// k at bit k.
  static int _receiveBits(_ShadowSet s, _GroupMasks masks) {
    if (s.receiveStamp == masks.stamp) return s.receiveBits;
    s.receiveStamp = masks.stamp;
    return s.receiveBits = _receiveBitsOf(s, masks);
  }

  /// The projectors of [masks] whose textures [s] receives, projector i at
  /// bit i.
  static int _goboBits(_ShadowSet s, _GroupMasks masks) {
    if (s.goboStamp == masks.stamp) return s.goboBits;
    s.goboStamp = masks.stamp;
    return s.goboBits = _receiveBitsOf(s, masks);
  }

  static int _receiveBitsOf(_ShadowSet s, _GroupMasks masks) {
    final look = s.look;
    if (!look.receiveShadows && !look.receiveShadowsDecal) return 0;
    return masks.of(look.receiveGroup ?? s.group);
  }
}
