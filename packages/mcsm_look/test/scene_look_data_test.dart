@Tags(['slicedata'])
library;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import 'support/slice.dart';

void main() {
  test('treehouse: 40 lights, the scene look, agent looks and the material '
      'census', () {
    final slice = SliceIndex(slicePath);
    Object? v(String a, String k) => slice.agentValue(a, k);
    final lights = readLights(slice, v);
    expect(lights, hasLength(40));
    final key = lights.firstWhere(
      (l) => l.name == 'lightrig_light_char_shared_key',
    );
    expect(key.type, 1);
    expect(key.groups, {'b756933e692222b9'});
    expect([key.minDistance, key.maxDistance], [300, 300]);
    expect(
      lights.where((l) => l.dynamicOnLightmap).map((l) => l.name).toSet(),
      hasLength(5),
    );

    final scene = SceneLook.read(slice, v);
    expect(scene.fogEnabled, isTrue);
    expect([scene.fogNear, scene.fogFar], [50, 290]);
    expect(scene.fogColor.x, closeTo(0.694, 1e-3));
    expect(scene.lightEnvEnabled, isTrue);
    expect(scene.lightEnvIntensity, closeTo(0.3, 1e-6));
    expect(scene.lightEnvSaturation, 4);
    expect(scene.probeFile, 'adv_forestTreehouse.probe');
    // The glow chain's keys.
    expect(scene.afterEffectsEnabled, isTrue);
    expect([scene.bloomThreshold, scene.bloomIntensity], [1, 0]);

    final sky = AgentLook.read('obj_skydomeDayForestStage', v);
    expect(sky.fogOverride, isTrue);
    expect(sky.fogMeshEnabled, isFalse);
    final jesse = AgentLook.read('Jesse', v);
    expect(jesse.groupFor('skM1_jesse.d3dtx'), 'b756933e692222b9');
    expect(jesse.lightEnv, isTrue);
    expect(jesse.lightEnvNode, 'head');

    final mats = <String, TtMaterial>{};
    for (final d in ['meshes', 'rigs']) {
      for (final f in sliceFiles(slicePath, d)) {
        if (f.baseName.endsWith('.glb')) {
          mats.addAll(TtMaterial.fromGlb(GlbSource.of(f)));
        }
      }
    }
    int count(bool Function(TtMaterial) p) => mats.values.where(p).length;
    // 3g-r2: + the creeper's 5 outline hull materials (skinned).
    // 4d re-slice: + the logic and UI scenes' meshes and the Lua-named props'
    // (the counts below include them; the UI's blended quads, for one).
    // 4e re-slices: + the pause-menu widget templates, ui_notification and
    // the style idles (10 blended UI quads, 1 skinned).
    // 4f re-slices: + ui_struggle/ui_action and the Lua-built mesh families
    // (QTE prompt keys, montage block sets: 43 materials).
    expect(mats, hasLength(1573));
    expect(mats.keys.where((k) => k.endsWith('#hull')), hasLength(5));
    expect(count((m) => m.family == Family.lightmapped), 197);
    expect(count((m) => m.family == Family.skinned), 153);
    expect(count((m) => m.alphaTest), 479);
    expect(count((m) => m.blend), 133);
    expect(count((m) => m.vertexColor), 9);
    // Only the sun glows (§3.6).
    expect(
      {
        for (final m in mats.values)
          if (m.glowIntensity > 0) m.name: m.glowIntensity,
      },
      {'obj_sunForestStage.d3dmesh#0': 0.25},
    );
    expect(
      count((m) => m.family == Family.lightmapped && m.lightmapUvSet != 1),
      0,
    );
    final unsupported = <String, int>{};
    for (final m in mats.values) {
      for (final u in m.unsupported) {
        unsupported[u] = (unsupported[u] ?? 0) + 1;
      }
    }
    print('treehouse materials: ${mats.length}; unsupported $unsupported');
  }, skip: sliceSkip);
}
