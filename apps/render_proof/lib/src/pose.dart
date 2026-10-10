import 'package:flutter_scene/fscene.dart';
import 'package:flutter_scene/scene.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart';

import 'args.dart';
import 'pose_plan.dart';

/// Whether [name] resolves under [bindRoot] the way flutter_scene binds channels
/// (the root itself, or a descendant by name).
bool _resolves(Node bindRoot, String name) =>
    bindRoot.name == name || bindRoot.getChildByName(name) != null;

/// Poses the agent named by [spec] with its clip GLB at a fixed time. A clip that
/// binds no joint of the agent is an error (flutter_scene only asserts in debug).
Future<void> pose(Node root, PoseSpec spec, {required Log log}) async {
  final target =
      root.getChildByName(spec.agent) ??
      (throw StateError('no pose agent "${spec.agent}" in the scene'));
  final clipRoot = await realizeSceneAsync(
    glbDocument(spec.clipPath),
    bundle: FileAssetBundle(),
  );
  var poses = 0;
  for (final a in clipRoot.parsedAnimations) {
    final binding = bindingOf(a.name);
    if (binding == PoseBinding.skip || a.channels.isEmpty) continue;
    final bindTo = target;
    final bound = a.channels
        .where((c) => _resolves(bindTo, c.bindTarget.nodeName))
        .length;
    // Clips are per skeleton: every channel must find its joint. (Skeletons share
    // joint names, so "some bound" doesn't mean the right character.)
    if (bound != a.channels.length) {
      throw StateError(
        '${spec.clipPath} ("${a.name}") binds $bound of ${a.channels.length} '
        'channels on "${spec.agent}"',
      );
    }
    bindTo.createAnimationClip(a)
      ..weight = 1
      ..loop = false
      ..seek(spec.seconds);
    poses++;
    log(
      'pose ${spec.agent}: "${a.name}" $bound/${a.channels.length} channels '
      'at ${spec.seconds} s',
    );
  }
  if (poses == 0) throw StateError('${spec.clipPath} has no pose animation');
}
