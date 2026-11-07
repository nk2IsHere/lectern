// Rewrites row macros in the hand-written effects to the members of buffers.glsl,
// in place. Run from a tree with a resolved workspace:
//   dart --packages=<tree>/.dart_tool/package_config.json name_rows.dart <effects dir>
import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';

void main(List<String> args) {
  final dir = Directory(args[0]);
  final buffers = EffectBuffers.parse(
    File('${dir.path}/buffers.glsl').readAsStringSync(),
  );
  for (final f in dir.listSync(recursive: true).whereType<File>()) {
    if (!f.path.endsWith('.glsl') || f.path.endsWith('buffers.glsl')) continue;
    final text = f.readAsStringSync();
    final named = buffers.named(text);
    if (named != text) f.writeAsStringSync(named);
  }
}
