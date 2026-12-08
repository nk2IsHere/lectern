// The pictures of the menu that an unattended run with `--menu-press` takes.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/widgets.dart';

/// Takes the picture of the boundary of [key] at [pixelRatio] as [out] and
/// logs its path to [log]. Returns once the picture is taken, while its
/// file is written after.
// alloc-cold: an unattended check's few pictures of the menu.
Future<void> takeMenuShot(
  GlobalKey key,
  double pixelRatio,
  File out,
  void Function(String) log,
) async {
  final boundary =
      key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null) return;
  final image = await boundary.toImage(pixelRatio: pixelRatio);
  unawaited(_write(image, out, log));
}

// alloc-cold: an unattended check's few pictures of the menu.
Future<void> _write(ui.Image image, File out, void Function(String) log) async {
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  if (bytes == null) return;
  await out.parent.create(recursive: true);
  await out.writeAsBytes(bytes.buffer.asUint8List());
  log('menu shot: ${out.path}');
}
