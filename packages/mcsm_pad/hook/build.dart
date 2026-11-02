import 'package:hooks/hooks.dart';
import 'package:mcsm_cargo/mcsm_cargo.dart';

/// Builds the pad library (native/, Rust through mcsm_cargo): SDL3's gamepads,
/// read once a frame through `mcsm_pad_read`.
void main(List<String> args) async {
  await build(args, (input, output) async {
    await buildCargoLibrary(
      input,
      output,
      crate: 'native',
      library: 'mcsm_pad',
      assetName: 'src/native.dart',
    );
  });
}
