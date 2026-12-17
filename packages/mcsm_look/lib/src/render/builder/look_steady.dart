part of 'look_passes.dart';

/// The frame's MaterialParams that may hold last frame's bytes, kept sets'
/// blocks that neither their lighting nor the shadow pass rewrote with other
/// values. The plan marks them steady ([FrameSlots.markSteady]) at its end.
final class _SteadyParams {
  /// Each candidate's floats and its bytes, in order.
  final floats = KeptList<Float32List>();
  final bytes = KeptList<Uint8List>();

  /// The blocks that the shadow pass changed this frame.
  final changed = KeptSet<Float32List>.identity();

  /// The sets whose blocks [_TtSteady._putParams] wrote this frame. Each
  /// one's bits before the write are in its [_SetState.lastWords].
  final written = KeptList<_SetState>();

  /// The sets whose shadow members alone [_TtSteady._putShadowBase] wrote
  /// this frame, with their bits before the write in
  /// [_SetState.lastShadow].
  final shadowWritten = KeptList<_SetState>();

  void clear() {
    floats.clear();
    bytes.clear();
    changed.clear();
    written.clear();
    shadowWritten.clear();
  }
}

/// Packs [o]'s lighting into [lit], the members of [lightingKeys] at their
/// places in the block from slot [_litFrom] to [_litTo]. [_litGap] is the one
/// member between them that is no lighting member.
void _packLit(Float32List lit, ObjectLighting o) {
  final m = _litVectors;
  packLightingValues(m, o);
  for (var k = 0; k < m.length; k++) {
    final at = (_lightingAt[k] - _litFrom) * 4;
    lit.setRange(at, at + 4, m[k].storage);
  }
}

final _lightingAt = Int32List.fromList([
  for (final k in lightingKeys) _paramAt[k]!,
]);
final _litFrom = _paramAt['sh0']!, _litGap = _paramAt['color_plane']!;
final _litTo = _paramAt['light_sb']! + 1;

/// The floats of an object's lighting members ([_packLit]), and the first
/// float of those after [_litGap], the members of a [Lit]'s light.
final _litFloats = (_litTo - _litFrom) * 4;
final _litLightAt = (_litGap + 1 - _litFrom) * 4;
final _litVectors = [for (final _ in lightingKeys) Vector4.zero()];

/// [_TtSteady]'s scratch.
final _litA = Float32List(_litFloats), _litB = Float32List(_litFloats);

extension _TtSteady on LookPasses {
  /// Marks [params], a kept set's MaterialParams that its lighting left as
  /// last frame's, as steady unless the shadow pass changes it this frame.
  void _steadyCandidate(Float32List params, Uint8List bytes) {
    _steady.floats.add(params);
    _steady.bytes.add(bytes);
  }

  /// Writes [v[o..o+3]] of a set's MaterialParams = a, b, c, d (each stored
  /// as the list's float). Returns whether their bits changed.
  static bool _put4Moved(
    Float32List v,
    int o,
    double a,
    double b,
    double c,
    double d,
  ) {
    final x0 = v[o], x1 = v[o + 1], x2 = v[o + 2], x3 = v[o + 3];
    _TtShadowPlan._put4(v, o, a, b, c, d);
    return !_sameBits(x0, v[o]) ||
        !_sameBits(x1, v[o + 1]) ||
        !_sameBits(x2, v[o + 2]) ||
        !_sameBits(x3, v[o + 3]);
  }

  /// WriteParams: writes [base] and the lighting of the object entity [lit]
  /// ([Lit]) into the MaterialParams of [st] and keeps the block's last
  /// bits. The frame's end compares them with the block's final bits, after
  /// the shadow pass wrote its values.
  void _putParams(_SetState st, Float32List base, int lit) {
    final words = st.paramsWords;
    if (st.writtenIn != _slots.frame) {
      st.writtenIn = _slots.frame;
      // alloc: once per set and view
      final last = (st.lastWords ??= Int64List(words.length))..setAll(0, words);
      // The shadow members that _putShadowBase wrote earlier in the frame
      // had these bits before.
      if (st.shadowIn == _slots.frame) {
        last.setAll(_TtShadowPlan._shadow * 2, st.lastShadow!);
      }
      _steady.written.add(st);
    }
    final params = st.params..setAll(0, base);
    _rows.store.t.lit
      ..readSh(lit, params, _litFrom * 4)
      ..readLight(lit, params, (_litGap + 1) * 4);
  }

