import 'dart:typed_data';
import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';
import 'support/meta_fixtures.dart';

/// The RGBA8 texels of [t]'s base level.
Uint8List basePixels(TextureInfo t) =>
    decodeTextureLevel(t, t.topMip(), t.width, t.height);

void main() {
  // The exe uploads every shipped level and samples a point texture's with
  // D3DTEXF_POINT mips (Wine apitrace, fx_mcFlameTorch: 4 levels); the
  // KTX2 file keeps them.
  test('mips: the shipped levels below the base, in the KTX2 file', () {
    final t = TextureInfo.fromMeta(
      textureFile(
        width: 2,
        height: 2,
        format: 0x00,
        // BGRA: blue, green, red, white; the 1×1 level isn't their mean.
        pixels: Uint8List.fromList([
          255, 0, 0, 255, 0, 255, 0, 255, //
          0, 0, 255, 255, 255, 255, 255, 255,
        ]),
        mips: [
          Uint8List.fromList([10, 20, 30, 40]),
        ],
      ),
    );
    final k = readKtx2(textureKtx2File(t));
    expect(k.levels, hasLength(2));
    expect(k.levels[1], [10, 20, 30, 40]);
    expect(shippedMipFiles(t), 1);
    expect(textureSidecar(t, mipFiles: 1)['mipFiles'], 1);
    expect(textureSidecar(t).containsKey('mipFiles'), isFalse);
  });
  // D3D9 samples D3DFMT_A8 as (0, 0, 0, a): ui_dialog_mouse (the PC choice
  // buttons, dark gray at half alpha in the game) and
  // tile_trackMinecartBlack are A8.
  test('A8 (0x10): black with alpha (D3D9 sampling)', () {
    final t = TextureInfo.fromMeta(
      textureFile(
        width: 2,
        height: 1,
        format: 0x10,
        pixels: Uint8List.fromList([0, 200]),
      ),
    );
    expect(basePixels(t), [0, 0, 0, 0, 0, 0, 0, 200]);
  });
  test('A4R4G4B4 (0x04, font pages): nibbles × 17, alpha the top', () {
    final t = TextureInfo.fromMeta(
      textureFile(
        width: 2,
        height: 1,
        format: 0x04,
        // 0x0fff transparent white; 0xf31c: a=15 r=3 g=1 b=12 (LE words).
        pixels: Uint8List.fromList([0xff, 0x0f, 0x1c, 0xf3]),
      ),
    );
    expect(basePixels(t), [
      255, 255, 255, 0, //
      51, 17, 204, 255,
    ]);
  });
  test('L8 (0x11): grey, opaque', () {
    final t = TextureInfo.fromMeta(
      textureFile(
        width: 2,
        height: 1,
        format: 0x11,
        pixels: Uint8List.fromList([10, 250]),
      ),
    );
    expect(basePixels(t), [10, 10, 10, 255, 250, 250, 250, 255]);
  });
  test('uncompressed rows honour the region pitch (padding dropped)', () {
    // 3x2 L8 with rows padded to 4 bytes: [1,2,3,pad, 4,5,6,pad]
    final t = TextureInfo.fromMeta(
      textureFile(
        width: 3,
        height: 2,
        format: 0x11,
        pixels: Uint8List.fromList([1, 2, 3, 99, 4, 5, 6, 99]),
      ),
    );
    final px = basePixels(t);
    expect([for (var i = 0; i < px.length; i += 4) px[i]], [1, 2, 3, 4, 5, 6]);
  });

  // The cook's arrays read S1's KTX2 (the spec of S1's cook, "Textures"):
  // the shipped blocks of every level.
  test('S1 KTX2: DXT1 (0x40) as BC1 with its shipped levels', () {
    final base = Uint8List.fromList(List.generate(8, (i) => i + 1));
    final mip = Uint8List.fromList(List.generate(8, (i) => 100 + i));
    final t = TextureInfo.fromMeta(
      textureFile(width: 4, height: 4, format: 0x40, pixels: base, mips: [mip]),
    );
    final k = readKtx2(textureKtx2File(t));
    expect(k.format.name, startsWith('bc1'));
    expect([k.width, k.height], [4, 4]);
    expect(k.levels.map((l) => l.toList()), [base.toList(), mip.toList()]);
  });
}
