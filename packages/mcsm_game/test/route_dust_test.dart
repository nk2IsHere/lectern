// A duster pass's read-back as a route keeps it (formats/port/route.md
// "Host changes"): the sim records the words it takes as a host change, a
// new recording says so in its header, and the replay gives the session the
// recorded words, not its renderer's.
import 'dart:convert';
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
}
