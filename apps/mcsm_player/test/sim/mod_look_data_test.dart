@Tags(['slicedata'])
library;

// A mod with a look and nothing else draws the frames of the build isolate, as
// it has no setting that would turn it on.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lectern_mod/look.dart';
import 'package:mcsm_game/mcsm_game.dart' hide SceneFrame;
import 'package:mcsm_look/mcsm_look.dart' show FrameLooks, RenderPrefs;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/launch/args.dart';
import 'package:mcsm_player/src/app/mods/programs/mod_programs.dart';
import 'package:mcsm_player/src/app/mods/programs/running_mods.dart';
import 'package:mcsm_player/src/app/session/build_isolate.dart';
import 'package:mcsm_player/src/app/session/plan_maker.dart';
import 'package:mcsm_player/src/sim/isolate_sim.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show SliceIndex;
import 'package:prismarine_frame/prismarine_frame.dart';

void main() {
  late Directory work;
  setUp(() => work = Directory.systemTemp.createTempSync('mod_look'));
  tearDown(() {
    ModPrograms.running.clear();
    work.deleteSync(recursive: true);
  });

  ModFolders folders(String id) => ModFolders(
    own: '${work.path}/$id',
    data: '${work.path}/data',
    cache: '${work.path}/cache',
  );

  test('the look that started last is the one of the render options', () {
    const chosen = {FrameLooks.key: 'vibrant', 'Other': '1'};
    expect(ModPrograms.renderPrefs(chosen), same(chosen));
    for (final id in ['one', 'two']) {
      ModPrograms.running[id] = RunningMod.inside(
        id,
        folders(id),
        look: _Tint.new,
      );
    }
    expect(ModPrograms.renderPrefs(chosen), {
      FrameLooks.key: 'two',
      'Other': '1',
    });
    ModPrograms.running.remove('two');
    expect(ModPrograms.renderPrefs(const {}), {FrameLooks.key: 'one'});
  });

  for (final (overlay, season) in [
    ('ep201_male', 's2'),
    ('ep106_male', 's1'),
  ]) {
    final slice = convertedSlice(overlay, season: season);
    test(
      'its pass is in the plans of $overlay',
      () async {
        File('${work.path}/mine/shaders/records.json')
          ..createSync(recursive: true)
          ..writeAsStringSync('{"Mine/tint.frag": {}}');
        ModPrograms.running['mine'] = RunningMod.inside(
          'mine',
          folders('mine'),
          look: _Tint.new,
        );
        final sim = await IsolateSim.spawn(
          PlayerArgs.parse(['--slice=$slice', '--audio=off', '--saves=off']),
          log: (_) {},
          start: (
            route: null,
            script: null,
            noRoute: true,
            start: season == 's2'
                ? {
                    'kind': 'debug',
                    'script': 'BeaconTown.lua',
                    'command':
                        "LogicSet('bEnteredSeaTempleInteriorCenter', true)",
                  }
                : {
                    'kind': 'debug',
                    'script': 'CreepyMansionGraveyard',
                    'command':
                        "LogicSet('Debug - Dialog', "
                        "'env_creepyMansionGraveyard.dlog')",
                  },
            restoreAt: null,
            goesOn: false,
          ),
        );
        addTearDown(sim.close);
        final lines = <String>[];
        final build = await BuildIsolate.spawn(
          slice,
          log: lines.add,
          post: sim.post,
          prefs: RenderPrefs.fromPrefs(ModPrograms.renderPrefs(const {})),
          kind: PlanKind.of(slice),
        );
        final view = GameView(SliceIndex(slice), store: SimStoreReader())
          ..onApply = build.forward
          ..onApplyDraw = build.forwardDraw
          ..onInput = (op) =>
              op is ReleaseOp ? build.release(op) : sim.post(op);
        await view.applyArrived(await sim.snapshot());
        sim.startAudio(null);
        Set<String> stages(FramePlan plan) => {
          for (final p in plan.passes)
            if (p is RenderPassPlan)
              for (final d in p.draws) ?d.pixel,
        };
        var found = false;
        final warnings = <String>[];
        for (var i = 0; i < 600 && !found; i++) {
          final f = await sim.frame(
            1 / 60,
            DrawRequest(view.bottomScene, const {}),
          );
          await view.applyArrived(f.core);
          view.applyDraw(f.draw!);
          final got = await build.build(f.dt, 16 / 9);
          warnings.addAll(got.warnings);
          if (got.plan case final plan?) {
            found = stages(plan).contains('mine:Mine/tint.frag');
          }
        }
        expect(found, isTrue, reason: '$lines');
        expect(warnings.where((w) => w == 'a line of the look'), hasLength(1));
        // The end of the isolate waits for the part of the look.
        await build.close().timeout(const Duration(seconds: 10));
      },
      skip: overlayGameFile(slice, 'manifest.json') == null
          ? 'no slice at $slice'
          : false,
      timeout: const Timeout(Duration(minutes: 5)),
    );
  }
}

class _Tint extends Look {
  @override
  void compose(SceneFrame f) => f
    ..warn('a line of the look')
    ..draw(
      'tint',
      'Mine/tint.frag',
      intoScene: true,
      textures: {'source': f[FrameInput.sceneColour]!},
    );
}
