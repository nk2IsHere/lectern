@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import '../tool/oracle_events/bridge_log.dart';
import '../tool/oracle_events/compare.dart';

/// The treasure room from its debug start through the first choice and
/// past it: the recorded route replayed with the audio bridge, against the
/// exe's event log of the same start (formats/s2/chores.md,
/// formats/s2/sound-frame.md, areas/s2.md "Playback"). The reference holds `route.jsonl` (debug_run.dart
/// --choose=1) and `oracle_events.jsonl`.
void main() {
  final slice =
      Platform.environment['MCSM_S2_SLICE'] ??
      mcsmPath('converted/s2/slices/adv_orderHallTreasureRoom201');
  final ref =
      Platform.environment['MCSM_S2C_REF'] ?? mcsmPath('reference/s2c/current');
  final manifest = File('$slice/manifest.json');
  final skip = !manifest.existsSync()
      ? 'no S2 slice at $slice'
      : !manifest.readAsStringSync().contains('ui_dialog.scene')
      ? 'the S2 slice lacks the added scenes (--add-scenes)'
      : !File('$ref/oracle_events.jsonl').existsSync()
      ? 'no S2c reference at $ref'
      : false;

  test('chores, subtitles, voices and sounds land on the exe\'s frames', () {
    final replay = InputReplay.file('$ref/route.jsonl');
    late final GameSession g;
    g = GameSession(slice, time: () => replay.seed + g.clock.floor());
    replay.bootWindow(g);
    bootStart(g, replay.start!);
    final audio = SliceAudio.load(slice);
    final bridge = AudioBridge(
      g.runtime,
      audio.banks,
      BridgeLog(g.runtime.log),
      symbols: audio.symbols,
      agentLive: (a) => g.scenes.findAgent(a)?.alive ?? false,
      entryLive: g.scenes.isLive,
      scenes: GameAudioScenes(g),
    );
    while (true) {
      final dt = replay.beforeTick(g);
      if (dt == null) break;
      g.tick(dt);
      bridge.update();
    }
    const anchor = 'env_orderHallTreasureRoom_intro_cs_Enter_1.chore';
    final names =
        (jsonDecode(File('$slice/audio/events.json').readAsStringSync()) as Map)
            .cast<String, String>();
    final oracle = oracleEvents(
      readJsonLines('$ref/oracle_events.jsonl'),
      anchor,
      names,
    );
    final port = portEvents(g.runtime.log.lines, anchor);
    // The exe's log ends 15 s of wall clock after the click.
    final until = oracle.last.t - 0.05;
    final reports = compareLogs(oracle, port, until: until);
    // Every kind but those the harness can't see whole (chore ends, sound
    // and voice stops), and the one open difference: the footsteps at the
    // intro chore's cut, which the exe plays for Axel seven frames later and
    // not for Jesse (areas/s2.md, "Open items").
    bool cutStep(LogEvent e) =>
        e.kind == 'sound_start' &&
        e.name.contains('/Footsteps/') &&
        e.t > 32.2 &&
        e.t < 32.7;
    for (final r in reports) {
      if (informationalKinds.contains(r.kind)) continue;
      r.onlyOracle.removeWhere(cutStep);
      r.onlyPort.removeWhere(cutStep);
      r.matched.removeWhere((m) => cutStep(m.$1));
      // The scenes close only past the log's end.
      if (r.kind != 'scene_close') {
        expect(r.matched, isNotEmpty, reason: r.kind);
      }
      expect(r.onlyOracle, isEmpty, reason: '${r.kind}: exe only');
      expect(r.onlyPort, isEmpty, reason: '${r.kind}: port only');
      expect(r.late(1 / 60), isEmpty, reason: '${r.kind}: off by a frame');
    }
  }, skip: skip);
}
