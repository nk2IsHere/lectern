// A duster pass's read-back as a route keeps it (formats/port/route.md
// "Host changes"): the sim records the words it takes as a host change, a
// new recording says so in its header, and the replay gives the session the
// recorded words, not its renderer's.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

void main() {
  test("the sim records the dust it takes; the change's JSON holds it", () {
    final f = SessionFixture();
    addTearDown(f.close);
    final changes = <Object>[];
    f.session.onHostChange = (c) => changes.add(c.toJson());
    final words = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]);
    applyInput(f.session, [DusterOp('adv_x.scene', 'light_a', 2, words, 41)]);
    expect(changes, [
      {
        'dust': ['adv_x.scene', 'light_a', 2, 41, base64Encode(words)],
      },
    ]);
    // The replay makes it again (no Enlighten scene open: nothing to light,
    // and it records itself as the original did).
    changes.clear();
    HostChange.apply(
      f.session,
      jsonDecode(
        jsonEncode({
          'dust': ['adv_x.scene', 'light_a', 2, 41, base64Encode(words)],
        }),
      ),
    );
    expect(changes, hasLength(1));
  });

  test("a player's recording says in its header its frames carry the dust", () {
    final f = SessionFixture();
    addTearDown(f.close);
    final rec = InputRecorder(f.session, seed: fixedTimeSeed, dusters: true);
    final replay = InputReplay.lines(rec.lines);
    expect(replay.recordsDust, isTrue);
    rec.detach();
    final old = InputReplay.lines([
      jsonEncode({'mcsmRoute': 1, 'seed': fixedTimeSeed}),
    ]);
    expect(old.recordsDust, isFalse);
  });

  test('a result with the words of the last one keeps no words; the replay '
      'gives the words again', () {
    final a = SessionFixture();
    addTearDown(a.close);
    final rec = InputRecorder(a.session, seed: fixedTimeSeed, dusters: true);
    final w1 = Uint8List.fromList([1, 2, 3, 4]);
    final w2 = Uint8List.fromList([5, 6, 7, 8]);
    final sent = [w1, w1, w2, w1, w1];
    for (final (i, w) in sent.indexed) {
      applyInput(a.session, [
        DusterOp('adv_x.scene', 'light_a', 2, Uint8List.fromList(w), 40 + i),
      ]);
      a.session.tick(1 / 60);
    }
    final kept = [
      for (final l in rec.lines.skip(1))
        ((jsonDecode(l) as Map)['host'] as List).single['dust'] as List,
    ];
    expect([for (final d in kept) d.length], [5, 4, 5, 5, 4]);
    expect(kept[1], ['adv_x.scene', 'light_a', 2, 41]);

    List<Uint8List?> replay(int from) {
      final b = SessionFixture();
      addTearDown(b.close);
      final got = <Uint8List?>[];
      b.session.onHostChange = (c) => got.add(c.words);
      final r = InputReplay.lines(rec.lines);
      if (from > 0) r.skipTo(from);
      for (var dt = r.beforeTick(b.session); dt != null;) {
        b.session.tick(dt);
        dt = r.beforeTick(b.session);
      }
      return got;
    }

    expect(replay(0), sent);
    expect(replay(1), sent.skip(1));
    expect(replay(4), [w1]);
  });

  test('a recorder with a file keeps constant memory over many frames of '
      'the same result', () {
    final dir = Directory.systemTemp.createTempSync('route');
    addTearDown(() => dir.deleteSync(recursive: true));
    final f = SessionFixture();
    addTearDown(f.close);
    final rec = InputRecorder(f.session, seed: fixedTimeSeed, dusters: true)
      ..recordTo('${dir.path}/route.jsonl');
    final words = Uint8List(4096);
    var most = 0;
    const frames = 20000;
    for (var i = 0; i < frames; i++) {
      applyInput(f.session, [DusterOp('adv_x.scene', 'light_a', 0, words, i)]);
      f.session.tick(1 / 120);
      if (rec.linesInMemory > most) most = rec.linesInMemory;
    }
    rec.close();
    expect(rec.frames, frames);
    expect(most, lessThanOrEqualTo(120));
    // The words once, then a line of about a hundred bytes a frame.
    expect(
      File('${dir.path}/route.jsonl').lengthSync(),
      lessThan(4096 * 2 + frames * 120),
    );
  });
}
