import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('ktx2');
    Directory('${dir.path}/textures').createSync();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('a written KTX2 reads back: levels, layers and values', () {
    // A 2-layer array of 4×4 BC1, two levels; each image its own bytes.
    Uint8List image(int level, int layer) =>
        Uint8List(8)..fillRange(0, 8, 16 * level + layer);
    final bytes = encodeKtx2(
      format: Ktx2Format.bc1Srgb,
      width: 4,
      height: 4,
      layers: 2,
      levels: [
        for (var m = 0; m < 2; m++)
          Uint8List.fromList([...image(m, 0), ...image(m, 1)]),
      ],
      values: {'telltale.alphaMode': '2', 'telltale.name': '"a.d3dtx"'},
    );
    File('${dir.path}/textures/a.ktx2').writeAsBytesSync(bytes);

    final info = sliceTextureInfo(dir.path, 'a')!;
    expect(info['rawFormat'], 'dxt1');
    expect(info['layout'], '2dArray');
    expect(info['layers'], 2);
    expect(info['mipCount'], 2);
    expect(info['alphaMode'], 2);
    expect(info['name'], 'a.d3dtx');

    final file = Ktx2.open(dir.path, 'a')!;
    expect(file.image(1, 1), image(1, 1));
    expect(file.image(0, 0), image(0, 0));
  });

  test('levels sit smallest first, each aligned to its block', () {
    final bytes = encodeKtx2(
      format: Ktx2Format.bc3,
      width: 8,
      height: 8,
      levels: [Uint8List(64), Uint8List(16)],
    );
    final d = ByteData.sublistView(bytes);
    final big = d.getUint64(80, Endian.little);
    final small = d.getUint64(80 + 24, Endian.little);
    expect(small, lessThan(big));
    expect(small % 16, 0);
    expect(big % 16, 0);
    // The identifier, and the data format descriptor's own length first.
    expect(bytes.sublist(1, 7), 'KTX 20'.codeUnits);
    final dfd = d.getUint32(48, Endian.little);
    expect(d.getUint32(dfd, Endian.little), d.getUint32(52, Endian.little));
  });
}
