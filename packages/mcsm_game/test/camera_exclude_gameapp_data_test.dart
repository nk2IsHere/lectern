@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import '../tool/src/look_route_plan.dart';

/// S1's camera `Exclude Agents` (formats/telltale/visual/materials.md
/// "Exclude Agents"): the agents a camera names leave its view's passes,
/// their shadow maps drawn as before.
void main() {
  final ep102 =
      Platform.environment['MCSM_EP102_SLICE'] ??
      convertedSlice('ep102_male', season: 's1');
  test(
    "Next Time On's cutscene camera leaves the Order's lineup out of the sky",
    () async {
      // The blocker's 43.1 s (it starts 6.35 s into the scene): GameApp.exe
      // draws the amulet in the sky and no lineup
      // [ORACLE ep102 adv_nextTimeOnMC102 blocker 43.09 s].
      final out = Directory.systemTemp.createTempSync('s1_exclude');
      addTearDown(() => out.deleteSync(recursive: true));
      await lookRoutePlan([
        '--slice=$ep102',
        '--scene=Minecraft102:NextTimeOn',
        '--at=49.45',
        '--out=${out.path}',
      ]);
      final plan =
          jsonDecode(File('${out.path}/plan.json').readAsStringSync())
              as Map<String, Object?>;
      final main = [
        for (final p in (plan['passes'] as List).cast<Map>())
          if (p['render'] == 'main')
            for (final d in (p['draws'] as List).cast<Map>()) '${d['label']}',
      ];
      const lineup = ['Axel/', 'Ellie/', 'Gabriel/', 'Ivor/', 'Magnus/'];
      expect(main, isNotEmpty);
      expect(main.where((l) => lineup.any(l.startsWith)), isEmpty);
    },
    skip: (overlayGameFile(ep102, 'manifest.json') != null)
        ? false
        : 'no Ep102 slice at $ep102',
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
