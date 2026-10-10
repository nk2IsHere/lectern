import 'dart:io';

import 'package:mcsm_slice_scene/mcsm_slice_scene.dart' show joinPath;

class UsageError implements Exception {
  UsageError(this.message);
  final String message;
  @override
  String toString() => '$message\n$usage';
}

const usage =
    'usage: render_proof --slice=<slice dir> --scene=<name> --camera=<camera agent> '
    '--out=<png> [--pose=<agent>:<clip.glb relative to slice>:<seconds>]... '
    '[--size=WxH] [--frames=N] [--no-nearest]';

class PoseSpec {
  PoseSpec(this.agent, this.clip, this.clipPath, this.seconds);
  final String agent;

  /// The clip as given, relative to the slice (the manifest's output path).
  final String clip;

  /// The clip's absolute path.
  final String clipPath;
  final double seconds;
}

class RenderArgs {
  RenderArgs._(
    this.slice,
    this.scene,
    this.camera,
    this.out,
    this.poses,
    this.width,
    this.height,
    this.frames,
    this.nearest,
  );
  final String slice, scene, camera, out;
  final List<PoseSpec> poses;
  final int width, height, frames;
  final bool nearest;

  String get scenePath => joinPath(slice, 'scenes/$scene.fscene');

  static RenderArgs parse(List<String> args) {
    final single = <String, String>{};
    final poses = <PoseSpec>[];
    var nearest = true;
    for (final a in args) {
      if (a == '--no-nearest') {
        nearest = false;
        continue;
      }
      final eq = a.indexOf('=');
      if (!a.startsWith('--') || eq < 0) throw UsageError('bad argument "$a"');
      final key = a.substring(2, eq), value = a.substring(eq + 1);
      switch (key) {
        case 'pose':
          final parts = value.split(':');
          final seconds = parts.length == 3 ? double.tryParse(parts[2]) : null;
          if (seconds == null ||
              !seconds.isFinite ||
              seconds < 0 ||
              parts[0].isEmpty ||
              parts[1].isEmpty) {
            throw UsageError(
              'bad --pose "$value" (want agent:clip.glb:seconds, seconds >= 0)',
            );
          }
          if (poses.any((p) => p.agent == parts[0])) {
            // A node's player would blend the two clips at half weight each.
            throw UsageError(
              'one --pose per agent ("${parts[0]}" given twice)',
            );
          }
          poses.add(PoseSpec(parts[0], parts[1], parts[1], seconds));
        case 'slice' || 'scene' || 'camera' || 'out' || 'size' || 'frames':
          if (value.isEmpty) throw UsageError('empty --$key');
          single[key] = value;
        default:
          throw UsageError('unknown flag --$key');
      }
    }
    String need(String k) => single[k] ?? (throw UsageError('missing --$k'));
    final given = need('slice');
    final slice = given.startsWith('/')
        ? given
        : joinPath(Directory.current.path, given);
    final size = (single['size'] ?? '1920x1080')
        .split('x')
        .map(int.tryParse)
        .toList();
    if (size.length != 2 || size.any((v) => v == null || v <= 0)) {
      throw UsageError('bad --size "${single['size']}" (want WxH)');
    }
    final frames = int.tryParse(single['frames'] ?? '8');
    if (frames == null || frames < 1) {
      throw UsageError('bad --frames "${single['frames']}"');
    }
    return RenderArgs._(
      slice,
      need('scene'),
      need('camera'),
      need('out'),
      [
        for (final p in poses)
          PoseSpec(p.agent, p.clip, joinPath(slice, p.clip), p.seconds),
      ],
      size[0]!,
      size[1]!,
      frames,
      nearest,
    );
  }
}
