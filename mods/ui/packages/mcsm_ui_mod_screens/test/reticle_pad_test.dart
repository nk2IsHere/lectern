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

/// The button's place in a 1280 by 720 view: between the verb's icon and
/// its pill, right of the verb's place.
const _w = 1280, _x0 = 700, _x1 = 740, _y0 = 315, _y1 = 345;

/// The texels of the button's place in [px].
Iterable<int> _place(Uint8List px) sync* {
  for (var y = _y0; y < _y1; y++) {
    for (var x = _x0; x < _x1; x++) {
      yield (y * _w + x) * 4;
    }
  }
}

/// The most saturated colour of the picture [px], as 0xRRGGBB.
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

/// The texels of [px] at the button's place within 40 of [colour] in each
/// channel.
int _near(Uint8List px, int colour) => _place(px).where((i) {
  for (var c = 0; c < 3; c++) {
    final want = (colour >> (16 - 8 * c)) & 0xFF;
    if ((px[i + c] - want).abs() > 40) return false;
  }
  return true;
}).length;

void main() {
  registerUiModScreens();
  tearDown(() {
    UiActiveInput.prompts = null;
    UiActiveInput.use(pad: false);
  });
  testWidgets("S1's verb shows its face button on a pad, in the pad's "
      'style', (tester) async {
    final root = _seasonTwo();
    if (root == null) {
      markTestSkipped('no S2 season in the data folder');
      return;
    }
    final kit = await loadKit(tester, root);
    Future<Uint8List> render({
      required bool pad,
      UiPadStyle style = UiPadStyle.xbox,
    }) async {
      UiActiveInput.prompts = style;
      UiActiveInput.use(pad: pad);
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
      await shoot(tester, kit, 'reticle', page());
      // The meshes, the textures and the pictures of the pad's style load
      // outside the fake clock.
      for (var i = 0; i < 15; i++) {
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
    final xbox = await render(pad: true);
    final playStation = await render(pad: true, style: UiPadStyle.playStation);
    // The button draws at its place.
    final changed = _place(
      mouse,
    ).where((i) => mouse[i] != xbox[i] || mouse[i + 1] != xbox[i + 1]);
    expect(changed.length, greaterThan(40));
    // A PlayStation pad's triangle shows in its glyph's colour, where the
    // Xbox Y shows none of it.
    final triangle = (await tester.runAsync(() async {
      final png = File(
        '../../s2/textures/pad_ps_triangle.png',
      ).readAsBytesSync();
      final frame = await (await ui.instantiateImageCodec(png)).getNextFrame();
      final b = await frame.image.toByteData();
      return b!.buffer.asUint8List();
    }))!;
    final colour = _colourOf(triangle);
    expect(_near(playStation, colour), greaterThan(4));
    expect(_near(xbox, colour), 0);
  });
}
