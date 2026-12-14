part of 'render_host.dart';

/// `MCSM_GPU_PARTS=<pass>,…`: the passes that start a timed part of each
/// frame, at most 15. Each part is submitted as a command buffer of its own,
/// and the profile records its GPU time a frame as `render.gpuPart.<pass>`
/// (`render.gpuPart.start` for the part before the first), so a slow frame
/// shows which passes took the time.
final _gpuParts = [
  for (final p in (Platform.environment['MCSM_GPU_PARTS'] ?? '').split(','))
    if (p.isNotEmpty) p,
];

/// The profile keys of [_gpuParts]' parts, made once.
final _partKeys = [
  'render.gpuPart.start',
  for (final p in _gpuParts) 'render.gpuPart.$p',
];

/// Reports the last finished frame's GPU time, and each part's when
/// [_gpuParts] names any (the runner times them from its next frame).
void _reportGpu(FrameRunner runner, void Function(String, double) t) {
  t('render.gpuOwn', runner.lastGpuOwnMs);
  if (_gpuParts.isEmpty) return;
  if (runner.timedParts.isEmpty) runner.timedParts = _gpuParts;
  final ms = runner.lastPartGpuMs;
  for (var i = 0; i < _partKeys.length && i < ms.length; i++) {
    t(_partKeys[i], ms[i]);
  }
}

/// Reports the counts of the last frame's pulled prepares and their time
/// (FrameRunner.lastPulledCounts).
void _reportPulled(FrameRunner runner, void Function(String, double) t) {
  final c = runner.lastPulledCounts;
  t('count.render.pulled.walks', c[0].toDouble());
  t('count.render.pulled.walked', c[1].toDouble());
  t('count.render.pulled.rows', c[2].toDouble());
  t('count.render.pulled.roles', c[3].toDouble());
  t('count.render.pulled.bytes', c[4].toDouble());
  t('render.pulledPrepare', c[5] / 1000);
}

// A shot of a menu art's render with --shot-scale=frame takes the frame's
// pixels one to one. Linear sampling would blur them where the viewport
// starts between two pixels.
final _drawQuality = SliceIndex.artRender
    ? ui.FilterQuality.none
    : ui.FilterQuality.low;
