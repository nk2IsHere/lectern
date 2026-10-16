import 'package:hooks/hooks.dart';
import 'package:mcsm_cargo/mcsm_cargo.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

/// Builds the minimp3 + stb_vorbis decoder library (src/mcsm_mp3.c,
/// src/mcsm_ogg.c) with the decoded-audio cache and streams, and the native
/// mixer (native/mixer, Rust: docs/memory/decision-native-rust.md).
void main(List<String> args) async {
  await build(args, (input, output) async {
    await CBuilder.library(
      name: 'mcsm_decode',
      assetName: 'src/decode/native.dart',
      sources: ['src/mcsm_mp3.c', 'src/mcsm_ogg.c', 'src/mcsm_stream.c', 'src/mcsm_jobs.c', 'src/mcsm_pcm_cache.c'],
      includes: ['third_party/minimp3', 'third_party/stb'],
    ).run(input: input, output: output);
    await buildCargoLibrary(
      input,
      output,
      crate: 'native/mixer',
      library: 'mcsm_mixer',
      assetName: 'src/mixer/native.dart',
    );
  });
}
