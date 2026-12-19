import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

/// A frame plan of the build isolate's replica, built as the player's plan
/// makers build it (`apps/mcsm_player/lib/src/app/session/`, without the
/// game's cursor). Returns the plan and the draws that it may show next.
typedef AllocBuild = (FramePlan?, List<DrawPlan>) Function(double step);

/// The S2 plan maker over [view] at a window of [width] × [height].
/// [onGroup] receives the name of each pass group as it ends.
AllocBuild exePassesMaker(
  GameView view,
  String slice,
  int width,
  int height, {
  void Function(String group)? onGroup,
}) {
  final index = ShaderIndex.load(slice);
  if (index == null) throw StateError('$slice has no effect shaders');
  final passes = EffectPasses(index)
    ..rows = slicePulledSource(File(index.dir).parent.path) != null
    ..assets.warmRigs()
    ..fitWindow(width, height)
    ..onGroup = onGroup;
  final source = RuntimeFrameSource(
    view.runtime,
    changes: view.changes,
    cameraView: () => view.shownHidden ? null : view.shownCamera,
    uiScenes: () => uiSceneViews(view.slice, [
      for (final s in view.drawn)
        (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
    ], (name) => view.cameras[name.toLowerCase()]),
    screenQuadsOf: () => view.screenQuads,
    enlightenOf: () => view.enlightenMaps,
    dustersOf: () => view.dusterRequests,
    probeShOf: (name) => switch (view.findAgent(name)) {
      final a? => view.probeSH[a.data.index],
      null => null,
    },
    textOf: (name) => switch (view.findAgent(name)) {
      final a? => view.resolveText(a),
      null => null,
    },
    lineOf: (name) => switch (view.findAgent(name)) {
      final a? => view.textLineOf(a),
      null => null,
    },
    texturesOf: (name) => switch (view.findAgent(name)) {
      final a? => view.textureOverridesOf(a),
      null => null,
    },
  );
  final builder = FrameBuilder(passes);
  return (step) {
    source
      ..scene = view.bottomScene
      ..step = step;
    final plan = builder.build(source);
    return (plan, plan == null ? const [] : passes.potentialDraws);
  };
}

/// The S1 plan maker over [view] at a window of [width] × [height], with
/// the particles stepped on each frame that the replica applies.
Future<AllocBuild> lookMaker(
  GameView view,
  String slice,
  int width,
  int height,
) async {
  final particles = await RuntimeParticles.create(
    view.runtime,
    (agent, entry) => entry.scene == null
        ? view.findAgent(agent) != null
        : view.isLive(entry),
    slice: slice,
    sim: view.store,
    agents: view.runtime.slice.allAgents,
  );
  view.onApplied = (f) {
    particles.frameApplied();
    if (f.dt > 0) particles.step(f.dt);
  };
  final source = RuntimeFrameSource(
    view.runtime,
    changes: view.changes,
    cameraView: () => view.shownHidden ? null : view.shownCamera,
    textOf: (name) => switch (view.findAgent(name)) {
      final a? => view.resolveText(a),
      null => null,
    },
    lineOf: (name) => switch (view.findAgent(name)) {
      final a? => view.textLineOf(a),
      null => null,
    },
    texturesOf: (name) => switch (view.findAgent(name)) {
      final a? => view.textureOverridesOf(a),
      null => null,
    },
    screenQuadsOf: () => view.screenQuads,
  )..particleEmitters = particles;
  final builder = FrameBuilder(LookPasses(slice))
    ..width = width
    ..height = height;
  return (step) {
    final active = [
      for (final s in view.drawn)
        (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
    ];
    final shown = firstDrawn3dScene(view.slice, active);
    final over = layerSceneViews(
      view.slice,
      active,
      shown,
      (name) => view.cameras[name.toLowerCase()],
    );
    particles.beginBuild();
    source
      ..scene = shown
      ..step = step
      ..uiScenes = (() => [for (final (n, c, _) in over) (n, c)]);
    builder.look
      ..shown = shown
      ..views = [
        for (final (i, v) in source.uiViews.indexed)
          LookView(over[i].$1, v, ui: over[i].$3),
      ];
    return (builder.build(source), const <DrawPlan>[]);
  };
}
