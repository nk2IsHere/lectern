import 'dart:io';

import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

final slice =
    Platform.environment['MCSM_SLICE'] ??
    mcsmPath('converted/s1/slices/adv_forestTreehouse');

/// The treehouse's per-caster shadow maps, in the macOS app:
/// `flutter test integration_test/look_shadows_test.dart -d macos`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the type-3 light gets the 9 Cast-Shadow agents as casters, each '
      'with its render items; a frame renders their maps', (tester) async {
    if (!File('$slice/manifest.json').existsSync()) {
      markTestSkipped('no slice at $slice');
      return;
    }
    final shadows = await tester.runAsync(() async {
      await Scene.initializeStaticResources();
      final root = await loadSlice(
        '$slice/scenes/adv_forestTreehouse.fscene',
        nearest: true,
        log: (_) {},
      );
      final index = SliceIndex(slice);
      final frame = LookFrame(index, index.agentValue);
      final b = await LookBinding.attach(root, frame, warn: (_) {});
      final scene = Scene()..add(root);
      b.update(activeCamera: 'cam_nav_treeHouse', dt: 1 / 30);
      scene.update(1 / 30);
      b.shadows!.render(scene);
      return b.shadows!;
    });
    expect(shadows!.light.name, 'lightrig_light_char_shared_shadow');
    expect(shadows.casters, 9);
    for (var i = 0; i < shadows.casters; i++) {
      expect(shadows.itemsOf(i), greaterThan(0), reason: 'caster $i');
    }
    // Hidden casters (the montage dragon) draw nothing; the characters do.
    expect(shadows.count, greaterThanOrEqualTo(4));
    // Caster boxes (sp3e3 Q1): Jesse's from his palette spheres (bind-pose
    // top 2.431 from the hidden helmet; posed here, so only roughly), the
    // rigid montage blocks' the stored mesh box.
    final jesse = shadows.debugBoxes['Jesse']!;
    expect(jesse.$2.y, inInclusiveRange(1.8, 3.0));
    expect(jesse.$1.y, lessThan(0.5));
    final blocks = shadows.debugBoxes['obj_montageSandABlocks'];
    if (blocks != null) {
      expect(blocks.$1.x, closeTo(-49, 1e-3));
      expect(blocks.$2.y, closeTo(2, 1e-3));
    }
    // Receivers follow the group rule (S2 §1d).
    expect(shadows.receives('Jesse'), isTrue);
    expect(shadows.receives('adv_forestTreehouse_meshesA'), isTrue);
    expect(shadows.receives('obj_skydomeDayForestStage'), isFalse);
  });
}
