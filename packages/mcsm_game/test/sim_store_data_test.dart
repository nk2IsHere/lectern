@Tags(['slicedata'])
library;

// The sim's frame store against a replica fed the same frames: every frame's
// slot holds what the replica holds, along the treehouse opening, an S1
// episode start and S2's sea temple with a scene added beside the shown one.

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart' show Matrix4;

import 'support/slice.dart';

final _episode = convertedSlice('ep101_male', season: 's1');
final _s2 =
    Platform.environment['MCSM_S2_EP201_SLICE'] ??
    convertedSlice('ep201_male', season: 's2');

/// Plays [g] for [frames] frames, each written into the store and applied to
/// a replica, and compares the slot of each frame with the replica once its
/// reader has it. Every [every] frames the replica reads every live agent's
/// properties, as the builder does for the agents it draws, and a second
/// replica that reads the anchors and the poses from the store places and
/// poses every live agent as the first does. [lua] runs once at frame
/// [luaAt].
Future<SimStoreCheck> _check(
  GameSession g, {
  required int frames,
  int every = 30,
  String? lua,
  int luaAt = 0,
  bool small = false,
}) async {
  // The first replica gets every record, as without the store.
  final x = FrameExtractor(g, shareLog: true, frameStore: true, records: true);
  if (small) {
    x.simStore!
      ..leastCapacity = 2
      ..leastJoints = 1
      ..leastMeshes = 1
      ..sizeByNeed = false;
  }
  final v = GameView(SliceIndex(g.slice.root), log: g.runtime.log);
  v.onInput = (op) => applyInput(g, [op]);
  final reader = SimStoreReader();
  final check = SimStoreCheck(reader);
  final fromStore = GameView(
    SliceIndex(g.slice.root),
    log: g.runtime.log,
    store: SimStoreReader(),
  );
  final storeCheck = SimStoreCheck(fromStore.store!);
  try {
    for (var i = 0; i < frames && g.sliceEnded == null; i++) {
      if (lua != null && i == luaAt) g.lua.sm.doString(lua);
      g.tick();
      final f = x.extract();
      reader.apply(f.store);
      v.apply(f);
      fromStore.apply(f);
      if (i % every == 0) {
        for (final a in g.scenes.liveAgents) {
          v.runtime.properties(a.name, entry: v.slice.agentAt(a.data.index));
        }
        expect(
          _samePlacement(v, fromStore),
          isNull,
          reason: 't ${g.runtime.time}',
        );
      }
      final d = check.check(v, f.storeFrame);
      expect(d, isNull, reason: 't ${g.runtime.time}');
      expect(
        storeCheck.check(fromStore, f.storeFrame),
        isNull,
        reason: 't ${g.runtime.time}',
      );
    }
  } finally {
    reader.close();
    fromStore.store!.close();
    x.close();
  }
  return check;
}

/// The first live agent whose local transform, world or posed joints differ
/// between replica [a] and replica [b], which reads them from the store, as
/// a line; null when none differs.
String? _samePlacement(GameView a, GameView b) {
  final ma = Matrix4.zero(), mb = Matrix4.zero();
  final wa = a.runtime.world, wb = b.runtime.world;
  String? differ(String name, String what, List<double> x, List<double> y) {
    for (var k = 0; k < x.length; k++) {
      if (x[k] != y[k] || x[k].isNegative != y[k].isNegative) {
        return '$name $what[$k]: ${x[k]} against ${y[k]} from the store';
      }
    }
    return null;
  }

  for (final name in a.liveNames) {
    final la = wa.local(name), lb = wb.local(name);
    final d =
        differ(
          name,
          'translation',
          la.translation.storage,
          lb.translation.storage,
        ) ??
        differ(name, 'rotation', la.rotation.storage, lb.rotation.storage) ??
        differ(
          name,
          'world',
          wa.worldInto(name, ma).storage,
          wb.worldInto(name, mb).storage,
        );
    if (d != null) return d;
    final pa = wa.jointPoser(name), pb = wb.jointPoser(name);
    if ((pa == null) != (pb == null)) return '$name: a poser on one side';
    if (pa == null || pb == null) continue;
    if (wb.pose(name) is! StorePose && wa.pose(name) is PackedPose) {
      return '$name: the store gave ${wb.pose(name).runtimeType}';
    }
    for (var i = 0; i < pa.jointCount; i++) {
      final j = differ(
        name,
        'joint $i',
        pa.localAt(i, into: ma).storage,
        pb.localAt(i, into: mb).storage,
      );
      if (j != null) return j;
    }
  }
  return null;
}

void main() {
  test(
    'the treehouse opening, 0–25 s: each slot holds what the replica holds',
    () async {
      final g = GameSession(slicePath, timeSeed: fixedTimeSeed, dt: 1 / 60)
        ..boot()
        ..controls.focused = true;
      final c = await _check(g, frames: 1500);
      expect(c.compared, greaterThan(1400));
      expect(c.looks, greaterThan(0));
    },
    skip: sliceSkip,
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'the treehouse opening in a store made small, which grows',
    () async {
      final g = GameSession(slicePath, timeSeed: fixedTimeSeed, dt: 1 / 60)
        ..boot()
        ..controls.focused = true;
      final c = await _check(g, frames: 300, small: true);
      expect(c.compared, greaterThan(250));
      expect(c.store.attaches, greaterThan(1));
    },
    skip: sliceSkip,
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'an episode start, 0–15 s',
    () async {
      final g = GameSession(_episode, timeSeed: fixedTimeSeed, dt: 1 / 60);
      g
        ..bootEpisode(g.slice.episodeSet ?? 'Minecraft101')
        ..controls.focused = true;
      final c = await _check(g, frames: 900);
      expect(c.compared, greaterThan(800));
    },
    skip: SliceOverlays.playable(_episode) ? false : 'no ep101',
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    "S2's sea temple with its centre added beside it",
    () async {
      final g =
          GameSession(_s2, log: (_) {}, timeSeed: fixedTimeSeed, dt: 1 / 30)
            ..bootDebugEntry(
              'Minecraft201',
              'SeaTempleInterior',
              "LogicSet('3 - Skip To Puzzleroom', true)",
            );
      final c = await _check(
        g,
        frames: 400,
        lua:
            'ThreadStart(function() '
            'Game_PreloadAndAddScene("SeaTempleInteriorCenter", nil, nil) end)',
        luaAt: 90,
      );
      expect(c.compared, greaterThan(350));
      expect(c.store.attaches, greaterThan(0));
    },
    skip: overlayGameFile(_s2, 'manifest.json') != null ? false : 'no ep201',
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