  /// Returns true when each object of [bounds] holds in its [LitHeld], for
  /// the memo of [stamp], the lighting of its [Lit], bit for bit.
  bool _litRowsHeld(_Bounds bounds, int stamp) {
    final rows = _rows, t = rows.store.t;
    final a = _litA, b = _litB;
    for (var i = 0; i < bounds.ids.length; i++) {
      final e = bounds.ids[i];
      if (rows.heldStamp[e] != stamp) return false;
      t.lit
        ..readSh(e, a)
        ..readLight(e, a, _litLightAt);
      t.litHeld
        ..readSh(e, b)
        ..readLight(e, b, _litLightAt);
      for (var k = 0; k < a.length; k++) {
        final x = a[k], y = b[k];
        if (x != y || x.isNegative != y.isNegative) return false;
      }
    }
    return true;
  }

  /// Notes that the kept sets of the memo of [stamp] hold the lighting
  /// [solved] of [bounds]' objects. Their [LitHeld] takes their [Lit] when
  /// [copy] is true and holds it already otherwise.
  void _holdLit(
    _Bounds bounds,
    KeptMap<LookObject, ObjectLighting> solved,
    int stamp, {
    required bool copy,
  }) {
    final rows = _rows, t = rows.store.t, a = _litA;
    for (var i = 0; i < bounds.ids.length; i++) {
      final e = bounds.ids[i];
      if (copy) {
        t.lit
          ..readSh(e, a)
          ..readLight(e, a, _litLightAt);
        t.litHeld
          ..writeSh(e, a)
          ..writeLight(e, a, _litLightAt);
      }
      rows
        ..heldFrom[e] = solved[bounds.objects[i]]
        ..heldStamp[e] = stamp;
    }
  }

  /// Notes that no memo's kept sets hold the lighting of [bounds]' objects.
  void _dropHeldLit(_Bounds bounds) {
    final rows = _rows;
    for (var i = 0; i < bounds.ids.length; i++) {
      final e = bounds.ids[i];
      rows
        ..heldFrom[e] = null
        ..heldStamp[e] = -1;
    }
  }

  /// Writes the shadow members of [base] into the MaterialParams of [st].
  /// Its other members must hold the bits that [_putParams] would write.
  /// Keeps the members' last bits for the frame's end.
  void _putShadowBase(_SetState st, Float32List base) {
    final frame = _slots.frame;
    if (st.writtenIn != frame && st.shadowIn != frame) {
      st.shadowIn = frame;
      // alloc: once per set and view that receives
      (st.lastShadow ??= Int64List(8)).setAll(0, st.shadowWords);
      _steady.shadowWritten.add(st);
    }
    const from = _TtShadowPlan._shadow * 4;
    st.params.setRange(from, from + 16, base, from);
  }

  /// Marks the frame's candidates that the shadow pass left alone.
  /// A written block that ends with its last bits is steady too. Any other
  /// written block is marked rewritten.
  void _markSteadyParams() {
    final s = _steady;
    for (var i = 0; i < s.floats.length; i++) {
      if (!s.changed.contains(s.floats[i])) _slots.markSteady(s.bytes[i]);
    }
    for (var i = 0; i < s.written.length; i++) {
      final st = s.written[i];
      final words = st.paramsWords, last = st.lastWords!;
      var same = true;
      for (var j = 0; same && j < words.length; j++) {
        same = last[j] == words[j];
      }
      if (same) {
        _slots.markSteady(st.paramsBytes);
      } else {
        _slots.markRewritten(st.paramsBytes);
      }
    }
    final frame = _slots.frame;
    for (var i = 0; i < s.shadowWritten.length; i++) {
      final st = s.shadowWritten[i];
      // A whole write later in the frame compares the whole block above.
      if (st.writtenIn == frame) continue;
      final words = st.shadowWords, last = st.lastShadow!;
      var same = true;
      for (var j = 0; same && j < 8; j++) {
        same = last[j] == words[j];
      }
      if (same) {
        _slots.markSteady(st.paramsBytes);
      } else {
        _slots.markRewritten(st.paramsBytes);
      }
    }
    s.clear();
  }

  /// The same float bits: a NaN is never the same.
  static bool _sameBits(double x, double y) =>
      x == y && x.isNegative == y.isNegative;
}
