import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_look/mcsm_look.dart' show originalHeight, originalWidth;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_assets/prismarine_assets.dart';

void main() {
  testWidgets('a KTX2 texture decodes to the pixels of the same texels as a '
      'PNG, for every colour and alpha', (tester) async {
    // Each texel's colour is its column and its alpha its row.
    const size = 256;
    final rgba = Uint8List(size * size * 4);
    for (var a = 0; a < size; a++) {
      for (var c = 0; c < size; c++) {
        final i = (a * size + c) * 4;
        rgba
          ..[i] = c
          ..[i + 1] = 255 - c
          ..[i + 2] = (c * 7) & 255
          ..[i + 3] = a;
      }
    }
    final dir = Directory.systemTemp.createTempSync('texture_image');
    addTearDown(() => dir.deleteSync(recursive: true));
    final png = File('${dir.path}/t.png')
      ..writeAsBytesSync(encodePng(size, size, rgba, level: 1));
    final ktx2 = File('${dir.path}/t.ktx2')
      ..writeAsBytesSync(
        encodeKtx2(
          format: Ktx2Format.rgba8,
          width: size,
          height: size,
          levels: [rgba],
        ),
      );
    final pixels = await tester.runAsync(() async {
      final out = <Uint8List>[];
      for (final f in [png, ktx2]) {
        final image = (await decodeTextureImage(GameFile.file(f.path)))!;
        final b = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        out.add(b!.buffer.asUint8List());
        image.dispose();
      }
      return out;
    });
    expect(pixels![1], pixels[0]);
  });

  testWidgets("a texture pack's file keeps the size of the texture that it "
      'replaces', (tester) async {
    final dir = Directory.systemTemp.createTempSync('texture_image');
    addTearDown(() => dir.deleteSync(recursive: true));
    // Each level has its own colour.
    Uint8List level(int size, int value) => Uint8List.fromList([
      for (var i = 0; i < size * size; i++) ...[value, value, value, 255],
    ]);
    Future<(int, int, int)> decode(int shown) async {
      final f = File('${dir.path}/$shown.ktx2')
        ..writeAsBytesSync(
          encodeKtx2(
            format: Ktx2Format.rgba8,
            width: 16,
            height: 16,
            levels: [level(16, 10), level(8, 20), level(4, 30)],
            values: {
              'telltale.$originalWidth': '$shown',
              'telltale.$originalHeight': '$shown',
            },
          ),
        );
      final image = (await decodeTextureImage(GameFile.file(f.path)))!;
      final b = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final out = (image.width, image.height, b!.getUint8(0));
      image.dispose();
      return out;
    }

    await tester.runAsync(() async {
      expect(await decode(8), (8, 8, 20));
      // The next larger level, scaled down.
      expect(await decode(6), (6, 6, 20));
      expect(await decode(16), (16, 16, 10));
    });
  });
}
