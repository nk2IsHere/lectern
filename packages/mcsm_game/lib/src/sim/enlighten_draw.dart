// The shown scene's Enlighten output in the draw answers (DrawFrame
// .enlighten): the sim solves, the renderer's isolate reads each map's
// texels in place from a PoseStore block, which comes back with the
// release of a later frame, as the poses do.
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart'
    show EnlightenDusterRequest, EnlightenMap;

import '../enlighten/enlighten_update.dart';
import '../scenes/scenes.dart' show GameScene;
import '../session/session.dart';
import 'frame.dart';
import 'game_view.dart';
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
          version: maps[i].version,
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

  /// The scenes whose duster points the player has.
  final _pointsSent = <String>{};

  /// [scene]'s duster passes due this frame for the draw answers, and the
  /// scene's points the first time it has one.
  (List<(String, String, int)>, Map<String, List<Float32List>>) dusters(
    GameSession game,
    GameScene? scene,
  ) {
    if (scene == null || !game.lua.api.isBound('RenderEnlighten')) {
      return (const [], const {});
    }
    final requests = enlightenOf(game).dusterRequests(scene);
    if (requests.isEmpty) return (const [], const {});
    return _dusterDraw(requests);
  }

  // alloc: the draw answers' records while a light's duster pass is due
  (List<(String, String, int)>, Map<String, List<Float32List>>) _dusterDraw(
    List<EnlightenDusterRequest> requests,
  ) {
    final points = <String, List<Float32List>>{};
    for (final r in requests) {
      if (_pointsSent.add(r.scene)) points[r.scene] = r.points;
    }
    return ([for (final r in requests) (r.scene, r.light, r.at)], points);
  }

  /// Map [i]'s texels in a [store] block that its slot holds: the block it
  /// holds already while the map's version is the one written into it.
  int _put(PoseStore store, int i, EnlightenMap m, int frame) {
    if (_versions.length <= i) _growVersions(i);
    final held = store.held(_slot(i));
    if (held != 0 && m.version >= 0 && _versions[i] == m.version) return held;
    final address = store.writeBytes(m.texels);
    store.hold(_slot(i), address, frame);
    _versions[i] = m.version;
    return address;
  }

  /// The version of the map written into each slot's block.
  final _versions = <int>[];

  // alloc-cold: once per system index
  void _growVersions(int i) {
    while (_versions.length <= i) {
      _versions.add(-1);
    }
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

/// The renderer's read-backs for [view]'s sim: a duster pass's words (its
/// buffer named as the frame builder's enlightenDustBuffer names it, system
/// | scene | light; its last two words the words' bytes and the update the
/// pass was due at) go back as a [DusterOp].
void Function(String, Uint8List) enlightenReadBack(GameView view) =>
    (name, bytes) {
      final pass = _dustNames[name] ?? _dustName(name);
      if (pass == null || bytes.length < 8) return;
      final tail = ByteData.sublistView(bytes, bytes.length - 8);
      final n = tail.getUint32(0, Endian.little);
      final at = tail.getUint32(4, Endian.little);
      if (n > bytes.length - 8) return;
      view.onInput?.call(
        // alloc: the words cross to the sim's isolate in an op of their own
        DusterOp(
          pass.scene,
          pass.light,
          pass.system,
          Uint8List.fromList(Uint8List.sublistView(bytes, 0, n)),
          at,
        ),
      );
    };

/// A duster pass's buffer name taken apart, once per name (the same name
/// comes back every frame a moving light's pass runs).
final _dustNames = <String, ({String scene, String light, int system})>{};

// alloc-cold: once per system, scene and light
({String scene, String light, int system})? _dustName(String name) {
  final p = name.split('|');
  if (p.length < 4 || p[0] != 'enlightenDust') return null;
  final system = int.tryParse(p[1]);
  if (system == null) return null;
  return _dustNames[name] = (
    scene: p[2],
    light: p.sublist(3).join('|'),
    system: system,
  );
}
