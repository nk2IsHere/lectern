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

  void clear() {
    floats.clear();
    bytes.clear();
    changed.clear();
    written.clear();
  }
}

extension _TtSteady on LookPasses {
  /// Marks [params], a kept set's MaterialParams that its lighting left as
  /// last frame's, as steady unless the shadow pass changes it this frame.
  void _steadyCandidate(Float32List params, Uint8List bytes) {
    _steady.floats.add(params);
    _steady.bytes.add(bytes);
  }

  /// [v[o..o+3]] of a set's MaterialParams = a, b, c, d (each stored as the
  /// list's float), noting a block whose bits changed.
  void _putParams4(
    Float32List v,
    int o,
    double a,
    double b,
    double c,
    double d,
  ) {
    final x0 = v[o], x1 = v[o + 1], x2 = v[o + 2], x3 = v[o + 3];
    _TtShadowPlan._put4(v, o, a, b, c, d);
    if (!_sameBits(x0, v[o]) ||
        !_sameBits(x1, v[o + 1]) ||
        !_sameBits(x2, v[o + 2]) ||
        !_sameBits(x3, v[o + 3])) {
      _steady.changed.add(v);
    }
  }

  /// Writes [base] and the packed lighting [lit] into the MaterialParams of
  /// [st] and keeps the block's last bits. The frame's end compares them
  /// with the block's final bits, after the shadow pass wrote its values.
  void _putParams(_SetState st, Float32List base, List<Vector4> lit) {
    final words = st.paramsWords;
    if (st.writtenIn != _slots.frame) {
      st.writtenIn = _slots.frame;
      // alloc: once per set and view
      (st.lastWords ??= Int64List(words.length)).setAll(0, words);
      _steady.written.add(st);
    }
    st.params.setAll(0, base);
    LookPasses._putLighting(st.params, lit);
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
    s.clear();
  }

  /// The same float bits: a NaN is never the same.
  static bool _sameBits(double x, double y) =>
      x == y && x.isNegative == y.isNegative;
}
