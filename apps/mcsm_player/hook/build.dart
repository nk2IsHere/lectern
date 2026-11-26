import 'package:hooks/hooks.dart';
import 'package:prismarine_cook/prismarine_cook.dart';

// Cooks prismarine.yaml's shader entries (our own programs) before the
// assets are bundled.
void main(List<String> args) async {
  await build(args, cookHook);
}
