// The shown scene's Enlighten output in the draw answers (DrawFrame
// .enlighten): the sim solves, the renderer's isolate reads each map's
// texels in place from a PoseStore block, which comes back with the
// release of a later frame, as the poses do.
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart' show EnlightenMap;

import '../enlighten/enlighten_update.dart';
import '../scenes/scenes.dart' show GameScene;
import '../session/session.dart';
import 'frame.dart';
import 'pose_store.dart';

/// A sim's Enlighten answers, frame after frame.
class EnlightenDraws {
  /// Slots held by the last frame's maps.
  int _held = 0;

  /// [scene]'s Enlighten maps for this frame's draw answers: each map's
  /// texels in a [store] block that its slot holds for frame [frame] (the
  /// slot's last block dropped by it), or the solver's bytes themselves
  /// without a store (one isolate: the plan is built before the next tick).
  List<EnlightenDraw> maps(
    GameSession game,
    GameScene? scene,
    PoseStore? store,
    int frame,
  ) {
    final maps = scene == null || !game.lua.api.isBound('RenderEnlighten')
        ? const <EnlightenMap>[]
        : enlightenOf(game).maps(scene);
    if (store != null) {
      // Slots past this frame's maps hold nothing now.
      for (var i = maps.length; i < _held; i++) {
        store.hold(_slot(i), 0, frame);
      }
      _held = maps.length;
    }
    if (maps.isEmpty) return const [];
    // alloc: the draw answers' list, a few maps a frame
    return [
      for (var i = 0; i < maps.length; i++)
        // alloc: a record per map, in the draw answers' list
        (
          system: maps[i].system,
          width: maps[i].width,
          height: maps[i].height,
          address: store == null ? 0 : _put(store, i, maps[i], frame),
          bytes: store == null ? maps[i].texels : null,
        ),
    ];
  }

  /// [scene]'s probe-lit agents' SH for this frame's draw answers, those
  /// the render step's view test drew.
  Map<int, Float32List> probes(GameSession game, GameScene? scene) {
    if (scene == null || !game.lua.api.isBound('RenderEnlighten')) {
      return const {};
    }
    final drawn = game.drawnAgents;
    return enlightenOf(
      game,
    ).probeSHs(scene, drawn == null ? _all : drawn.inViewNow);
  }

  static bool _all(String _) => true;

  static int _put(PoseStore store, int i, EnlightenMap m, int frame) {
    final address = store.writeBytes(m.texels);
    store.hold(_slot(i), address, frame);
    return address;
  }
}

final _slots = <String>[];

// alloc-cold: once per system index
String _slot(int i) {
  while (_slots.length <= i) {
    _slots.add('#enlighten ${_slots.length}');
  }
  return _slots[i];
}
