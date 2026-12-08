// Pictures of textures for the UI's widgets: a converted texture's KTX2 file
// or a mod's own PNG art, as overlayTextureFile finds them.
import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:mcsm_look/mcsm_look.dart' show ktx2Rgba8;
import 'package:mcsm_paths/mcsm_paths.dart';

/// Decodes the texture picture [f] into an image: level 0 of the first
/// layer of a KTX2 file, or a PNG. Completes with null when it does not
/// decode.
Future<ui.Image?> decodeTextureImage(GameFile f) async {
  try {
    final bytes = await f.bytesAsync();
    if (!isKtx2Texture(f)) return await _decodePng(bytes);
    // A large picture decodes off the UI isolate, as the PNG decoder does.
    final px = bytes.length > _inline
        ? await Isolate.run(() => premultipliedKtx2(bytes))
        : premultipliedKtx2(bytes);
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      px.rgba,
      px.width,
      px.height,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return await done.future;
  } on Exception {
    return null;
  } on ArgumentError {
    return null;
  }
}

const _inline = 256 << 10;

/// The RGBA8 texels of level 0 of the KTX2 file [bytes] with each colour
/// multiplied by its alpha and rounded as Flutter's PNG decoder rounds it,
/// which `decodeImageFromPixels` takes as premultiplied.
({int width, int height, Uint8List rgba}) premultipliedKtx2(Uint8List bytes) {
  final t = ktx2Rgba8(bytes);
  final px = Uint8List.fromList(t.rgba);
  premultiply(px);
  return (width: t.width, height: t.height, rgba: px);
}

/// Multiplies each colour of the RGBA8 texels [px] by its alpha in place,
/// `(c · a + 127) / 255` rounded down.
void premultiply(Uint8List px) {
  for (var i = 0; i < px.length; i += 4) {
    final a = px[i + 3];
    if (a == 255) continue;
    px[i] = (px[i] * a + 127) ~/ 255;
    px[i + 1] = (px[i + 1] * a + 127) ~/ 255;
    px[i + 2] = (px[i + 2] * a + 127) ~/ 255;
  }
}

Future<ui.Image?> _decodePng(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  codec.dispose();
  return frame.image;
}
