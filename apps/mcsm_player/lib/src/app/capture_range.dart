// The file of a captured frame whose values go beyond white, which a PNG
// cannot hold.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:mcsm_look/mcsm_look.dart'
    show halfExr, rangeAbove, readExtended, srgbDecode;

/// Writes the frame's presentation copy [frame] as an OpenEXR file of linear
/// light beside its PNG file [path]. Logs the share of its pixels above white
/// and its largest value with the [peak] that its last pass had.
Future<void> writeCapturedRange(
  ui.Image frame,
  String path, {
  required double peak,
}) async {
  final data = await frame.toByteData(format: ui.ImageByteFormat.rawUnmodified);
  if (data == null) return;
  final rgba = readExtended(data, frame.width * frame.height);
  // The copy holds extended sRGB. The file holds linear light.
  for (var i = 0; i < rgba.length; i++) {
    if (i % 4 != 3) rgba[i] = srgbDecode(rgba[i]);
  }
  final exr = path.replaceFirst(RegExp(r'\.png$'), '.exr');
  File(exr).writeAsBytesSync(halfExr(rgba, frame.width, frame.height));
  final range = rangeAbove(rgba);
  debugPrint(
    'hdr: $exr at peak $peak, ${(range.share * 100).toStringAsFixed(2)} % '
    'of pixels above paper white, largest ${range.largest.toStringAsFixed(3)}',
  );
}
