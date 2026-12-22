import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:mcsm_look/mcsm_look.dart' show originalHeight, originalWidth;
import 'package:mcsm_setup/mcsm_setup.dart' show playerModMaxTexture;
import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:prismarine_bc7/prismarine_bc7.dart';

import 'original_texture.dart';

/// The reason that a mod's file cannot replace a texture, in plain words.
final class PictureRefused implements Exception {
  const PictureRefused(this.reason);
  final String reason;
  @override
  String toString() => reason;
}

/// A picture of a mod, its levels in the form that the GPU reads.
final class PackPicture {
  PackPicture._(this.width, this.height, this._levels);

  /// Reads the PNG or KTX2 file [path]. The levels of a PNG are encoded on
  /// [threads] threads.
  factory PackPicture.read(String path, {int threads = 1}) {
    final bytes = File(path).readAsBytesSync();
    return path.toLowerCase().endsWith('.ktx2')
        ? _ktx2(bytes)
        : _png(bytes, threads);
  }

  final int width, height;
  final (Ktx2Format, List<Uint8List>) Function(OriginalTexture t) _levels;

  /// The KTX2 file that replaces [t]. It has the description of [t], also
  /// its size, which the game's layouts are made for.
  Uint8List replacing(OriginalTexture t) {
    if (t.refusal case final r?) throw PictureRefused(r);
    // The other side may be off by a pixel after rounding.
    if ((width * t.height / t.width - height).abs() > 1 &&
        (height * t.width / t.height - width).abs() > 1) {
      throw PictureRefused(
        'It is ${width}x$height. The texture of the game is '
        '${t.width}x${t.height}, which has other proportions.',
      );
    }
    final (format, levels) = _levels(t);
    return encodeKtx2(
      format: format,
      width: width,
      height: height,
      levels: levels,
      values: {
        ...t.values,
        'telltale.$originalWidth': '${t.width}',
        'telltale.$originalHeight': '${t.height}',
      },
      writer: 'mcsm mods prepare',
    );
  }

  static void _checkSize(int width, int height) {
    if (width < 1 || height < 1 || max(width, height) > playerModMaxTexture) {
      throw PictureRefused(
        'It is ${width}x$height. The largest size is '
        '${playerModMaxTexture}x$playerModMaxTexture.',
      );
    }
  }

  static PackPicture _png(Uint8List bytes, int threads) {
    final decoder = img.PngDecoder();
    final img.Image picture;
    try {
      final info = decoder.startDecode(bytes);
      if (info == null) throw const PictureRefused('It is not a PNG picture.');
      _checkSize(info.width, info.height);
      picture = decoder.decodeFrame(0)!;
    } on PictureRefused {
      rethrow;
    } catch (_) {
      throw const PictureRefused('The picture is damaged.');
    }
    final w = picture.width, h = picture.height;
    final rgba = _rgba(picture);
    final made = <(bool, bool), List<Uint8List>>{};
    // BC7 needs whole blocks at the first level. A picture of another size
    // stays uncompressed.
    final blocks = w % 4 == 0 && h % 4 == 0;
    return PackPicture._(w, h, (t) {
      final levels = made[(t.srgb, t.mips)] ??= () {
        final all = t.mips
            ? mipChainRgba8(
                rgba,
                w,
                h,
                t.srgb ? TextureUse.color : TextureUse.data,
              ).$3
            : [rgba];
        if (!blocks) return all;
        return [
          for (var l = 0; l < all.length; l++)
            encodeBc7(all[l], max(1, w >> l), max(1, h >> l), threads: threads),
        ];
      }();
      return (
        switch ((blocks, t.srgb)) {
          (true, true) => Ktx2Format.bc7Srgb,
          (true, false) => Ktx2Format.bc7,
          (false, true) => Ktx2Format.rgba8Srgb,
          (false, false) => Ktx2Format.rgba8,
        },
        levels,
      );
    });
  }

  /// The RGBA pixels of a decoded PNG, one byte a channel.
  static Uint8List _rgba(img.Image p) =>
      // The library's conversion of four channels to four drops the alpha.
      (p.format == img.Format.uint8 && p.numChannels == 4 && !p.hasPalette
              ? p
              : p.convert(format: img.Format.uint8, numChannels: 4, alpha: 255))
          .getBytes(order: img.ChannelOrder.rgba);

  /// The formats of an author's KTX2 file, each with its UNORM and its sRGB
  /// form. The texels are taken as they are, and the form follows the
  /// texture of the game.
  static const _taken = {
    Ktx2Format.rgba8: (Ktx2Format.rgba8, Ktx2Format.rgba8Srgb),
    Ktx2Format.bgra8: (Ktx2Format.bgra8, Ktx2Format.bgra8Srgb),
    Ktx2Format.bc1: (Ktx2Format.bc1, Ktx2Format.bc1Srgb),
    Ktx2Format.bc3: (Ktx2Format.bc3, Ktx2Format.bc3Srgb),
    Ktx2Format.bc7: (Ktx2Format.bc7, Ktx2Format.bc7Srgb),
  };

  static PackPicture _ktx2(Uint8List bytes) {
    final Ktx2Image k;
    try {
      k = readKtx2(bytes);
    } on FormatException {
      throw const PictureRefused(
        'Lectern reads KTX2 files in RGBA8, BC1, BC3 and BC7 without '
        'supercompression.',
      );
    } on RangeError {
      throw const PictureRefused('The file is damaged.');
    }
    final forms = _taken.values
        .where((f) => f.$1 == k.format || f.$2 == k.format)
        .firstOrNull;
    if (forms == null) {
      throw const PictureRefused(
        'Lectern reads KTX2 files in RGBA8, BC1, BC3 and BC7.',
      );
    }
    _checkSize(k.width, k.height);
    if (k.layers > 1 ||
        k.faces != 1 ||
        ByteData.sublistView(bytes).getUint32(28, Endian.little) > 1) {
      throw const PictureRefused('The file is not a flat picture.');
    }
    final unit = k.format.block ? 4 : 1;
    if (k.width % unit != 0 || k.height % unit != 0) {
      throw const PictureRefused(
        'The sides of a compressed picture must be multiples of 4.',
      );
    }
    for (final (l, level) in k.levels.indexed) {
      final w = max(1, k.width >> l), h = max(1, k.height >> l);
      final units = ((w + unit - 1) ~/ unit) * ((h + unit - 1) ~/ unit);
      if (level.length != units * k.format.blockBytes) {
        throw const PictureRefused('The file is damaged.');
      }
    }
    return PackPicture._(
      k.width,
      k.height,
      (t) => (t.srgb ? forms.$2 : forms.$1, k.levels),
    );
  }
}
