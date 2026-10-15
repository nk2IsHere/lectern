import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

/// Builds the minimp3 + stb_vorbis decoder library (src/mcsm_mp3.c, src/mcsm_ogg.c).
void main(List<String> args) async {
  await build(args, (input, output) async {
    await CBuilder.library(
      name: 'mcsm_decode',
      assetName: 'src/decode/native.dart',
      sources: ['src/mcsm_mp3.c', 'src/mcsm_ogg.c', 'src/mcsm_stream.c', 'src/mcsm_jobs.c', 'src/mcsm_pcm_cache.c'],
      includes: ['third_party/minimp3', 'third_party/stb'],
    ).run(input: input, output: output);
  });
}
