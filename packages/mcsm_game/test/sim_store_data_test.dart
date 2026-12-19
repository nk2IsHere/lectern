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
/// [luaAt]. A third reader holds every slot that arrives from frame
/// [holdFrom] for [holdFor] frames, as a build that lags does. The sim
/// writes no slot while none is free. With a hold a fourth reader binds
/// every other slot written and its marks by version must name the
/// entities that the change logs of the slots between name.
Future<(SimStoreCheck, SimStore)> _check(
  GameSession g, {
  required int frames,
  int every = 30,
  String? lua,
  int luaAt = 0,
  bool small = false,
  int holdFrom = -1,
  int holdFor = 0,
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
  final holder = SimStoreReader();
  var held = 0;
  final stepper = StoreWorld(SimStoreReader(), v.slice);
  final gapper = StoreWorld(SimStoreReader(), v.slice);
  final stepChanges = SnapshotChanges(), gapChanges = SnapshotChanges();
  final logged = <int>{};
  var written = 0, gaps = 0;
  try {
    for (var i = 0; i < frames && g.sliceEnded == null; i++) {
      if (lua != null && i == luaAt) g.lua.sm.doString(lua);
      g.tick();
      final f = x.extract();
      reader.apply(f.store);
      holder.apply(f.store);
      if (f.storeFrame != 0) held = f.storeFrame;
      if (i < holdFrom || i >= holdFrom + holdFor) holder.bind(held);
      if (holdFor > 0) {
        stepChanges.begin();
        if (stepper.bind(f.store, f.storeFrame)) {
          stepper.mark(stepChanges);
          logged.addAll(stepChanges.entitiesOf(stepChanges.serial));
        }
        gapper.store.apply(f.store);
        if (f.storeFrame != 0 && written++ % 2 == 1) {
          final continuous =
              gapper.store.reader?.slot != null &&
              gapper.store.boundBefore >= 0;
          gapChanges.begin();
          gapper
            ..bind(f.store, f.storeFrame)
            ..mark(gapChanges);
          if (continuous && !gapper.store.continuous) {
            final r = gapper.store.reader!;
            expect(gapChanges.entitiesOf(gapChanges.serial).toSet(), {
              for (final id in logged)
                if (r.isAlive(id)) id,
            }, reason: 'marks by version at t ${g.runtime.time}');
            gaps++;
          }
          logged.clear();
        }
      }
      v.apply(f);
      fromStore.apply(f);
      // A replica that reads the store reads the slot before a frame that
      // the sim wrote none for.
      if (i % every == 0 && f.storeFrame != 0) {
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
    if (holdFor > 0) expect(gaps, greaterThan(100));
  } finally {
    reader.close();
    holder.close();
    stepper.store.close();
    gapper.store.close();
    fromStore.store!.close();
    x.close();
  }
  return (check, x.simStore!);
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
      final (c, _) = await _check(g, frames: 1500);
      expect(c.compared, greaterThan(1400));
      expect(c.looks, greaterThan(0));
    },
    skip: sliceSkip,
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'the treehouse opening with every slot held for a while, as a build '
    'that lags holds them, and the frames after it',
    () async {
      final g = GameSession(slicePath, timeSeed: fixedTimeSeed, dt: 1 / 60)
        ..boot()
        ..controls.focused = true;
      final (c, store) = await _check(
        g,
        frames: 600,
        holdFrom: 200,
        holdFor: 90,
      );
      expect(store.skipped, greaterThan(60));
      expect(c.compared, greaterThan(450));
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
      final (c, _) = await _check(g, frames: 300, small: true);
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
      final (c, _) = await _check(g, frames: 900);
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
      final (c, _) = await _check(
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
