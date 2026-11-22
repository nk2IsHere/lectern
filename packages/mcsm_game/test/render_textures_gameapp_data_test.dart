@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import '../tool/src/tt_route_plan.dart';

/// S1's render-to-texture views (formats/telltale/visual/materials.md
/// "Render to texture and camera Exclude Agents"): a texture instance with
/// a Render Camera samples that camera's picture, drawn before the scene's
/// own view.
void main() {
  String slice(String ep) =>
      Platform.environment['MCSM_${ep.toUpperCase()}_SLICE'] ??
      mcsmPath('converted/s1/slices/$ep');

  Future<Map<String, Object?>> plan(List<String> args) async {
    final out = Directory.systemTemp.createTempSync('s1_rtt');
    addTearDown(() => out.deleteSync(recursive: true));
    await ttRoutePlan([...args, '--out=${out.path}']);
    return jsonDecode(File('${out.path}/plan.json').readAsStringSync())
        as Map<String, Object?>;
  }

  List<String> labels(Map<String, Object?> p, String pass) => [
    for (final x in (p['passes'] as List).cast<Map>())
      if (x['render'] == pass)
        for (final d in (x['draws'] as List).cast<Map>()) '${d['label']}',
  ];

  test(
    "Next Time On's amulet panes show the Order's lineup from their cameras",
    () async {
      // The blocker's 20.1 s (it starts 6.35 s into the scene): GameApp.exe
      // draws the lineup in the five panes
      // [ORACLE ep102 adv_nextTimeOnMC102 blocker 20.03 s].
      final p = await plan([
        '--slice=${slice('ep102')}',
        '--scene=Minecraft102:NextTimeOn',
        '--at=26.45',
      ]);
      final passes = [
        for (final x in (p['passes'] as List).cast<Map>()) '${x['render']}',
      ];
      const panes = ['Blue', 'Cyan', 'Green', 'Red', 'White'];
      for (final c in panes) {
        final view =
            'rtt fx_medallionOrderReflections|obj_medallionOrderGlow${c}_rTex';
        // Before the scene's own main pass, at Render Size 512 × 288.
        expect(passes.indexOf(view), lessThan(passes.indexOf('main')));
        expect(p['targets'], containsPair(view, containsPair('width', 512)));
        expect(p['targets'], containsPair(view, containsPair('height', 288)));
        // Its camera's Exclude Agents leave the environment out; the
        // lineup it looks at is in.
        final drawn = labels(p, view);
        expect(drawn.where((l) => l.startsWith('obj_medallionOrder')), isEmpty);
        expect(drawn, isNotEmpty);
      }
      expect(
        labels(p, 'main').where((l) => l.startsWith('fx_medallionOrder')),
        isNotEmpty,
      );
    },
    skip: File('${slice('ep102')}/manifest.json').existsSync()
        ? false
        : 'no Ep102 slice',
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    "the End mansion's cleared Render Camera leaves the split screen its "
    'camera',
    () async {
      // gatOuttaHere_1 keys "ui_splitScreen - Render Camera" to 0 for the
      // whole chore, and GameApp.exe's split screen still shows
      // cam_renderToFlat's picture at 7.18-7.52 s [ORACLE ep103
      // theEndMansion escape gatOuttaHere_1].
      final p = await plan([
        '--slice=${slice('ep103')}',
        '--scene=Minecraft103:TheEndMansion',
        '--command=LogicSet( kAct, 2 ); '
            'LogicSet( "2 - Found Soren", true );',
        '--lua=8:Dialog_StopAll(); '
            'ChorePlay("env_theEndMansion_escape_cs_gatOuttaHere_1.chore")',
        '--at=15.25',
        '--build-from=15.2',
      ]);
      const view = 'rtt ui_splitScreen|ui_splitScreen';
      expect(labels(p, view), isNotEmpty);
      expect(p['targets'], containsPair(view, containsPair('width', 2048)));
    },
    skip: File('${slice('ep103')}/manifest.json').existsSync()
        ? false
        : 'no Ep103 slice',
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
