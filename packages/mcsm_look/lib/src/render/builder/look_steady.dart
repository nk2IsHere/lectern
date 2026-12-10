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

  /// A block's last bits while [_TtSteady._putParams] writes it.
  Int64List scratch = Int64List(0);

  void clear() {
    floats.clear();
    bytes.clear();
    changed.clear();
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
  /// [st] and compares their bits with the block's last ones. A block that
  /// keeps its bits is a steady candidate. A changed block is marked
  /// rewritten and is not steady this frame.
  void _putParams(_SetState st, Float32List base, List<Vector4> lit) {
    final params = st.params, words = st.paramsWords;
    final n = words.length;
    final s = _steady;
    if (s.scratch.length < n) {
      // alloc: once the scratch is outgrown
      s.scratch = Int64List(n * 2);
    }
    final had = s.scratch..setRange(0, n, words);
    params.setAll(0, base);
    LookPasses._putLighting(params, lit);
    var same = true;
    for (var i = 0; same && i < n; i++) {
      same = had[i] == words[i];
    }
    if (same) {
      _steadyCandidate(params, st.paramsBytes);
      return;
    }
    s.changed.add(params);
    _slots.markRewritten(st.paramsBytes);
  }

  /// Marks the frame's candidates that the shadow pass left alone.
  void _markSteadyParams() {
    final s = _steady;
    for (var i = 0; i < s.floats.length; i++) {
      if (!s.changed.contains(s.floats[i])) _slots.markSteady(s.bytes[i]);
    }
    s.clear();
  }

  /// The same float bits: a NaN is never the same.
  static bool _sameBits(double x, double y) =>
      x == y && x.isNegative == y.isNegative;
}
