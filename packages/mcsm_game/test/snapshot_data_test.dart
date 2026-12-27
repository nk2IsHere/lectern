@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show SliceOverlays;
import 'package:test/test.dart';

import '../tool/snap_diff.dart';
import 'support/slice.dart';

/// A game restored from a snapshot plays on exactly as the game it was taken
/// from. A field a codec misses shows here as a different log, placement or
/// re-snapshot.
void main() {
  // The game as the slicer made it: the live folder's mods (ui.yml) left out.
  setUpAll(() => SliceOverlays.pointers = false);
  const script = '''[
    {"at": 163.5, "aim": "obj_chestForestStageTreehouseB"},
    {"at": 164.0, "aim": "ui_reticle_icon1"},
    {"at": 164.3, "key": "0x1080"},
    {"at": 172.5, "hold": ["0x41", 1.2]}
  ]''';

  List<String> logFrom(GameSession s, double t0) => [
    for (final l in s.runtime.log.lines)
      if ((l['t'] as num? ?? 0) > t0 + 1e-9) jsonEncode(l),
  ];

  test('a restored treehouse run plays on as the original', () {
    const seed = 4321;
    final a = GameSession(slicePath, log: (_) {}, time: () => seed)
      ..boot()
      ..controls.focused = true;
    final rec = InputRecorder(a, seed: seed);
    final runner = InputScriptRunner(a, InputScript.parse(script));
    final reg = gameSnapRegistry();
    // Mid-cutscene (the opening), mid-dialog (the first choices), free
    // walk (before the chest).
    const at = [20.0, 75.0, 150.0];
    final taken = <(double, int, int, Uint8List)>[];
    const dts = [1 / 60, 1 / 30, 0.021];
    var i = 0;
    while (a.runtime.time < 178) {
      runner.beforeTick();
      a.tick(dts[i++ % dts.length]);
      if (taken.length < at.length && a.runtime.time >= at[taken.length]) {
        taken.add((
          a.runtime.time,
          rec.frames,
          rec.routeHash,
          a.writeSnapshot(reg),
        ));
      }
    }
    final lines = rec.toJsonLines();
    final jesse = a.scenes.findAgent('Jesse')!.world.$1;
    for (final (t, frames, hash, body) in taken) {
      final b = GameSession(slicePath, log: (_) {}, time: () => seed);
      b.readSnapshot(reg, body);
      expect(b.runtime.time, t);
      // The restored game's own snapshot is the same bytes.
      expect(b.writeSnapshot(reg), body, reason: 'snapshot at $t');
      final replay = InputReplay.parse(lines);
      expect(replay.hashAt(frames), hash);
      replay.skipTo(frames);
      while (true) {
        final dt = replay.beforeTick(b);
        if (dt == null) break;
        b.tick(dt);
      }
      expect(b.frame, a.frame);
      expect(b.runtime.time, a.runtime.time);
      expect(logFrom(b, t), logFrom(a, t), reason: 'log after $t');
      final p = b.scenes.findAgent('Jesse')!.world.$1;
      expect([p.x, p.y, p.z], [jesse.x, jesse.y, jesse.z]);
    }
    expect(logFrom(a, 150).join(), contains('use_chestB'));
  }, skip: sliceSkip);

  test('a restored session keeps the live object graph', () {
    // Field by field and object by object (snap_diff): a value the live
    // session shares between two places (a choice's presentation keys and
    // the dialog's own) is one object after a restore too.
    const seed = 4321;
    // One log function for both (the slice keeps it).
    void quiet(String _) {}
    int clock() => seed;
    final a = GameSession(slicePath, log: quiet, time: clock)
      ..boot()
      ..controls.focused = true;
    final runner = InputScriptRunner(a, InputScript.parse(script));
    final reg = gameSnapRegistry();
    var checked = 0;
    for (final t in [75.0, 150.0]) {
      while (a.runtime.time < t) {
        runner.beforeTick();
        a.tick(1 / 60);
      }
      final lua = luaSnapCounters(), serial = GameAgent.nextSerial;
      final b = GameSession(slicePath, log: quiet, time: clock)
        ..readSnapshot(reg, a.writeSnapshot(reg));
      luaRestoreCounters(lua);
      GameAgent.nextSerial = serial;
      // The clocks of the live session's bindings are in its chore store.
      a.runtime.engine.releaseClocks();
      expect(
        deepDiff(a, b, rules: snapDiffRules),
        isEmpty,
        reason: 'restored at $t',
      );
      // The place at which the first script began goes with the snapshot.
      expect(b.events.marks, a.events.marks);
      expect(b.events.marks, isNotEmpty);
      checked++;
    }
    expect(checked, 2);
  }, skip: sliceSkip);

  test('snapshot files: header, schedule and pruning', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_snap');
    addTearDown(() => dir.deleteSync(recursive: true));
    final body = Uint8List.fromList(List.generate(1000, (i) => i & 0xff));
    for (final (frames, t) in [
      (5, 5.0),
      (200, 200.0),
      (250, 250.0),
      (950, 950.0),
      (1500, 1500.0),
    ]) {
      gameSnapshots.writeSync('${dir.path}/${snapshotFileName(frames)}', {
        'format': gameSnapshots.name,
        'version': gameSnapshotVersion,
        'frames': frames,
        'time': t,
        'routeHash': routeHashText(frames == 5 ? -0x123456789abcdef : 1),
        'logLines': 0,
        'logKept': 0,
      }, body);
    }
    final all = GameSnapshot.list(dir.path);
    expect([for (final s in all) s.frames], [5, 200, 250, 950, 1500]);
    expect(all.first.body(), body);
    // A negative 64-bit hash comes back as it was.
    expect(all.first.routeHash, -0x123456789abcdef);
    expect(all[1].routeHash, 1);
    // The last 600 s stay; before that the latest of each 300 s.
    gameSnapshots.prune(dir.path, now: 1500);
    expect(
      [for (final s in GameSnapshot.list(dir.path)) s.frames],
      [250, 950, 1500],
    );
  });
}
