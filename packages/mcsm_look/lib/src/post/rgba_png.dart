import 'dart:io';
import 'dart:typed_data';

/// Decodes an 8-bit RGBA, non-interlaced PNG (what the slicer writes) to
/// its exact bytes. `dart:ui`'s decoder goes through premultiplied alpha,
/// which would zero the area lookup's red where its alpha is 0.
({int width, int height, Uint8List rgba}) readRgbaPng(Uint8List png) {
  final d = ByteData.sublistView(png);
  var p = 8;
  int? width, height;
  final idat = BytesBuilder(copy: false);
  while (p + 8 <= png.length) {
    final len = d.getUint32(p);
    final type = String.fromCharCodes(png, p + 4, p + 8);
    final body = Uint8List.sublistView(png, p + 8, p + 8 + len);
    if (type == 'IHDR') {
      width = d.getUint32(p + 8);
      height = d.getUint32(p + 12);
      if (body[8] != 8 || body[9] != 6 || body[12] != 0) {
        throw FormatException('readRgbaPng: not 8-bit RGBA non-interlaced');
      }
    } else if (type == 'IDAT') {
      idat.add(body);
    } else if (type == 'IEND') {
      break;
    }
    p += 12 + len;
  }
  final w = width!, h = height!;
  final raw = ZLibDecoder().convert(idat.takeBytes());
  final stride = w * 4;
  final out = Uint8List(stride * h);
  for (var y = 0; y < h; y++) {
    final f = raw[y * (stride + 1)];
    final row = y * (stride + 1) + 1;
    for (var x = 0; x < stride; x++) {
      final v = raw[row + x];
      final a = x >= 4 ? out[y * stride + x - 4] : 0;
      final b = y > 0 ? out[(y - 1) * stride + x] : 0;
      final c = x >= 4 && y > 0 ? out[(y - 1) * stride + x - 4] : 0;
      final pred = switch (f) {
        0 => 0,
        1 => a,
        2 => b,
        3 => (a + b) >> 1,
        4 => _paeth(a, b, c),
        _ => throw FormatException('readRgbaPng: filter $f'),
      };
      out[y * stride + x] = (v + pred) & 0xff;
    }
  }
  return (width: w, height: h, rgba: out);
}

int _paeth(int a, int b, int c) {
  final p = a + b - c;
  final pa = (p - a).abs(), pb = (p - b).abs(), pc = (p - c).abs();
  if (pa <= pb && pa <= pc) return a;
  return pb <= pc ? b : c;
}
