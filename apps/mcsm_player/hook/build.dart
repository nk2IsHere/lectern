import 'dart:io';

import 'package:hooks/hooks.dart';
import 'package:prismarine_cook/prismarine_cook.dart';

import 'unread_blocks.dart';

// Cooks prismarine.yaml's shader entries (our own programs) before the
// assets are bundled, then fails on a cooked Vulkan form that declares a
// uniform block it does not read.
void main(List<String> args) async {
  await build(args, (input, output) async {
    await cookHook(input, output);
    final root = Directory.fromUri(input.packageRoot);
    for (final entry in const [
      'effects_generated',
      'shaders_generated',
      'vibrant_generated',
    ]) {
      final dir = Directory('${root.path}/$entry/bundle/vulkan');
      if (!dir.existsSync()) continue;
      final unread = unreadUniformBlocks(dir);
      if (unread.isNotEmpty) {
        throw StateError(
          '$entry: ${unread.length} Vulkan forms declare a uniform block '
          'that they do not read, which crashes a draw on NVIDIA; put each '
          'include behind the features that read it: ${unread.join(', ')}',
        );
      }
    }
  });
}
