@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_audio_out/mcsm_audio_out.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

/// The native mixer plays a sound that a mod borrows from another episode.
void main() {
  final slice = convertedSlice('ep105_male');
  const event = 'event:/101/101 SFX/02_env_forestStage/sfx_JesseBow_Shoot';
  late Directory player;
  setUp(() => player = Directory.systemTemp.createTempSync('borrowed_banks'));
  tearDown(() {
    PlayerMods.root = null;
    SliceOverlays.forgetAll();
    player.deleteSync(recursive: true);
  });

  double loudest() {
    final audio = SliceAudio.load(slice);
    final engine = sliceNativeEngine(audio, slice: slice);
    addTearDown(engine.dispose);
    engine.apply(const StartEvent(1, event));
    var top = 0.0;
    for (final v in engine.render(48000)) {
      if (v.abs() > top) top = v.abs();
    }
    return top;
  }

  test("Jesse's bow is heard in Ep105 with the mod alone", () {
    expect(loudest(), 0);
    PlayerMods.root = player.path;
    expect(loudest(), greaterThan(0.1));
  }, skip: SliceOverlays.playable(slice) ? false : 'no slice');
}
