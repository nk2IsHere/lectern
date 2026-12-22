// Pictures of textures for the UI's widgets: a converted texture's KTX2 file
// or a mod's own PNG art, as overlayTextureFile finds them.
import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:mcsm_look/mcsm_look.dart'
    show Ktx2, ktx2Rgba8, originalHeight, originalWidth;
import 'package:mcsm_paths/mcsm_paths.dart';

/// Decodes the texture picture [f] into an image: level 0 of the first
/// layer of a KTX2 file, or a PNG. A texture pack's file gives an image of
/// the size of the texture that it replaces, for which the widgets lay out
/// its pieces. Completes with null when the file does not decode.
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
      targetWidth: px.shown?.$1,
      targetHeight: px.shown?.$2,
    );
    return await done.future;
  } on Exception {
    return null;
  } on ArgumentError {
    return null;
  }
}

const _inline = 256 << 10;

/// The texels of a picture and the size to scale it to, or null to keep its
/// own.
typedef PicturePixels = ({
  int width,
  int height,
  Uint8List rgba,
  (int, int)? shown,
});

/// The RGBA8 texels of level 0 of the KTX2 file [bytes] with each colour
/// multiplied by its alpha and rounded as Flutter's PNG decoder rounds it,
/// which `decodeImageFromPixels` takes as premultiplied. A texture pack's
/// file gives its smallest level that is no smaller than the texture that
/// it replaces.
PicturePixels premultipliedKtx2(Uint8List bytes) {
  final info = Ktx2.fromBytes(bytes).info;
  final w = info['width'] as int, h = info['height'] as int;
  final toW = info[originalWidth] as int? ?? w;
  final toH = info[originalHeight] as int? ?? h;
  final levels = info['mipCount'] as int;
  var level = 0;
  while (level + 1 < levels &&
      w >> (level + 1) >= toW &&
      h >> (level + 1) >= toH) {
    level++;
  }
  final t = ktx2Rgba8(bytes, level: level);
  final px = Uint8List.fromList(t.rgba);
  premultiply(px);
  return (
    width: t.width,
    height: t.height,
    rgba: px,
    shown: t.width == toW && t.height == toH ? null : (toW, toH),
  );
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
