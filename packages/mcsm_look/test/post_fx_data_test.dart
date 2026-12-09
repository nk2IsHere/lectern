@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// The converted Ep101 episode slice (dev data on the external drive).
final episodePath =
    Platform.environment['MCSM_EPISODE_SLICE'] ??
    convertedSlice('ep101_male', season: 's1');

void main() {
  final skip = (overlayGameFile(episodePath, 'manifest.json') != null)
      ? false
      : 'no slice at $episodePath';

  // The Ep101 3D scenes' post keys, as a census of the slice found them.
  test('Ep101 scenes: FX Color planes and FX_PostColor features', () {
    final slice = SliceIndex(episodePath);
    SceneLook look(String scene) => SceneLook.read(
      slice,
      (n, k) => slice.agentValueOf(slice.agent(n, scene: scene)!, k),
      scene: scene,
    );
    Set<String> features(SceneLook s) {
      final p = PostColor.of(s.post);
      return {
        if (p.tonemap) 'tonemap',
        if (p.tonemapIntensity) 'intensity',
        if (p.tonemapRgb) 'rgb',
        if (p.vignette) 'vignette',
        if (p.levels) 'levels',
      };
    }

    final night = look('adv_wilderness.scene');
    expect(night.afterEffectsEnabled, isTrue);
    final plane = colorPlane(night);
    expect(plane.xyz.x, closeTo(0.098039, 1e-5));
    expect(plane.xyz.z, closeTo(0.419608, 1e-5));
    expect(plane.w, closeTo(0.8, 1e-6));
    expect(features(night), {'tonemap', 'intensity', 'rgb', 'vignette'});
    expect(night.post.tonemapWhite, closeTo(0.806, 1e-6));

    final tree = look('adv_forestTreehouse.scene');
    expect(colorPlane(tree), Vector4.zero());
    expect(postColorFor(tree), isNull); // D1 is unchanged
    expect(features(look('adv_forestStage.scene')), {
      'tonemap',
      'intensity',
      'rgb',
      'vignette',
    });
    expect(features(look('adv_townFairHall.scene')), {
      'tonemap',
      'rgb',
      'vignette',
    });
    expect(features(look('adv_theNetherTrainTile.scene')), {'vignette'});
    expect(colorPlane(look('adv_templeHubNight.scene')).w, closeTo(0.55, 1e-6));
    // The night skydome opts out of FX Color.
    final sky = AgentLook.read(
      'obj_skydomeDayMagnusInterior',
      (n, k) => slice.agentValueOf(
        slice.agent(n, scene: 'adv_nextTimeOnMC101.scene')!,
        k,
      ),
    );
    expect(sky.renderFxColorEnabled, isFalse);
  }, skip: skip);
}
