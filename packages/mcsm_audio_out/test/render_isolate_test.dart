import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_audio_out/mcsm_audio_out.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

final slice =
    Platform.environment['MCSM_SLICE'] ??
    convertedSlice('adv_forestTreehouse', season: 's1');

void main() {
  final skip = !(overlayGameFile(slice, 'manifest.json') != null);

  test('the render isolate plays a slice event and a voice line through the '
      'mixer', () async {
    final r = await SliceRenderIsolate.spawn(slice);
    addTearDown(r.dispose);
    final problems = <String>[];
    r.problems.listen(problems.add);
    r.command(
      const StartEvent(
        1,
        'event:/Common/Com SFX/Telltale custom SFX/Sword/sfx_sword_Wood_Hit_multi',
      ),
      at: 0,
    );
    r.command(
      startChannel(2, 'event:/Langs/Character 2D', voice: '367345665.mp3'),
      at: 4800,
    );
    final blocks = <Float32List>[];
    final sub = r.blocks.listen(blocks.add);
    for (var i = 0; i < 50; i++) {
      r.render(960);
    }
    while (blocks.length < 50) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await sub.cancel();
    var peak = 0.0;
    for (final b in blocks) {
      for (final v in b) {
        expect(v.isFinite, isTrue);
        peak = math.max(peak, v.abs());
      }
    }
    expect(peak, greaterThan(0.01));
    expect(problems, isEmpty);
  }, skip: skip);

  test('dispose waits for the isolate to exit and closes the ports first: '
      'a reply still in flight never reaches a closed stream', () async {
    final r = await SliceRenderIsolate.spawn(slice);
    final errors = <Object>[];
    await runZonedGuarded(() async {
      // Ask for work, then dispose at once: its replies may still arrive.
      for (var i = 0; i < 20; i++) {
        r.render(960);
      }
      // Await it when dispose is asynchronous (the contract under test).
      final Object? done = (r as dynamic).dispose();
      if (done is Future) await done;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }, (e, _) => errors.add(e));
    expect(errors, isEmpty);
  }, skip: skip);
}
