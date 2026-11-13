import 'dart:typed_data';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

import 'texture_formats_test.dart' show pngPixels;

/// An S2 T3Texture (mVersion 9) with one region per plane, as given.
TextureInfo v9Texture({
  required int width,
  required int height,
  required int format,
  required int layout,
  required List<(int face, Uint8List bytes, int pitch, int slicePitch)> planes,
  int depth = 1,
  int arraySize = 1,
}) {
  final o = MetaObject(
    'T3Texture',
    fields: {
      'mVersion': 9,
      'mSamplerState': MetaObject(
        'T3SamplerStateBlock',
        fields: {'mData': 0x100},
      ),
      'mName': 't.d3dtx',
      'mImportScale': 1.0,
      'mNumMipLevels': 1,
      'mWidth': width,
      'mHeight': height,
      'mDepth': depth,
      'mArraySize': arraySize,
      'mSurfaceFormat': format,
      'mTextureLayout': layout,
      'mSurfaceGamma': 0,
      'mType': 23,
      'mSwizzle': MetaObject(
        'RenderSwizzleParams',
        fields: {for (var i = 0; i < 4; i++) 'mSwizzle[$i]': 3 - i},
      ),
      'mSpecularGlossExponent': 0.0,
      'mHDRLightmapScale': 1.0,
      'mToonGradientCutoff': 0.0,
      'mAlphaMode': 0,
      'mColorMode': 2,
      'mUVOffset': [0.0, 0.0],
      'mUVScale': [1.0, 1.0],
      'mArrayFrameNames': <Object?>[],
    },
    extra: {
      'regions': [
        for (final (face, bytes, pitch, slice) in planes)
          [face, 0, 1, bytes.length, pitch, slice],
      ],
    },
  );
  return TextureInfo.fromObject(
    o,
    Uint8List.fromList([for (final p in planes) ...p.$2]),
  );
}

void main() {
  test('RG8 puts its channels in red and green', () {
    final t = v9Texture(
      width: 2,
      height: 1,
      format: 0x09,
      layout: 0,
      planes: [
        (0, Uint8List.fromList([10, 20, 30, 40]), 4, 4),
      ],
    );
    final c = convertTexture(t);
    expect(pngPixels(c.png, 2, 1), [10, 20, 0, 255, 30, 40, 0, 255]);
    expect(c.sidecar['layout'], '2d');
    expect(c.sidecar['swizzle'], [3, 2, 1, 0]);
    expect(c.sidecar['colorMode'], 2);
    expect(c.sidecar.containsKey('importSpecularPower'), isFalse);
  });

  test('an RGBA16F cube: six faces, clamped previews, exact halves', () {
    // Face k: every texel (k/5, 2.0, −1, 0.5) as halves.
    final half = {
      0.0: 0x0000,
      0.2: 0x3266,
      0.4: 0x3666,
      0.6: 0x38cd,
      0.8: 0x3a66,
      1.0: 0x3c00,
      2.0: 0x4000,
      -1.0: 0xbc00,
      0.5: 0x3800,
    };
    Uint8List face(int k) {
      final b = ByteData(8);
      final r = half[k / 5] ?? half[(k / 5 * 10).round() / 10]!;
      for (final (i, v) in [r, half[2.0]!, half[-1.0]!, half[0.5]!].indexed) {
        b.setUint16(2 * i, v, Endian.little);
      }
      return b.buffer.asUint8List();
    }

    final t = v9Texture(
      width: 1,
      height: 1,
      format: 0x22,
      layout: 1,
      planes: [for (var k = 0; k < 6; k++) (k, face(k), 8, 8)],
    );
    expect(t.layers, 6);
    final c = convertTexture(t);
    expect(c.layers.length, 5);
    expect(pngPixels(c.layers[4].first, 1, 1), [255, 255, 0, 128]);
    expect(c.raw, isNull);
    expect(c.sidecar['rawFormat'], 'rgba16f');
    // KTX2: R16G16B16A16_SFLOAT, six faces, one level of 6 × 8 bytes.
    final k = ByteData.sublistView(c.ktx2!);
    expect(k.getUint32(12, Endian.little), 97);
    expect(k.getUint32(36, Endian.little), 6);
    expect(k.getUint64(80 + 8, Endian.little), 6 * 8);
    // A headless slice's sidecar, without the texels, is the same.
    expect(textureSidecar(t), c.sidecar);
    expect(c.files('t').map((f) => f.$1), [
      't.png',
      for (var k = 1; k < 6; k++) 't.layer$k.png',
      't.ktx2',
    ]);
  });

  test('a volume: depth slices from one region, slicePitch apart', () {
    final bytes = Uint8List.fromList([
      for (var z = 0; z < 3; z++) ...[z, z, z, 255, z, z, z, 255],
    ]);
    final t = v9Texture(
      width: 2,
      height: 1,
      format: 0x0a,
      layout: 2,
      depth: 3,
      planes: [(0, bytes, 8, 8)],
    );
    expect(t.layers, 3);
    for (var z = 0; z < 3; z++) {
      expect(t.mip(0, layer: z), [z, z, z, 255, z, z, z, 255]);
    }
    final c = convertTexture(t);
    expect(c.sidecar['layout'], '3d');
    // KTX2's pixel depth holds the slices.
    expect(ByteData.sublistView(c.ktx2!).getUint32(28, Endian.little), 3);
  });
}
