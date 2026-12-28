// Renders screens of the kit with the S2 season's assets into PNGs, for a
// look beside the shipped game's frames.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

/// The S2 season's overlay, or null when the data folder lacks it.
String? seasonTwo() {
  try {
    final d = '${gameDir()}/s2';
    return File('$d/s2.zip').existsSync() || Directory('$d/fonts').existsSync()
        ? d
        : null;
  } on StateError {
    return null;
  }
}

/// The kit over the S2 season's assets, loaded outside the fake clock.
Future<UiKit> loadKit(WidgetTester tester, String root) async =>
    (await tester.runAsync(
      () async => UiKit(
        await UiAssets.load(
          root,
          textures: [
            ...UiSkin.textures,
            ...uiPadGlyphTextures,
            'ui_carouselDisplay_imageEpisode1',
          ],
          // The UI mod's glyphs that S2 lacks.
          fallbacks: ['../../mods/ui/s2'],
        ),
      ),
    ))!;

/// Pumps [child] in a [UiView] of [size] and, when `MCSM_UI_SHOTS` names a
/// folder, writes the frame there as `<name>.png`.
Future<void> shoot(
  WidgetTester tester,
  UiKit kit,
  String name,
  Widget child, {
  Size size = const Size(1280, 720),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  final key = _last = GlobalKey();
  await tester.pumpWidget(
    WidgetsApp(
      color: const Color(0xFF000000),
      builder: (_, _) => RepaintBoundary(
        key: key,
        child: UiActiveInputScope(
          child: UiTheme(kit: kit, child: child),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await shootAgain(tester, name);
}

GlobalKey? _last;

/// Writes the frame of the last [shoot] as it shows now, as [shoot] does.
Future<void> shootAgain(WidgetTester tester, String name) async {
  final key = _last!;
  await tester.pump(const Duration(milliseconds: 300));
  final out = Platform.environment['MCSM_UI_SHOTS'];
  if (out == null || out.isEmpty) return;
  await tester.runAsync(() async {
    final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await b.toImage();
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory(out).createSync(recursive: true);
    File('$out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}
