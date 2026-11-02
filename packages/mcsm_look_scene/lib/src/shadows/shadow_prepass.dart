// The occlusion pass's merge with the depth prepass and its retained draws.
part of 'shadows.dart';

extension _ShadowPrepass on TtShadows {
  _RetainedOcclusion? _retainedFor({required bool merged}) {
    if (!TtShadows.retainedDefault ||
        !gpu.mcsmRetainedDraws ||
        PipelineWarm.active) {
      return null;
    }
    return merged
        ? _retainedMerged ??= _RetainedOcclusion(this, _info.textures.length)
        : _retainedApart ??= _RetainedOcclusion(this, _info.textures.length);
  }

  /// Called before each render: a deferral the last render never took up
  /// stops deferring (and that frame's receivers read last frame's buffer).
  void _checkPending() {
    if (_pending == null) return;
    _pending = null;
    _mergeBroken = true;
    warn?.call(
      'look: the shadow occlusion pass waited for a depth prepass that did '
      'not run; it is drawn on its own from now on',
    );
  }

  void _miss(String why) => mergeMisses[why] = (mergeMisses[why] ?? 0) + 1;

  static bool _sameMatrix(Matrix4 a, Matrix4 b) {
    final x = a.storage, y = b.storage;
    for (var i = 0; i < 16; i++) {
      if (x[i] != y[i]) return false;
    }
    return true;
  }
}
