part of 'look_passes.dart';

/// A draw of the glow mask or the glow over pass kept with the main pass's
/// draw that it draws again. It is the frame's draw while that draw is the
/// same object and the values of its block, its switches, the view's size,
/// the emissive map and the camera's axis are the same.
final class _GlowKept {
  _GlowKept(
    this.plan,
    Uint8List block,
    this.mode,
    this.width,
    this.height,
    this.map,
    Uint8List? axis,
  ) : _bits = block.buffer.asUint32List(block.offsetInBytes, block.length >> 2),
      _axis = axis?.buffer.asUint32List(axis.offsetInBytes, axis.length >> 2);

  final DrawPlan plan;

  /// The pass of the last frame that took this draw ([LookPasses._glowPass]),
  /// and the draw kept for the next occurrence of the same main pass's draw
  /// in one pass. A pass holds each draw object once.
  int used = 0;
  _GlowKept? next;
  final int mode, width, height;
  final TextureRef? map;
  final Uint32List _bits;
  final Uint32List? _axis;

  /// True when the draw holds for these inputs. [bits] holds the block's
  /// values and [axis] the camera's axis of a glow over draw.
  bool holds(
    int mode,
    int width,
    int height,
    TextureRef? map,
    Uint32List bits,
    Uint32List? axis,
  ) {
    if (mode != this.mode ||
        width != this.width ||
        height != this.height ||
        !identical(map, this.map) ||
        !_same(bits, _bits)) {
      return false;
    }
    final a = _axis;
    return axis == null ? a == null : a != null && _same(axis, a);
  }

  static bool _same(Uint32List now, Uint32List kept) {
    final n = kept.length;
    for (var i = 0; i < n; i++) {
      if (now[i] != kept[i]) return false;
    }
    return true;
  }
}

extension _TtGlowKeep on LookPasses {
  /// The switches of a glow draw as bits, in the order over the opaque mask,
  /// over the opaque prepass, double-sided and emissive.
  static int _modeOf(_GlowSet s, bool over, bool prepass) =>
      (over ? 1 : 0) |
      (prepass ? 2 : 0) |
      (s.doubleSided ? 4 : 0) |
      (s.emissive != null ? 8 : 0);

  /// Writes the values of [s]'s glow block into [_glowValues], the four of
  /// MaskInfo or the eight of GlowEmissiveInfo with the diffuse UV keys.
  /// Returns their count.
  int _glowValuesOf(_GlowSet s) {
    final f = _glowValues;
    final e = s.emissive;
    final g = s.glow;
    if (e == null) {
      f[0] = g;
      f[1] = g;
      f[2] = g;
      f[3] = g == 0 ? 1 : g;
      return 4;
    }
    final uv = _blockBytes(
      s.draw.pixelResources.blocks['MaterialParams']!,
    ).buffer.asFloat32List(7 * 16, 4);
    f[0] = g;
    f[1] = e.scale;
    f[2] = e.alpha + 0.0;
    f[3] = 0;
    for (var i = 0; i < 4; i++) {
      f[4 + i] = uv[i];
    }
    return 8;
  }

  // alloc: a glow draw's block, made when its values change
  /// A new block of the first [n] values of [_glowValues].
  Uint8List _glowBlock(int n) => Float32List.fromList(
    Float32List.sublistView(_glowValues, 0, n),
  ).buffer.asUint8List();

  /// The kept glow draw of [s] in [kept] for these inputs, the first that
  /// this pass did not take yet, or null.
  DrawPlan? _keptGlow(
    Expando<_GlowKept> kept,
    _GlowSet s,
    int mode,
    Uint32List? axis,
  ) {
    var k = kept[s.draw];
    while (k != null && k.used == _glowPass) {
      k = k.next;
    }
    if (k == null) return null;
    final n = _glowValuesOf(s);
    final bits = n == 4 ? _glowBits4 : _glowBits;
    if (!k.holds(mode, width, height, s.emissive?.map, bits, axis)) {
      return null;
    }
    k.used = _glowPass;
    return k.plan;
  }

  /// Keeps [made] for [s] in [kept] in place of the first draw that this
  /// pass did not take yet.
  void _keepGlow(Expando<_GlowKept> kept, _GlowSet s, _GlowKept made) {
    made.used = _glowPass;
    var k = kept[s.draw];
    if (k == null || k.used != _glowPass) {
      made.next = k?.next;
      kept[s.draw] = made;
      return;
    }
    while (k!.next != null && k.next!.used == _glowPass) {
      k = k.next;
    }
    made.next = k.next?.next;
    k.next = made;
  }
}
