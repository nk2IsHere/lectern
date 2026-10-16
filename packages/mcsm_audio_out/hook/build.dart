import 'package:hooks/hooks.dart';
import 'package:mcsm_cargo/mcsm_cargo.dart';

/// Builds the package's native library (native/mixer, Rust:
/// docs/memory/decision-native-rust.md): the minimp3 + stb_vorbis decoders
/// (vendored C its build.rs compiles), the decoded-audio cache, background
/// decodes and streams, and the native mixer. Both binding files
/// (src/decode/native.dart, src/mixer/native.dart) resolve against it.
void main(List<String> args) async {
  await build(args, (input, output) async {
    await buildCargoLibrary(
      input,
      output,
      crate: 'native/mixer',
      library: 'mcsm_mixer',
      assetName: 'src/mixer/native.dart',
      extraSources: ['third_party/minimp3', 'third_party/stb'],
    );
  });
}
