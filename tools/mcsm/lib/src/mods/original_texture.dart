import 'dart:convert';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_assets/prismarine_assets.dart';

/// A texture of the game that a file of a mod replaces, as its KTX2 file in
/// an overlay describes it.
final class OriginalTexture {
  OriginalTexture._(
    this.stem,
    this.width,
    this.height,
    this.srgb,
    this.mips,
    this.values,
    this.refusal,
  );

  /// The description of the texture [stem] in the file [f] of an overlay.
  /// Only the file's head is read.
  factory OriginalTexture.read(String stem, GameFile f) {
    final info = textureFileInfo(f);
    final format = _formatOf(f);
    return OriginalTexture._(
      stem,
      info['width']! as int,
      info['height']! as int,
      format?.srgb ?? false,
      (info['mipCount']! as int) > 1,
      {
        for (final MapEntry(:key, :value) in info.entries)
          if (!Ktx2.headerKeys.contains(key))
            'telltale.$key': jsonEncode(value),
      },
      info['layout'] != '2d'
          ? 'The texture of the game is not a flat picture.'
          : format == Ktx2Format.rgba16f || format == Ktx2Format.r32ui
          ? 'The texture of the game holds numbers and not a picture.'
          : null,
    );
  }

  final String stem;
  final int width, height;

  /// Whether the GPU reads the texture's colours as sRGB.
  final bool srgb;

  /// Whether the texture has levels below its first.
  final bool mips;

  /// The key-value data of the file for a file that replaces it.
  final Map<String, String> values;

  /// The reason that a picture cannot replace the texture, or null.
  final String? refusal;

  /// A text that two textures share when one prepared file can replace both.
  late final key = jsonEncode([width, height, srgb, mips, refusal, values]);

  static Ktx2Format? _formatOf(GameFile f) {
    final vk = ByteData.sublistView(f.range(12, 4)).getUint32(0, Endian.little);
    return Ktx2Format.values.where((k) => k.vk == vk).firstOrNull;
  }
}
