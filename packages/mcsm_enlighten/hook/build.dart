import 'package:hooks/hooks.dart';
import 'package:mcsm_cargo/mcsm_cargo.dart';

/// Builds the Enlighten library (native/, Rust: docs/memory/decision-native-
/// rust.md): the .enl loader, input lighting, solve and bounce.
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
