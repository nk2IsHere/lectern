// The `mem` lines of MCSM_FRAME_LOG, once a second. Each holds the
// process's RSS, the Flutter GPU textures and buffers, the Dart old space,
// the image cache, the live images and pictures of dart:ui, the frame
// callbacks waiting, one per running ticker, the focus nodes and the
// elements of the widget tree. A run that opens and closes the menus' pages many times
// shows which of them grow.
import 'dart:async';
import 'dart:developer' show Timeline;
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_gpu/gpu.dart'
    show GpuMemory, prismarineHeap, prismarineOldSpaceSupported;

/// Counts the live images and pictures of dart:ui, those made less those
/// disposed or collected.
final class _Live {
  int images = 0, pictures = 0, collected = 0;

  // The finalizers stay reachable from the hooks that use them.
  void start() {
    final images = Finalizer<int>((_) {
      this.images--;
      collected++;
    });
    final pictures = Finalizer<int>((_) {
      this.pictures--;
      collected++;
    });
    ui.Image.onCreate = (i) {
      this.images++;
      images.attach(i, 0, detach: i);
    };
    ui.Image.onDispose = (i) {
      this.images--;
      images.detach(i);
    };
    ui.Picture.onCreate = (p) {
      this.pictures++;
      pictures.attach(p, 0, detach: p);
    };
    ui.Picture.onDispose = (p) {
      this.pictures--;
      pictures.detach(p);
    };
  }
}

/// Starts the `mem` lines into [out].
// alloc-cold: a diagnostic run's log only
void startResourceLog(RandomAccessFile out) {
  final live = _Live()..start();
  Timer.periodic(const Duration(seconds: 1), (_) {
    final cache = PaintingBinding.instance.imageCache;
    var elements = 0;
    void count(Element e) {
      elements++;
      e.visitChildren(count);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(count);
    final focus = FocusManager.instance.rootScope.descendants.length;
    final old = prismarineOldSpaceSupported
        ? '${prismarineHeap(0) >> 20} ${prismarineHeap(1) >> 20}'
        : 'NA NA';
    out.writeStringSync(
      'mem ${Timeline.now} rss ${ProcessInfo.currentRss >> 20} '
      'gpu ${GpuMemory.totalBytes >> 20} old $old '
      'cache ${cache.currentSize} ${cache.currentSizeBytes >> 20} '
      'cacheLive ${cache.liveImageCount} cachePending ${cache.pendingImageCount} '
      'images ${live.images} pictures ${live.pictures} '
      'collected ${live.collected} '
      'callbacks ${SchedulerBinding.instance.transientCallbackCount} '
      'focus $focus elements $elements\n',
    );
  });
}
