// The review's frames as the window shows them, the 3D view with the
// overlay, the UI's screens and the cursor over it.
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart' show FrameCallback, SchedulerBinding;
import 'package:flutter/widgets.dart';
import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:prismarine_debug/prismarine_debug.dart';

/// A repaint boundary whose picture a review's shot cuts to the game's
/// screen.
class ShotBoundary extends RepaintBoundary {
  const ShotBoundary({super.key, super.child});

  @override
  RenderShotBoundary createRenderObject(BuildContext context) =>
      RenderShotBoundary();
}

class RenderShotBoundary extends RenderRepaintBoundary {
  /// Starts the picture of [bounds] at [ratio] pixels a logical pixel, as
  /// the boundary's layer holds it now. Returns null before the first
  /// paint.
  Future<ui.Image>? shot(Rect bounds, double ratio) => switch (layer) {
    final OffsetLayer l => l.toImage(bounds, pixelRatio: ratio),
    _ => null,
  };
}

/// Puts the shown frames into the review's [history] as the window shows
/// them, cut to the game's screen at the ring's size.
///
/// Flutter rasterizes each picture on its raster thread after the frame.
/// The ring receives the frames in the order of their showing once their
/// pictures are done. A frame shown while [inFlight] pictures wait is not
/// kept.
final class ReviewShots {
  ReviewShots(
    this.history, {
    required this.boundary,
    required this.screen,
    this.log,
  });

  final FrameHistory history;

  /// Returns the boundary of the window's picture, null before it is laid
  /// out.
  final RenderObject? Function() boundary;

  /// Returns the game's screen in a boundary of the given size.
  final Rect Function(Size size) screen;

  final void Function(String)? log;

  static const inFlight = 8;

  /// Whether the pictures reach the ring. False after a picture failed to
  /// reach the GPU, and then the caller keeps the 3D view alone.
  bool works = true;

  /// The frames not kept while [inFlight] pictures waited.
  int dropped = 0;

  final _metas = List<HistoryMeta?>.filled(inFlight, null);
  final _images = List<ui.Image?>.filled(inFlight, null);
  final _done = List<bool>.filled(inFlight, false);
  late final _onImage = [
    for (var i = 0; i < inFlight; i++) (ui.Image image) => _arrived(i, image),
  ];
  late final _onError = [
    for (var i = 0; i < inFlight; i++) (Object e) => _failed(i, e),
  ];
  int _head = 0, _count = 0;
  Completer<void>? _settled;
  bool _closed = false;

  /// The frame that paints now, taken after its layers are composited.
  HistoryMeta? _next;
  late final FrameCallback _afterFrame = _take;

  /// The game frame of the last frame that [keep] received.
  int lastFrame = -1;

  /// The review waits for the picture of a held game, whose camera and look a
  /// developer may have changed since the game's last frame.
  bool wantsHeld = false;
  int _held = 0;

  /// Returns the number of the picture that [wantsHeld] asked for over the
  /// game's [frame]. Each one has its own, as the marks belong to a number.
  int heldFrame(int frame) {
    wantsHeld = false;
    return frame + ++_held;
  }

  /// The game's screen at the window's size when the review opened.
  ui.Image? window;

  /// Takes [window] at [ratio] pixels a logical pixel.
  Future<void> takeWindow(double ratio) async {
    dropWindow();
    final b = boundary();
    if (b is! RenderShotBoundary || !b.hasSize || b.size.isEmpty) return;
    final image = await b.shot(screen(b.size), ratio);
    _closed ? image?.dispose() : window = image;
  }

  void dropWindow() {
    window?.dispose();
    window = null;
  }

