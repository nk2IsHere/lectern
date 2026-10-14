// A chore's transient `Scene: Location Info` (an attach for the cut) released
// at the chore's end: the agent is detached where the cut left it, not put
// back at its scene placement (Wilderness cs_firstHit: Jesse and Zombie01
// stay at the zombie's combat anchor, as the footage shows; INFERRED — the
// exe's flush of the erased key is untraced).
import 'package:test/test.dart';

import 'support/session_fixture.dart';

Map<String, Object?> _attach(String to, List<double> t) => {
  r'$type': 'LocationInfo',
  'mAttachmentAgent': to,
  'mAttachmentNode': {r'$sym': '0000000000000000'},
  'mInitialLocalTransform': {
    r'$type': 'Transform',
    'mRot': [0.0, 0.0, 0.0, 1.0],
    'mTrans': t,
  },
};

void main() {
  test('a released transient attach keeps the world transform', () {
    final f = SessionFixture();
    addTearDown(f.close);
    final s = f.session;
    final other = s.scenes.findAgent('Panel')!;
    final hero = s.scenes.findAgent('Hero')!;
    s.runtime.properties('Panel').applyChoreOutput(const {}, {
      'Scene: Location Info': _attach('Hero', [0.0, 0.0, 5.0]),
    });
    f.tick();
    expect(identical(other.parent, hero), isTrue);
    final (held, _) = other.world;
    expect([held.x, held.y, held.z], [1.0, 2.0, 8.0]);
    // The chore ends: nothing drives the key any more.
    s.runtime.properties('Panel').applyChoreOutput(const {}, const {});
    f.tick();
    expect(other.parent, isNull);
    final (after, _) = other.world;
    expect([after.x, after.y, after.z], [1.0, 2.0, 8.0]);
  });
}
