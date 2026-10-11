import 'dart:io';

import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart';

final slice =
    Platform.environment['MCSM_SLICE'] ??
    '/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse';

/// The look on the real treehouse slice, in the macOS app:
/// `flutter test integration_test/look_binding_test.dart -d macos`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('attach swaps the treehouse materials before mount; update '
      'packs the key light into a char_shared object\'s slots', (tester) async {
    if (!File('$slice/manifest.json').existsSync()) {
      markTestSkipped('no slice at $slice');
      return;
    }
    final warnings = <String>[];
    final binding = await tester.runAsync(() async {
      await Scene.initializeStaticResources();
      final root = await loadSlice(
        '$slice/scenes/adv_forestTreehouse.fscene',
        nearest: true,
        log: (_) {},
      );
      final index = SliceIndex(slice);
      final frame = LookFrame(
        index,
        index.agentValue,
        probes: ProbeSet.load(slice, 'adv_forestTreehouse.probe'),
      );
      final b = await LookBinding.attach(root, frame, warn: warnings.add);
      Scene().add(root);
      b.update(activeCamera: 'cam_nav_treeHouse', dt: 1 / 30);
      return b;
    });
    expect(binding!.draws, greaterThan(3000));
    expect(warnings, contains(contains('specular on 20 materials')));
    expect(binding.composer, isNotNull);
    final key = binding.frame.lights.firstWhere(
      (l) => l.name == 'lightrig_light_char_shared_key',
    );
    final p = binding.debugPacked('Jesse', 'b756933e692222b9')!;
    final lanes = [for (var i = 0; i < 4; i++) p['light_px']![i]];
    expect(
      lanes.any((x) => (x - key.position.x).abs() < 1e-3),
      isTrue,
      reason: 'key at ${key.position}, lanes $lanes',
    );
    expect(p['sh_min']!.w, 1); // the skyfill folds: VAR_SH
  });
}