  /// Returns [window] as a PNG, with [marks] over it.
  Future<Uint8List?> windowPng([List<Mark> marks = const []]) async {
    final image = window;
    if (image == null) return null;
    final size = Size(image.width.toDouble(), image.height.toDouble());
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec)..drawImage(image, Offset.zero, Paint());
    paintMarks(canvas, size, marks);
    final picture = rec.endRecording();
    final out = await picture.toImage(image.width, image.height);
    picture.dispose();
    final bytes = await out.toByteData(format: ui.ImageByteFormat.png);
    out.dispose();
    return bytes?.buffer.asUint8List();
  }

  /// Keeps the frame that paints now, described by [meta], once the frame's
  /// layers are composited.
  void keep(HistoryMeta meta) {
    lastFrame = meta.frame;
    if (_next == null) {
      // alloc: Flutter's entry for the callback, one a kept frame.
      WidgetsBinding.instance.addPostFrameCallback(_afterFrame);
    }
    _next = meta;
  }

  void _take(Duration _) {
    final meta = _next;
    _next = null;
    if (meta != null && !_closed) _start(meta);
    _checkSettled();
  }

  void _start(HistoryMeta meta) {
    final b = boundary();
    if (b is! RenderShotBoundary || !b.hasSize || b.size.isEmpty) {
      history.painted(null);
      return;
    }
    final vp = screen(b.size);
    if (vp.isEmpty) {
      history.painted(null);
      return;
    }
    if (_count == inFlight) {
      dropped++;
      history.painted(null);
      return;
    }
    final ratio = history.width / vp.width;
    // The image's size is the bounds' rounded up. Cut short by a hundredth
    // of a pixel, the screen gives the ring's size exactly.
    final cut = 0.01 / ratio;
    // alloc: the picture as Flutter rasterizes it, one a kept frame.
    final f = b.shot(
      Rect.fromLTWH(vp.left, vp.top, vp.width - cut, vp.height - cut),
      ratio,
    );
    if (f == null) {
      history.painted(null);
      return;
    }
    final i = (_head + _count) % inFlight;
    _metas[i] = meta;
    _images[i] = null;
    _done[i] = false;
    _count++;
    f.then(_onImage[i], onError: _onError[i]);
  }

  void _failed(int i, Object e) {
    log?.call('review: a frame\'s picture failed: $e');
    _arrived(i, null);
  }

  void _arrived(int i, ui.Image? image) {
    _images[i] = image;
    _done[i] = true;
    if (!_draining) {
      _draining = true;
      // alloc: Flutter's entry for the callback, one a kept frame.
      SchedulerBinding.instance.scheduleFrameCallback(_drainFrame);
    }
  }

  /// The pictures go into the ring at the start of a frame, where their GPU
  /// work does not delay the next frame's start.
  bool _draining = false;
  late final FrameCallback _drainFrame = _drain;

  void _drain(Duration _) {
    _draining = false;
    while (_count > 0 && _done[_head]) {
      final meta = _metas[_head]!;
      final shot = _images[_head];
      _metas[_head] = null;
      _images[_head] = null;
      _done[_head] = false;
      _head = (_head + 1) % inFlight;
      _count--;
      _commit(meta, shot);
    }
    _checkSettled();
  }

  void _checkSettled() {
    if (_count > 0 || _next != null) return;
    _settled?.complete();
    _settled = null;
  }

  void _commit(HistoryMeta meta, ui.Image? image) {
    if (image == null || _closed) {
      image?.dispose();
      if (!_closed) history.painted(null);
      return;
    }
    try {
      if (works && history.painted(meta)) {
        // alloc: the GPU's handle of the picture, one a kept frame.
        final shot = gpu.Texture.fromImage(gpu.gpuContext, image);
        if (history.length < history.capacity) {
          // The ring makes each frame in the format of the first image that
          // it receives there, which can't be the window's extended range
          // format. The opaque picture then covers the black frame whole.
          history
            ..add(_black, meta)
            ..paintedLayer(shot);
        } else {
          history.add(shot, meta);
        }
        // The ring's copy is submitted and keeps the texture it reads. A
        // texture left to its finalizer is let go inside the pause of a
        // young collection, one native release a kept frame.
        shot.prismarineRelease();
      }
    } on Exception catch (e) {
      works = false;
      log?.call(
        'review: the window\'s pictures can\'t reach the GPU ($e). The '
        'review keeps the 3D view without the UI.',
      );
    } finally {
      image.dispose();
    }
  }

  /// One black pixel in a format that the ring's frames can take.
  late final gpu.Texture _black = gpu.gpuContext.createTexture(
    gpu.StorageMode.hostVisible,
    1,
    1,
    enableRenderTargetUsage: false,
  )..overwrite(ByteData.sublistView(Uint8List.fromList(const [0, 0, 0, 255])));

  /// Completes once every picture taken so far is in the ring, or after
  /// [limit].
  Future<void> settled({Duration limit = const Duration(seconds: 1)}) {
    if (_count == 0 && _next == null) return Future.value();
    return (_settled ??= Completer<void>()).future.timeout(
      limit,
      onTimeout: () {},
    );
  }

  /// Drops the pictures still waiting.
  void close() {
    _closed = true;
    dropWindow();
    _next = null;
    _settled?.complete();
    _settled = null;
  }
}
