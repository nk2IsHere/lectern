import 'package:hooks/hooks.dart';
import 'package:prismarine_cargo/prismarine_cargo.dart';

/// Builds the package's native library (native/mixer, Rust): the native mixer,
/// linked with native/out, which holds the minimp3 + stb_vorbis decoders
/// (vendored C its build.rs compiles), the decoded-audio cache, background
/// decodes and streams, the output device and the push ring. Both binding files
/// (src/native.dart, src/mixer/native.dart) resolve against it.
void main(List<String> args) async {
  await build(args, (input, output) async {
    await buildCargoLibrary(
      input,
      output,
      crate: 'native/mixer',
      library: 'mcsm_mixer',
      assetName: 'src/mixer/native.dart',
      extraSources: ['native/out', 'third_party/minimp3', 'third_party/stb'],
    );
  });
}
