import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart' show UserStore;
import 'package:mcsm_player/src/app/session/save_preview.dart';

void main() {
  test('the pick passes over dark samples and a fade, then takes a steady '
      'picture', () {
    final pick = PreviewPick();
    expect(pick.offer(0.0), isFalse);
    expect(pick.offer(0.01), isFalse);
    expect(pick.offer(0.2), isFalse);
    expect(pick.offer(0.35), isFalse);
    expect(pick.offer(0.36), isTrue);
  });

  test('a preview is fresh while it is at least as new as its bundle', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_store');
    addTearDown(() => dir.deleteSync(recursive: true));
    const bundle = '_saveslot1_autosave.bundle';
    final saved = File(UserStore.bundlePath(dir.path, bundle))
      ..createSync(recursive: true);
    expect(previewFresh(dir.path, bundle), isFalse);
    final preview = File(UserStore.previewPath(dir.path, bundle))
      ..createSync(recursive: true);
    final t = DateTime(2026, 12);
    saved.setLastModifiedSync(t);
    preview.setLastModifiedSync(t.add(const Duration(seconds: 1)));
    expect(previewFresh(dir.path, bundle), isTrue);
    saved.setLastModifiedSync(t.add(const Duration(seconds: 2)));
    expect(previewFresh(dir.path, bundle), isFalse);
  });

  test('a preview is the middle 16:9 of the screen at 480 by 270', () async {
    // A 21:9 screen, white in its middle 16:9 and black at its sides.
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder)
      ..drawRect(
        const ui.Rect.fromLTWH(0, 0, 2520, 1080),
        ui.Paint()..color = const ui.Color(0xFF000000),
      )
      ..drawRect(
        const ui.Rect.fromLTWH(300, 0, 1920, 1080),
        ui.Paint()..color = const ui.Color(0xFFFFFFFF),
      );
    final picture = recorder.endRecording();
    final source = picture.toImageSync(2520, 1080);
    final image = previewImage(
      source,
      const ui.Rect.fromLTWH(0, 0, 2520, 1080),
    );
    expect((image.width, image.height), (480, 270));
    expect(await previewLuma(image), closeTo(1, 0.01));
  });
}
