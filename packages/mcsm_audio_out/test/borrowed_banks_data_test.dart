@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_audio_out/mcsm_audio_out.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

/// The native mixer plays a sound that a mod borrows from another episode.
void main() {
  final slice = convertedSlice('ep103_male');
  const event = 'event:/102/102 SFX/04_env_magnusInterior/slimeCannon_Fire';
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

  test(
    "the slime cannon is heard in the recap of Ep103 with the mod alone",
    () {
      expect(loudest(), 0);
      PlayerMods.root = player.path;
      expect(loudest(), greaterThan(0.1));
    },
    skip: SliceOverlays.playable(slice) ? false : 'no slice',
  );
}
