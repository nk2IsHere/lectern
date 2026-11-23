import 'package:hooks/hooks.dart';
import 'package:prismarine_cargo/prismarine_cargo.dart';

/// Builds the Enlighten library (native/, a Rust crate): the .enl loader,
/// input lighting, solve, bounce and probes.
void main(List<String> args) async {
  await build(args, (input, output) async {
    await buildCargoLibrary(
      input,
      output,
      crate: 'native',
      library: 'mcsm_enlighten',
      assetName: 'src/native.dart',
    );
  });
}
