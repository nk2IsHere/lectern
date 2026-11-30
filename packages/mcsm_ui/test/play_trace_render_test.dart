// Renders play screens from a UI trace (packages/mcsm_game/tool/ui_trace.dart)
// to PNG files, for side-by-sides with the shipped UI's frames. Runs only
// with PLAY_TRACE set:
//
//   PLAY_TRACE=<trace.jsonl> PLAY_AT=<t>,<t>… PLAY_OUT=<dir>
//   PLAY_LOOK=<S2 overlay> [PLAY_SIZE=1920x1080]
//   flutter test test/play_trace_render_test.dart
//
// Each time gives `<dir>/play_<t>.png`: the screens as the last trace line
// at or before that time left them, over a grey ground. With one time,
// PLAY_BG=<frame.png> draws them over that frame, and PLAY_REF=<frame.png>
// puts that frame on the left: a side-by-side of the shipped UI and this.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

void main() {
  final env = Platform.environment;
  final trace = env['PLAY_TRACE'];
  testWidgets('renders the trace', skip: trace == null, (tester) async {
    final out = Directory(env['PLAY_OUT'] ?? 'play_out')
      ..createSync(recursive: true);
    final lookRoot = env['PLAY_LOOK']!;
    // The test's own font draws boxes; a system font shows the texts.
    final font = File('/System/Library/Fonts/Supplemental/Arial.ttf');
    if (font.existsSync()) {
      await tester.runAsync(() async {
        final loader = FontLoader('PlayText')
          ..addFont(Future.value(ByteData.sublistView(font.readAsBytesSync())));
        await loader.load();
      });
      SceneScreenPainter.textFamily = 'PlayText';
    }
    // The kit's bitmap fonts draw the mirrored screens' texts.
    final kit = await tester.runAsync(
      () async => UiKit(await UiAssets.load(lookRoot)),
    );
    final dims = (env['PLAY_SIZE'] ?? '1920x1080').split('x');
    final size = Size(double.parse(dims[0]), double.parse(dims[1]));
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final lines = [
      for (final l in File(trace!).readAsLinesSync())
        if (l.startsWith('{')) jsonDecode(l) as Map<String, Object?>,
    ]..removeWhere((l) => l['screen'] == null);
    for (final at in (env['PLAY_AT'] ?? '').split(',')) {
      final t = double.tryParse(at);
      if (t == null) continue;
      // The model as the trace left it at t: each screen's last line.
      final model = UiModel();
      final last = <String, Map<String, Object?>>{};
      for (final l in lines) {
        if ((l['t']! as num) > t) break;
        last[l['screen']! as String] = l;
      }
      final meshes = <String>{}, textures = <String>{};
      for (final l in last.values) {
        final screen = l['screen']! as String;
        if (l['open'] == true) model.open(screen);
        for (final MapEntry(:key, :value)
            in (l['items']! as Map<String, Object?>).entries) {
          for (final MapEntry(key: k, value: v)
              in (value! as Map<String, Object?>).entries) {
            model.set(screen, key, k, v is num ? v.toDouble() : v);
            if (k == 'mesh' && v is String) meshes.add(v);
            if (k.startsWith('tex.') && v is String && v.isNotEmpty) {
              textures.add(v);
            }
          }
        }
      }
      final replica = UiReplica()..apply(model.takeDelta()!);
      // An S1 mesh draws as the S2 mesh that stands for it.
      meshes.addAll([
        for (final m in meshes.toList())
          ?lookMeshes[PlayAssets.lowerOf(PlayAssets.stemOf(m))],
      ]);
      await tester.runAsync(() async {
        await PlayAssets.of([
          lookRoot,
        ]).preload(meshes: meshes, textures: textures);
        for (final l in last.values) {
          final season = (l['items']! as Map)['scene']?['season'];
          if (season is! String) continue;
          final own =
              '${lookRoot.substring(0, lookRoot.lastIndexOf('/'))}/$season';
          await PlayAssets.of([own]).preload(meshes: meshes);
        }
      });
      final key = GlobalKey();
      ui.Image? bg, ref;
      await tester.runAsync(() async {
        bg = await _image(env['PLAY_BG']);
        ref = await _image(env['PLAY_REF']);
      });
      Widget frame(ui.Image? i) => i == null
          ? const SizedBox.shrink()
          : RawImage(image: i, fit: BoxFit.fill);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: RepaintBoundary(
              key: key,
              child: SizedBox.fromSize(
                size: size,
                child: ColoredBox(
                  color: const Color(0xFF606060),
                  child: Stack(
                    children: [
                      Positioned.fill(child: frame(bg)),
                      Positioned.fill(
                        child: UiLayer(
                          ui: replica,
                          kit: ValueNotifier(kit!),
                          screenOf: (s) => Offset.zero & s,
                          post: (_) {},
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        var image = await boundary.toImage();
        if (ref case final r?) image = _beside(r, image);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File(
          '${out.path}/play_${t.toStringAsFixed(2)}.png',
        ).writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
  });
}

Future<ui.Image?> _image(String? path) async {
  if (path == null) return null;
  final codec = await ui.instantiateImageCodec(File(path).readAsBytesSync());
  return (await codec.getNextFrame()).image;
}

/// [a] and [b] beside each other, each at [b]'s size.
ui.Image _beside(ui.Image a, ui.Image b) {
  final w = b.width.toDouble(), h = b.height.toDouble();
  final rec = ui.PictureRecorder();
  Canvas(rec)
    ..drawImageRect(
      a,
      Rect.fromLTWH(0, 0, a.width.toDouble(), a.height.toDouble()),
      Rect.fromLTWH(0, 0, w, h),
      Paint(),
    )
    ..drawImage(b, Offset(w, 0), Paint());
  return rec.endRecording().toImageSync(b.width * 2, b.height);
}
