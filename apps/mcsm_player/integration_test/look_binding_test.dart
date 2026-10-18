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
    final overlay = <String, Object?>{};
    final binding = await tester.runAsync(() async {
      await Scene.initializeStaticResources();
      final root = await loadSlice(
        '$slice/scenes/adv_forestTreehouse.fscene',
        nearest: true,
        log: (_) {},
      );
      final index = SliceIndex(slice);
      Object? valueOf(String agent, String key) =>
          overlay['$agent|$key'] ?? index.agentValue(agent, key);
      final frame = LookFrame(
        index,
        valueOf,
        probes: ProbeSet.load(slice, 'adv_forestTreehouse.probe'),
      );
      final scene = Scene();
      final b = await LookBinding.attach(
        root,
        frame,
        warn: warnings.add,
        scene: scene,
      );
      scene.add(root);
      b.update(activeCamera: 'cam_nav_treeHouse', dt: 1 / 30);
      return b;
    });
    expect(binding!.draws, greaterThan(3000));
    // Specular is drawn since plan 3e2, normal and environment maps since
    // fix-llook: no material is reported as not drawn.
    expect(warnings.where((w) => w.contains('not drawn')), isEmpty);
    expect(warnings.where((w) => w.contains('specular')), isEmpty);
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

    // 3e review I2: a group mixing lightmapped and vertex-lit materials is
    // two objects (the montage's matte painting keeps its local ambient).
    const montage = 'obj_montageMineForestTreehouseA';
    const def = '4da51cb93be70ba1';
    expect(binding.debugPacked(montage, def, lightmapped: true), isNotNull);
    expect(binding.debugPacked(montage, def, lightmapped: false), isNotNull);

    // 3e review I1: a chore-keyed scene/agent key reaches the materials on
    // the next update.
    const meshes = 'adv_forestTreehouse_meshesA';
    expect(binding.debugMaterialParams(meshes)!['fog_params']!.x, 50);
    overlay['adv_forestTreehouse.scene|Fog Near Plane'] = 10.0;
    await tester.runAsync(() async {
      binding.update(activeCamera: 'cam_nav_treeHouse', dt: 1 / 30);
    });
    expect(binding.debugMaterialParams(meshes)!['fog_params']!.x, 10);

    // Plan 3e2: the water carries its specular band (P 20 → A 1.136544) and
    // intensity (mfReflectivity 0.5); the variant is on exactly when its
    // object's slots hold a light with Specular Intensity (all treehouse
    // lights have 1), so spec.w agrees with mode.y.
    final water = binding.debugMaterialParams('fx_water_forestTreehouse')!;
    expect(water['spec']!.x, closeTo(1.136544, 1e-5));
    expect(water['spec']!.z, closeTo(0.5, 1e-6));
    if (water['spec']!.w == 1) expect(water['mode']!.y, 1);

    // Plan 3g: the creepers' hulls (5 each, 3 creepers) carry the outline
    // material; none is drawn in D1 (skM0_creeper.prop: Render Toon Outline
    // false, REPORT-outline §1.4); nothing is reported unsupported for
    // outlines.
    expect(binding.outlines, 15);
    expect(binding.outlineDraws, 0);
    expect(warnings.where((w) => w.contains('outline')), isEmpty);
    overlay['Creeper01|Render Toon Outline'] = true;
    await tester.runAsync(() async {
      binding.update(activeCamera: 'cam_nav_treeHouse', dt: 1 / 30);
    });
    expect(binding.outlineDraws, greaterThan(0));
    overlay.remove('Creeper01|Render Toon Outline');

    // Plan 3g: the glow pass (REPORT-glow §3): only the sun glows, at
    // mGlowIntensity × vertex alpha; After Effects gates it.
    expect(warnings.where((w) => w.contains('glow')), isEmpty);
    final glow = binding.glow!;
    expect(glow.enabled, isTrue);
    // Emissive-mapped materials are tracked too (their constant g is 0).
    expect(glow.glow.values.where((g) => g != 0).toList(), [0.25]);
    expect((glow.bloomThreshold, glow.bloomIntensity), (1.0, 0.0));
    overlay['obj_sunForestStage|Render Constant Alpha'] = 0.5;
    await tester.runAsync(() async {
      binding.update(activeCamera: 'cam_nav_treeHouse', dt: 1 / 30);
    });
    expect(glow.glow.values.where((g) => g != 0).toList(), [0.125]);
    overlay['adv_forestTreehouse.scene|After Effects Enabled'] = false;
    await tester.runAsync(() async {
      binding.update(activeCamera: 'cam_nav_treeHouse', dt: 1 / 30);
    });
    expect(glow.enabled, isFalse);
  });
}
