import 'package:flutter_scene/scene.dart';
import 'package:mcsm_runtime/d1.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart';

import '../binding/camera.dart';
import '../binding/scene_binding.dart';
import 'args.dart';

/// A loaded slice, its runtime with the D1 driver started, and the binding
/// between them. Both modes step it.
class Session {
  Session._(this.scene, this.runtime, this.binding, this.driver);

  static Future<Session> open(PlayerArgs a, {required Log log}) async {
    await Scene.initializeStaticResources();
    await Scene.preload();
    final scene = Scene();
    final root = await loadSlice(a.scenePath, nearest: true, log: log);
    scene.add(root);
    final runtime = Runtime(SliceIndex(a.slice));
    final binding = SceneBinding(
      root,
      agents: {for (final ag in runtime.slice.agents) ag.name},
      meshes: {
        for (final ag in runtime.slice.agents)
          ag.name: [
            for (final m in (ag.json['meshes'] as List?) ?? const [])
              if (m case {'mesh': final String f})
                f.endsWith('.d3dmesh') ? f.substring(0, f.length - 8) : f,
          ],
      },
      log: (m) => runtime.log.add(runtime.time, 'warning', {'what': m}),
    );
    final driver = runtime.scheduler.start(() => runD1(runtime));
    return Session._(scene, runtime, binding, driver);
  }

  final Scene scene;
  final Runtime runtime;
  final SceneBinding binding;
  final Task driver;

  bool get finished => driver.isDone;

  Future<void> step(double dt) => runtime.tick(dt);

  /// Writes the latest chore output into the scene and returns the camera to
  /// render with (null before any camera is active).
  Camera? apply() {
    final rt = runtime;
    binding.apply(
      rt.states,
      (agent, key) => rt.properties(agent)[key],
      propertyAgents: rt.propertyAgents,
    );
    final view = rt.camera.current;
    return view == null ? null : sceneCamera(binding, view);
  }
}
