import 'dart:io';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  test('a texture instance renders to texture from its first non-default '
      'key on', () {
    final look = AgentLook.read(
      'fx_medallionOrderReflections',
      (a, k) => switch (k) {
        'obj_medallionOrderGlowBlue_rTex - Render Camera' => {
          r'$sym': symbolOf('cam_renderToTexture_Blue'),
        },
        'obj_medallionOrderGlowBlue_rTex - Render Scene' => {
          r'$sym': symbolOf('adv_nextTimeOnMC102.scene'),
          'name': 'adv_nextTimeOnMC102.scene',
        },
        'obj_medallionOrderGlowRed_rTex - Render Camera' => {
          r'$sym': '0000000000000000',
        },
        // A chore's cleared camera on an instance that has a RenderTexture.
        'ui_flat - Render Camera' => {r'$sym': '0000000000000000'},
        'ui_flat - Render Size' => 2048,
        'ui_splitScreen - Render Size' => 2048,
        'ui_splitScreen - Render Camera' => 'cam_crossFadeB',
        'ui_splitScreen - Render Clear Color' => {
          'r': 1,
          'g': 0.5,
          'b': 0,
          'a': 0.25,
        },
        _ => null,
      },
    );
    final blue = look.textureRender('obj_medallionOrderGlowBlue_rTex.d3dtx')!;
    // The registered defaults.
    expect(blue.size, 512);
    expect(blue.clearColor, Vector4(0, 0, 0, 1));
    expect(namesAgent(blue.camera!, 'cam_renderToTexture_Blue'), isTrue);
    expect(namesAgent(blue.scene!, 'adv_nextTimeOnMC102.scene'), isTrue);
    // Its keys all at their defaults (a zero camera Symbol is unset): the
    // instance keeps its texture.
    expect(look.textureRender('obj_medallionOrderGlowRed_rTex.d3dtx'), isNull);
    // A RenderTexture whose camera is cleared stays one, with no camera.
    final flat = look.textureRender('ui_flat.d3dtx')!;
    expect(flat.camera, isNull);
    expect(flat.size, 2048);
    expect(look.textureRender('obj_medallionOrder.d3dtx'), isNull);
    final split = look.textureRender('ui_splitScreen')!;
    expect(split.camera, 'cam_crossFadeB');
    expect(split.scene, isNull);
    expect(split.size, 2048);
    expect(split.clearColor, Vector4(1, 0.5, 0, 0.25));
  });

  test("a camera's Exclude Agents as names or Symbols", () {
    final cam = AgentLook.read(
      'cam_cutscene',
      (a, k) => k == 'Exclude Agents'
          ? [
              {r'$sym': '0000000000000000'},
              {r'$sym': symbolOf('Axel')},
              {r'$sym': symbolOf('Jesse01'), 'name': 'Jesse01'},
            ]
          : null,
    );
    expect(cam.excludeAgents, [symbolOf('Axel'), 'Jesse01']);
    expect(namesAgent(cam.excludeAgents.first, 'Axel'), isTrue);
    expect(namesAgent(cam.excludeAgents.first, 'Jesse'), isFalse);
    expect(AgentLook.read('cam_nav', (a, k) => null).excludeAgents, isEmpty);
  });

  final ep102 = convertedSlice('ep102', season: 's1');
  test(
    'Ep102 nextTimeOn: five amulet panes render the Order lineup, which '
    'the cutscene camera leaves out',
    () {
      final slice = SliceIndex(ep102);
      Object? v(String a, String k) {
        final e = slice.agent(a, scene: 'adv_nextTimeOnMC102.scene');
        return e == null ? null : slice.agentValueOf(e, k);
      }

      final amulet = AgentLook.read('fx_medallionOrderReflections', v);
      for (final c in ['Blue', 'cyan', 'Green', 'Red', 'White']) {
        final k = amulet.textureRender(
          'obj_medallionOrderGlow${c[0].toUpperCase()}${c.substring(1)}'
          '_rTex.d3dtx',
        )!;
        expect(namesAgent(k.camera!, 'cam_renderToTexture_$c'), isTrue);
        expect(namesAgent(k.scene!, 'adv_nextTimeOnMC102.scene'), isTrue);
        expect(k.size, 512);
      }
      final excluded = AgentLook.read('cam_cutscene', v).excludeAgents;
      for (final a in [
        'Axel',
        'Ellie',
        'Gabriel',
        'Ivor',
        'Jesse01',
        'Magnus',
        'Olivia',
        'Petra',
      ]) {
        expect(excluded.any((e) => namesAgent(e, a)), isTrue, reason: a);
      }
      expect(excluded.any((e) => namesAgent(e, 'Jesse')), isFalse);
    },
    tags: ['slicedata'],
    skip: File('$ep102/manifest.json').existsSync()
        ? false
        : 'no slice at $ep102',
  );
}
