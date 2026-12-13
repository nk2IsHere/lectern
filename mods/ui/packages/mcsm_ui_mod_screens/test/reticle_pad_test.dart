// S1's reticle on a pad: each verb shows its face button beside its icon,
// as the owner's Ep101 dump at the Treehouse has the game's items, where
// the screen drew the verbs without their buttons.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_ui_mod_screens/mcsm_ui_mod_screens.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import 'shots.dart';

/// The S2 season as a packed or an unpacked overlay, or null.
String? _seasonTwo() {
  try {
    final d = '${gameDir()}/s2';
    return File('$d/s2.zip').existsSync() || Directory(d).existsSync()
        ? d
        : null;
  } on StateError {
    return null;
  }
}

/// The game's reticle items of a verb and its face button on a pad, the
/// verb up and right of the cross [LOCAL owner dump ep101_female 684.3 s,
/// ui_reticle_icon4 and ui_reticle_expandDefaultFacebutton4].
UiModel _reticle({required bool pad}) {
  final m = UiModel()..open('reticle');
  m
    ..set('reticle', 'scene', 'season', 's1')
    ..set('reticle', 'verbs', 'ui_reticle_icon4', 'Look At');
  const at = {'x': 0.540, 'y': 0.458, 'roll': 0.0, 'alpha': 1.0};
  for (final MapEntry(:key, :value) in {
    ...at,
    'shown': true,
    'sx': 0.0926,
    'sy': 0.0926,
    'mesh': 'ui_reticle_verbBacking.d3dmesh',
    'texture': 'ui_reticle_verbBacking',
    'text': 'Look At',
  }.entries) {
    m.set('reticle', 'ui_reticle_icon4', key, value);
  }
  for (final MapEntry(:key, :value) in {
    ...at,
    'shown': true,
    'sx': 0.0695,
    'sy': 0.0695,
    // The mouse takes the mesh away [LOCAL S1 Reticle.lua OnSetInputMode].
    'mesh': pad ? 'ui_reticle_expandDefaultFacebutton.d3dmesh' : '',
    'texture': 'ui_reticle_expandDefaultFacebutton',
    'tex.ui_reticle_expandDefaultFacebuttonDown':
        'ui_reticle_expandDefaultFacebuttonUp',
  }.entries) {
    m.set('reticle', 'ui_reticle_expandDefaultFacebutton4', key, value);
  }
  return m;
}

void main() {
  registerUiModScreens();
  testWidgets("S1's verb shows its face button on a pad", (tester) async {
    final root = _seasonTwo();
    if (root == null) {
      markTestSkipped('no S2 season in the data folder');
      return;
    }
    final kit = await loadKit(tester, root);
    Future<Uint8List> render({required bool pad}) async {
      final replica = UiReplica()..apply(_reticle(pad: pad).takeDelta()!);
      final key = GlobalKey();
      Widget page() => RepaintBoundary(
        key: key,
        child: UiLayer(
          ui: replica,
          kit: ValueNotifier(kit),
          screenOf: (s) => Offset.zero & s,
          post: (_) {},
        ),
      );
      await shoot(tester, kit, pad ? 'reticle_pad' : 'reticle_mouse', page());
      // The meshes and textures load outside the fake clock.
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      return (await tester.runAsync(() async {
        final b =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await b.toImage();
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        return bytes!.buffer.asUint8List();
      }))!;
    }

    final mouse = await render(pad: false);
    final pad = await render(pad: true);
    // The button draws between the icon and the pill, right of the verb's
    // place: some texels there change.
    const w = 1280, x0 = 700, x1 = 740, y0 = 315, y1 = 345;
    var changed = 0;
    for (var y = y0; y < y1; y++) {
      for (var x = x0; x < x1; x++) {
        final i = (y * w + x) * 4;
        if (mouse[i] != pad[i] || mouse[i + 1] != pad[i + 1]) changed++;
      }
    }
    expect(changed, greaterThan(40));
  });
}
