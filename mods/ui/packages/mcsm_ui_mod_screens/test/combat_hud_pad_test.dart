// S1's weapon HUD on a PlayStation pad: the button that swaps the weapons
// shows the triangle, as at the owner's Ep102 Nether fight, where it kept
// the Xbox Y.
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

/// The most saturated colour of [px], as 0xRRGGBB.
int _colourOf(Uint8List px) {
  var best = 0, spread = -1;
  for (var i = 0; i < px.length; i += 4) {
    if (px[i + 3] < 250) continue;
    final r = px[i], g = px[i + 1], b = px[i + 2];
    final hi = [r, g, b].reduce((a, c) => a > c ? a : c);
    final lo = [r, g, b].reduce((a, c) => a < c ? a : c);
    if (hi - lo > spread) {
      spread = hi - lo;
      best = r << 16 | g << 8 | b;
    }
  }
  return best;
}

void main() {
  registerUiModScreens();
  testWidgets("S1's weapon swap button shows the PlayStation triangle", (
    tester,
  ) async {
    String? root;
    try {
      final d = gameDir();
      if (File('$d/s2/s2.zip').existsSync() &&
          File('$d/s1/s1.zip').existsSync()) {
        root = d;
      }
    } on StateError {
      root = null;
    }
    if (root == null) {
      markTestSkipped('no S1 and S2 seasons in the data folder');
      return;
    }
    final kit = (await tester.runAsync(
      () async => UiKit(
        await UiAssets.load(
          '$root/s2',
          textures: [...UiSkin.textures, ...playTextures],
          fallbacks: ['../../s2', '$root/s1'],
        ),
      ),
    ))!;
    // The swap button's item [LOCAL owner dump ep102_female 163.7 s].
    final model = UiModel()..open('combat');
    model.set('combat', 'scene', 'season', 's1');
    for (final MapEntry(:key, :value) in {
      'shown': true,
      'x': 0.8024,
      'y': 0.7226,
      'sx': 0.0742,
      'sy': 0.0742,
      'roll': 0.0,
      'alpha': 1.0,
      'layer': 5.0,
      'mesh': 'ui_combat_weaponSwapController2.d3dmesh',
      'tex.ui_combat_weaponSwapController2': 'ui_combat_weaponSwapController2',
      'texture': 'ui_combat_weaponSwapController2',
    }.entries) {
      model.set('combat', 'ui_combat_weaponSwapController2', key, value);
    }
    UiActiveInput.prompts = UiPadStyle.playStation;
    UiActiveInput.use(pad: true);
    addTearDown(() {
      UiActiveInput.prompts = null;
      UiActiveInput.use(pad: false);
    });
    final replica = UiReplica()..apply(model.takeDelta()!);
    final key = GlobalKey();
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF000000),
        builder: (_, _) => RepaintBoundary(
          key: key,
          child: UiActiveInputScope(
            child: UiTheme(
              kit: kit,
              child: UiLayer(
                ui: replica,
                kit: ValueNotifier(kit),
                screenOf: (s) => Offset.zero & s,
                post: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    // The textures and the style's pictures load outside the fake clock.
    for (var i = 0; i < 15; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    final (shot, triangle) = (await tester.runAsync(() async {
      final b =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final shot = (await (await b.toImage()).toByteData())!;
      final png = File(
        '../../s2/textures/pad_ps_triangle.png',
      ).readAsBytesSync();
      final f = await (await ui.instantiateImageCodec(png)).getNextFrame();
      final t = (await f.image.toByteData())!;
      return (shot.buffer.asUint8List(), t.buffer.asUint8List());
    }))!;
    final colour = _colourOf(triangle);
    var near = 0;
    for (var i = 0; i < shot.length; i += 4) {
      var ok = true;
      for (var c = 0; c < 3; c++) {
        final want = (colour >> (16 - 8 * c)) & 0xFF;
        if ((shot[i + c] - want).abs() > 40) ok = false;
      }
      if (ok) near++;
    }
    expect(near, greaterThan(4));
  });
}
