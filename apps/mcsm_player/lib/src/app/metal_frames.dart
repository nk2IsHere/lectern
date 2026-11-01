// Frames in flight on macOS: the player's frames wait for the GPU.
//
// Each Flutter frame is composited into the window by the raster thread
// (Impeller), which writes the frame's vertices and uniforms (text glyph
// quads, image rects, solid fills) into a ring of four arenas (Impeller's
// HostBuffer, kHostBufferArenaSize = 4) and reuses an arena four frames later
// without waiting for the GPU. On iOS the CAMetalLayer's few drawables hold
// the raster thread back; on macOS nothing does: the embedder's present
// (FlutterSurfaceManager presentSurfaces) waits only until a command buffer
// is *scheduled*, and the window's IOSurfaces come from a pool that grows.
// The player puts heavy GPU work on the same queue from the UI thread (the
// 3D scene through flutter_gpu) and, when the GPU fell behind, kept
// producing a frame per display refresh (flutter_scene's pacing re-presents
// the last image), so composites queued up behind the scene work more than
// four deep. A queued composite then read the arena of a later one: glyph
// quads and image rects drawn with other vertices, uniforms and colours.
// That is the 2026-11-01 report: white horizontally streaked triangles (the
// glyph atlas stretched over wrong vertices) fanning from a window corner,
// dotted slivers across the frame, the F3 event text garbled, the F1
// panel's text violet and its graph a white block, for one frame or a run
// of frames under GPU load. Never in the F7 ring or an F12 dump: those copy
// or re-render our own image, before Flutter composites it.
//
// The limiter bounds that queue as the drawables do on iOS. At the start of
// each frame it commits an empty command buffer (a marker) on the engine's
// own Metal queue (FlutterViewController.engine.renderer.commandQueue, the
// queue Impeller and flutter_gpu use) and waits until the marker committed
// two frames before has completed (at most 250 ms: it polls, so a queue
// that stops draining can't hang the main thread). Flutter's layer-tree pipeline holds two
// frames, so when UI frame k starts, frame k − 2 has been rasterized and its
// composite committed: marker k − 2 completes only after composite k − 4,
// whose arena raster frame k reuses. The wait is the GPU backlog beyond that
// (none while the GPU keeps up: the 3D scene's own pacing already lets two
// of its frames be in flight).
//
// Plain dart:ffi on the Objective-C runtime (objc.dart): no engine change,
// the stock engine and every mcsm engine release behave the same.
// `MCSM_GPU_FRAME_GATE=off`: no limiter (to show the race).
import 'dart:ffi';
import 'dart:io';

import 'objc.dart';

final _msgWait = objcLib
    .lookupFunction<
      Void Function(ObjcId, ObjcId),
      void Function(ObjcId, ObjcId)
    >('objc_msgSend');
final _msgStatus = objcLib
    .lookupFunction<
      IntPtr Function(ObjcId, ObjcId),
      int Function(ObjcId, ObjcId)
    >('objc_msgSend');
final _usleep = DynamicLibrary.process()
    .lookupFunction<Int32 Function(Uint32), int Function(int)>('usleep');
final _msgResponds = objcLib
    .lookupFunction<
      Uint8 Function(ObjcId, ObjcId, ObjcId),
      int Function(ObjcId, ObjcId, ObjcId)
    >('objc_msgSend');

class MetalFrameLimiter {
  MetalFrameLimiter._(this._queue);

  /// The limiter, or null where it doesn't apply (not macOS, switched off,
  /// not on the main thread, or no Flutter view controller found yet).
  static MetalFrameLimiter? create() {
    if (!Platform.isMacOS) return null;
    if (Platform.environment['MCSM_GPU_FRAME_GATE'] == 'off') return null;
    if (msgSendBool(objcClass(cString('NSThread')), sel('isMainThread')) == 0) {
      return null;
    }
    final queue = _engineQueue();
    return queue == null ? null : MetalFrameLimiter._(queue);
  }

  final ObjcId _queue;
  final List<ObjcId> _markers = [];

  /// Frames that waited, the time they waited, and waits cut off at
  /// [maxWaitUs] (the run log).
  int waits = 0;
  int waitedUs = 0;
  int timeouts = 0;

  /// The longest a frame waits for the GPU.
  static const maxWaitUs = 250000;

  /// Call at the start of every frame, before it builds anything.
  void beginFrame() {
    final marker = msgSend(_queue, sel('commandBuffer'));
    if (marker == nullptr) return;
    cfRetain(marker);
    _msgWait(marker, sel('commit'));
    _markers.add(marker);
    if (_markers.length <= 2) return;
    final oldest = _markers.removeAt(0);
    // MTLCommandBufferStatusCompleted = 4, Error = 5. A bounded wait, never
    // waitUntilCompleted: should the queue not drain (a window the OS
    // stopped presenting, a stuck command buffer), the frame goes on after
    // [maxWaitUs] rather than hang the main thread.
    if (_msgStatus(oldest, sel('status')) < 4) {
      final sw = Stopwatch()..start();
      while (_msgStatus(oldest, sel('status')) < 4 &&
          sw.elapsedMicroseconds < maxWaitUs) {
        _usleep(200);
      }
      waits++;
      waitedUs += sw.elapsedMicroseconds;
      if (_msgStatus(oldest, sel('status')) < 4) timeouts++;
    }
    cfRelease(oldest);
  }

  /// The run's summary line.
  String get summary =>
      'frames waited for the GPU (macOS frame limiter): $waits, '
      '${(waitedUs / 1000).toStringAsFixed(0)} ms, $timeouts cut off at '
      '${maxWaitUs ~/ 1000} ms';

  static ObjcId? _engineQueue() {
    final app = msgSend(
      objcClass(cString('NSApplication')),
      sel('sharedApplication'),
    );
    final windows = msgSend(app, sel('windows'));
    final n = msgSendCount(windows, sel('count'));
    for (var i = 0; i < n; i++) {
      final w = msgSendIndex(windows, sel('objectAtIndex:'), i);
      final vc = msgSend(w, sel('contentViewController'));
      if (vc == nullptr ||
          _msgResponds(vc, sel('respondsToSelector:'), sel('engine')) == 0) {
        continue;
      }
      final engine = msgSend(vc, sel('engine'));
      if (engine == nullptr ||
          _msgResponds(engine, sel('respondsToSelector:'), sel('renderer')) ==
              0) {
        continue;
      }
      final renderer = msgSend(engine, sel('renderer'));
      if (renderer == nullptr ||
          _msgResponds(
                renderer,
                sel('respondsToSelector:'),
                sel('commandQueue'),
              ) ==
              0) {
        continue;
      }
      final queue = msgSend(renderer, sel('commandQueue'));
      if (queue != nullptr) return queue;
    }
    return null;
  }
}
