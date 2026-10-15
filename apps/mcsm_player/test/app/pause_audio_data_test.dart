@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_player/src/sim/sim_host.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

final _slice =
    Platform.environment['MCSM_SLICE'] ??
    mcsmPath('converted/s1/slices/adv_forestTreehouse');

class _Recorder implements AudioSink {
  final log = <(double?, AudioCommand)>[];
  @override
  void command(AudioCommand c, {double? at}) => log.add((at, c));
}

/// research/2026-10-13/REPORT-pause-audio.md on the real pause menu: the
/// treehouse music pauses under it (time scale 0, hidden), the menu's own
/// music plays, and closing resumes the treehouse music in place.
void main() {
  final skip = File('$_slice/manifest.json').existsSync()
      ? false
      : 'no slice at $_slice';

  test('Escape in free walk pauses the scene music; Escape again resumes '
      'it', () {
    final s = GameSession(_slice, log: (_) {}, time: () => 0)
      ..boot()
      ..focused = true;
    final audio = SliceAudio.load(_slice);
    final r = _Recorder();
    final bridge = AudioBridge(
      s.runtime,
      audio.banks,
      r,
      symbols: audio.symbols,
      agentLive: (n) => s.scenes.findAgent(n)?.alive ?? false,
      scenes: GameAudioScenes(s),
    );
    for (var i = 0; i < 4900; i++) {
      s.tick();
      bridge.update();
    }
    final runner = InputScriptRunner(
      s,
      InputScript.parse('''[
        {"at": 163.5, "key": "0x1b"},
        {"at": 168.0, "key": "0x1b"}
      ]'''),
    );
    final starts = {
      for (final (_, c) in r.log)
        if (c is StartEvent) c.id: c.path,
    };
    final treehouse = starts.entries
        .where((e) => e.value.contains('usic'))
        .map((e) => e.key)
        .toSet();
    expect(treehouse, isNotEmpty, reason: 'music playing in free walk');
    final mark = r.log.length;
    while (s.runtime.time < 172) {
      runner.beforeTick();
      s.tick();
      bridge.update();
    }
    final after = r.log.sublist(mark).map((e) => e.$2).toList();
    final paused = [
      for (final c in after)
        if (c is SetPaused && treehouse.contains(c.id)) c.paused,
    ];
    expect(paused, [true, false]);
    expect(
      after.whereType<StopChannel>().where((c) => treehouse.contains(c.id)),
      isEmpty,
    );
    final menuMusic = [
      for (final c in after)
        if (c is StartEvent && !treehouse.contains(c.id)) c.path,
    ];
    expect(menuMusic, isNotEmpty, reason: 'the pause menu music starts');
  }, skip: skip);
}
