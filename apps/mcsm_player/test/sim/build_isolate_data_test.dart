@Tags(['slicedata'])
library;

// S2's frame plan built on the S2 build isolate equals the plan built on the
// UI isolate from the same replica: the build isolate's replica, fed with the
// snapshots and draw answers the UI's applies (pose releases held for it, its
// touches posted to the sim), reads the same state, and the plan codec brings
// the plan back whole, frame after frame of a treasure-room branch route.
// A switch's listing of the scene in chunks on the build isolate lists the
// draws of one listing on the UI isolate.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/launch/args.dart';
import 'package:mcsm_player/src/app/session/build_isolate.dart';
import 'package:mcsm_player/src/app/session/frame_plan_maker.dart';
import 'package:mcsm_player/src/app/session/plan_maker.dart';
import 'package:mcsm_player/src/sim/isolate_sim.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show SliceIndex;
import 'package:prismarine_frame/prismarine_frame.dart';

final _slice =
    Platform.environment['MCSM_S2_SLICE'] ??
    convertedSlice('adv_orderHallTreasureRoom201', season: 's2');

/// `$MCSM_S2_ROUTE`, else the treasure room's first reference branch,
/// mcsm_game's fixture `test/fixtures/treasure_room`, unzipped into [tmp] for
/// the player's `--route`.
String _routeIn(Directory tmp) {
  if (Platform.environment['MCSM_S2_ROUTE'] case final r?) return r;
  final gz = File(
    '${mcsmRepo()}/packages/mcsm_game/test/fixtures/treasure_room/'
    'branch-1_route.jsonl.gz',
  );
  return (File(
    '${tmp.path}/route.jsonl',
  )..writeAsBytesSync(gzip.decode(gz.readAsBytesSync()))).path;
}

String _json(FramePlan? p) =>
    p == null ? 'null' : jsonEncode(planToJson(p, base64Encode));

void main() {
  final skip = !(overlayGameFile(_slice, 'manifest.json') != null)
      ? 'no S2 slice at $_slice'
      : false;
  final tmp = Directory.systemTemp.createTempSync('mcsm_route');
  tearDownAll(() => tmp.deleteSync(recursive: true));
  final route = _routeIn(tmp);

  test(
    'plans from the build isolate equal plans built on the UI isolate',
    () async {
      final a = PlayerArgs.parse([
        '--slice=$_slice',
        '--route=$route',
        '--audio=off',
        '--saves=off',
      ]);
      final sim = await IsolateSim.spawn(a, log: (_) {});
      addTearDown(sim.close);
      final build = await BuildIsolate.spawn(
        _slice,
        log: (_) {},
        post: sim.post,
        kind: PlanKind.exePasses,
      );
      addTearDown(build.close);
      final view = GameView(SliceIndex(_slice), store: SimStoreReader())
        ..onApply = build.forward
        ..onApplyDraw = build.forwardDraw
        ..onInput = (op) => op is ReleaseOp ? build.release(op) : sim.post(op);
      final here = FramePlanMaker(view, ShaderIndex.load(_slice)!);
      await view.applyArrived(await sim.snapshot());
      sim.startAudio(null);
      var compared = 0;
      for (var i = 0; i < 900; i++) {
        final f = await sim.frame(
          1 / 60,
          DrawRequest(view.slice.sceneName, const {}),
        );
        await view.applyArrived(f.core);
        view.applyDraw(f.draw!);
        // Both build every frame, as the player does: each keeps the last
        // frame's view and worlds and the scene clock.
        final remote = build.build(f.dt, 16 / 9);
        final local = here.make(f.dt, 16 / 9);
        final got = await remote;
        expect(_json(got.plan), _json(local.plan), reason: 'frame $i');
        expect(got.potential.length, local.potential.length);
        if (local.plan != null) compared++;
      }
      // The pose blocks the UI's replica let go were released once the
      // build isolate's replica had applied past them.
      expect(build.applied, view.frame);
      expect(compared, greaterThan(800));
      final scene = view.slice.sceneName!;
      final whole = here.sceneDraws(scene).$1;
      final chunked = <DrawPlan>[];
      var chunks = 0;
      for (var done = false; !done; chunks++) {
        final (draws, finished) = await build.sceneDraws(scene, budgetMs: 1);
        chunked.addAll(draws);
        done = finished;
      }
      String keys(List<DrawPlan> ds) =>
          [for (final d in ds) '${d.label} ${d.vertex} ${d.pixel}'].join('\n');
      expect(keys(chunked), keys(whole));
      expect(whole, isNotEmpty);
      expect(chunks, greaterThan(1));
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 20)),
  );
}
