@Tags(['slicedata'])
library;

// The entry of the look's values that the build isolate used for a frame
// reaches the window's isolate, where the look's editor reads it. Both
// seasons, each in a scene that opens in one of its cases.
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/launch/args.dart';
import 'package:mcsm_player/src/app/mods/programs/mod_programs.dart';
import 'package:mcsm_player/src/app/mods/programs/running_mods.dart';
import 'package:mcsm_player/src/app/session/build_isolate.dart';
import 'package:mcsm_player/src/app/session/plan_maker.dart';
import 'package:mcsm_player/src/sim/isolate_sim.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show SliceIndex;
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';

const _scenes = [
  (
    overlay: 'ep201_male',
    season: 's2',
    script: 'BeaconTown.lua',
    command: "LogicSet('bEnteredSeaTempleInteriorCenter', true)",
    entry: 'adv_beaconTown/evening',
  ),
  (
    overlay: 'ep106_male',
    season: 's1',
    script: 'CreepyMansionGraveyard',
    command: "LogicSet('Debug - Dialog', 'env_creepyMansionGraveyard.dlog')",
    entry: 'adv_creepyMansionGraveyard/yard',
  ),
];

void main() {
  // No program starts in a test, thus the mod's look runs from its code.
  setUp(
    () => ModPrograms.running[vibrantId] = RunningMod.inside(
      vibrantId,
      vibrantLook('../../mods/vibrant').folders,
      look: Vibrant.new,
    ),
  );
  tearDown(ModPrograms.running.clear);

  for (final s in _scenes) {
    final slice = convertedSlice(s.overlay, season: s.season);
    test(
      'a plan from the build isolate says that it has ${s.entry}',
      () async {
        final sim = await IsolateSim.spawn(
          PlayerArgs.parse(['--slice=$slice', '--audio=off', '--saves=off']),
          log: (_) {},
          start: (
            route: null,
            script: null,
            noRoute: true,
            start: {'kind': 'debug', 'script': s.script, 'command': s.command},
            restoreAt: null,
            goesOn: false,
          ),
        );
        addTearDown(sim.close);
        final build = await BuildIsolate.spawn(
          slice,
          log: (_) {},
          post: sim.post,
          prefs: RenderPrefs.fromPrefs(const {
            FrameLooks.key: vibrantId,
            vibrantBounceKey: 'off',
          }),
          kind: PlanKind.of(slice),
        );
        addTearDown(build.close);
        final view = GameView(SliceIndex(slice), store: SimStoreReader())
          ..onApply = build.forward
          ..onApplyDraw = build.forwardDraw
          ..onInput = (op) =>
              op is ReleaseOp ? build.release(op) : sim.post(op);
        await view.applyArrived(await sim.snapshot());
        sim.startAudio(null);
        final found = <String?>{};
        for (var i = 0; i < 600 && !found.contains(s.entry); i++) {
          final f = await sim.frame(
            1 / 60,
            DrawRequest(view.bottomScene, const {}),
          );
          await view.applyArrived(f.core);
          view.applyDraw(f.draw!);
          final got = await build.build(f.dt, 16 / 9);
          if (got.plan != null) found.add(got.lookEntry);
        }
        expect(found, contains(s.entry));
        expect(found.difference({null, s.entry}), isEmpty);
      },
      skip: overlayGameFile(slice, 'manifest.json') == null
          ? 'no slice at $slice'
          : false,
      timeout: const Timeout(Duration(minutes: 10)),
    );
  }
}
