@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import '../tool/oracle_events/bridge_log.dart';

/// An S2 session restored from a snapshot plays on exactly as the one it was
/// taken from, with the audio bridge: the treasure room's recorded route of
/// its reference run, restored mid-intro while style transitions run, at the
/// first choice and after the click. A field S2 adds that a codec misses
/// shows here as a different log or re-snapshot.
void main() {
  final slice =
      Platform.environment['MCSM_S2_SLICE'] ??
      convertedSlice('adv_orderHallTreasureRoom201', season: 's2');
  final ref =
      Platform.environment['MCSM_S2C_REF'] ?? mcsmPath('reference/s2c/current');
  final manifest = overlayGameFile(slice, 'manifest.json');
  final skip = manifest == null
      ? 'no S2 slice at $slice'
      : !File('$ref/route.jsonl').existsSync()
      ? 'no S2c reference at $ref'
      : false;

  test('a restored treasure room plays on as the original', () {
    final audio = SliceAudio.load(slice);
    final reg = gameSnapRegistry(extra: registerBridgeSnap);
    final lines = File('$ref/route.jsonl').readAsStringSync();

    (GameSession, AudioBridge, BridgeLog) make(InputReplay replay) {
      late final GameSession g;
      g = GameSession(slice, time: () => replay.seed + g.clock.floor());
      replay.bootWindow(g);
      final log = BridgeLog(g.runtime.log);
      final bridge = AudioBridge(
        g.runtime,
        audio.banks,
        log,
        symbols: audio.symbols,
        agentLive: (a) => g.scenes.findAgent(a)?.alive ?? false,
        entryLive: g.scenes.isLive,
        entrySerial: g.scenes.serialOf,
        scenes: GameAudioScenes(g),
      );
      return (g, bridge, log);
    }

    List<String> logFrom(GameSession s, double t0) => [
      for (final l in s.runtime.log.lines)
        if ((l['t'] as num? ?? 0) > t0 + 1e-9) jsonEncode(l),
    ];

    final replayA = InputReplay.parse(lines);
    final (a, bridgeA, logA) = make(replayA);
    bootStart(a, replayA.start!);
    // Mid-intro (style transitions running), at the first choice, after the
    // click.
    const at = [9.0, 32.6, 36.5];
    final taken = <(double, int, Uint8List, Map<int, String>)>[];
    var frames = 0;
    while (true) {
      final dt = replayA.beforeTick(a);
      if (dt == null) break;
      a.tick(dt);
      bridgeA.update();
      frames++;
      if (taken.length < at.length && a.runtime.time >= at[taken.length]) {
        taken.add((
          a.runtime.time,
          frames,
          a.writeSnapshot(reg, tail: bridgeA),
          Map.of(logA.paths),
        ));
      }
    }
    expect(taken, hasLength(at.length));
    for (final (t, n, body, paths) in taken) {
      final replayB = InputReplay.parse(lines);
      final (b, bridgeB, logB) = make(replayB);
      final tail = b.readSnapshot(reg, body);
      expect(tail.read(bridgeB, env: {AudioBridge: bridgeB}), isTrue);
      logB.paths.addAll(paths);
      expect(b.runtime.time, t);
      expect(b.writeSnapshot(reg, tail: bridgeB), body, reason: 'at $t');
      replayB.skipTo(n);
      while (true) {
        final dt = replayB.beforeTick(b);
        if (dt == null) break;
        b.tick(dt);
        bridgeB.update();
      }
      expect(b.runtime.time, a.runtime.time);
      expect(logFrom(b, t), logFrom(a, t), reason: 'log after $t');
    }
  }, skip: skip);
}
