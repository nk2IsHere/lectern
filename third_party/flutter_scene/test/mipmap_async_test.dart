import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_scene/src/texture/mipmap.dart';
import 'package:flutter_scene/src/texture/mipmap_async.dart';
import 'package:flutter_test/flutter_test.dart';

// P7: the worker isolates build the same chain as the synchronous builder.
void main() {
  test(
    'generateMipChainAsync matches generateMipChain, many at once',
    () async {
      final rnd = Random(7);
      final jobs = [
        for (final (w, h) in [(64, 32), (5, 3), (1, 1), (128, 128), (17, 40)])
          for (final c in TextureContent.values)
            (
              Uint8List.fromList([
                for (var i = 0; i < w * h * 4; i++) rnd.nextInt(256),
              ]),
              w,
              h,
              c,
            ),
      ];
      final got = await Future.wait([
        for (final (p, w, h, c) in jobs) generateMipChainAsync(p, w, h, c),
      ]);
      for (final (i, (p, w, h, c)) in jobs.indexed) {
        final want = generateMipChain(p, w, h, c);
        expect(got[i].length, want.length);
        for (final (l, m) in want.indexed) {
          expect((got[i][l].width, got[i][l].height), (m.width, m.height));
          expect(got[i][l].pixels, m.pixels);
        }
      }
    },
  );
}
