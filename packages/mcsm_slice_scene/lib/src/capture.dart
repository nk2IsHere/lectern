import 'dart:ui' as ui;

import 'package:flutter_scene/scene.dart';

/// Renders [frames] frames offscreen (`Scene.render` into a [ui.PictureRecorder];
/// no window pixels are read, so no Screen Recording permission) and returns the
/// last. Frames in between let on-demand shaders and textures settle.
Future<ui.Image> renderOffscreen(
  Scene scene,
  Camera camera,
  int width,
  int height,
  int frames, {
  void Function()? beforeRender,
  void Function(ui.Canvas canvas, ui.Rect viewport)? afterRender,
  ui.Rect? viewport,
}) async {
  final full = ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
  // [viewport]: the scene and overlay inside it, black bars around.
  final rect = viewport ?? full;
  ui.Image? image;
  for (var i = 0; i < frames; i++) {
    image?.dispose();
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder, full);
    if (viewport != null) {
      canvas.drawRect(full, ui.Paint()..color = const ui.Color(0xFF000000));
    }
    scene.update(1 / 30);
    // After the tick, before the render (the look's shadow maps).
    beforeRender?.call();
    scene.render(camera, canvas, viewport: rect, pixelRatio: 1.0);
    // Over the scene (the UI overlay).
    afterRender?.call(canvas, rect);
    final picture = recorder.endRecording();
    image = await picture.toImage(width, height);
    picture.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 16));
  }
  return image!;
}
