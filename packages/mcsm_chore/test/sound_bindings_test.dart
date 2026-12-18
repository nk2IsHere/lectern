// The voice and sound resources from their clocks against a walk over the
// playing chores, which give the same bindings in the same order.
import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

import 'support/engine_fixture.dart';

/// The walk of the engine's events and the audio bridge, by root, agent and
/// resource, each nested chore's resources first once its own resource is
/// updated.
List<ResourceBinding> _walk(ChoreEngine e) {
  final out = <ResourceBinding>[];
  void walk(ChoreInst ci) {
    for (final ai in ci.agents) {
      for (final b in ai.bindings) {
        if (b.nested case final n? when b.updated) walk(n);
        if (!b.updated) continue;
        if (b.resource.kind
            case ResourceKind.languageRes ||
                ResourceKind.soundEvent ||
                ResourceKind.soundSnapshot) {
          out.add(b);
        }
      }
    }
  }

  for (final r in e.playing) {
    walk(r);
  }
  return out;
}

/// [_walk] of root [root] alone.
List<ResourceBinding> _walkOf(ChoreInst root) {
  final out = <ResourceBinding>[];
  void walk(ChoreInst ci) {
    for (final ai in ci.agents) {
      for (final b in ai.bindings) {
        if (b.nested case final n? when b.updated) walk(n);
        if (!b.updated) continue;
        if (b.resource.kind
            case ResourceKind.languageRes ||
                ResourceKind.soundEvent ||
                ResourceKind.soundSnapshot) {
          out.add(b);
        }
      }
    }
  }

  walk(root);
  return out;
}

Map<String, Object?> _sound(String name, double at) => resource(
  resName: name,
  typeCrc: TypeCrc.soundEvent,
  resLength: 1,
  blocks: [(at, at + 0.5)],
);

void main() {
  useSliceFixture();

  test('the sound clocks give the walk\'s bindings in its order', () {
    final inner = chore(
      'inner.chore',
      2,
      [_sound('aaaa000000000011', 0), _sound('aaaa000000000012', 0.5)],
      [
        ('default', [0, 1]),
      ],
    );
    for (final name in ['a', 'b', 'c']) {
      fx.chore(
        '$name.chore',
        chore(
          '$name.chore',
          4,
          [
            _sound('aaaa000000000001', 0),
            resource(
              resName: '2222222222222222',
              typeCrc: TypeCrc.chore,
              resLength: 2,
              embedded: true,
              embeddedChore: inner,
            ),
            _sound('aaaa000000000002', 1),
          ],
          [
            ('Reuben', [2, 1, 0]),
            ('Jesse', [0, 1]),
          ],
        ),
      );
    }
    final e = engine()..play('a.chore');
    e.advance(1 / 30);
    e.evaluate();
    e.play('b.chore');
    e.advance(1 / 30);
    e.evaluate();
    e.play('c.chore');
    e.advance(1 / 30);
    e.evaluate();
    final walked = _walk(e);
    expect(walked, hasLength(3 * 7));
    expect(e.soundBindings(), walked);
    // A chore that leaves and one played after it.
    e.playing.first.controller.kill();
    e.play('a.chore');
    e.advance(1 / 30);
    e.evaluate();
    expect(e.soundBindings(), _walk(e));
    // Two chores that leave after the controller pass, the later one first.
    final gone = [e.playing.elementAt(1), e.playing.first];
    final goneWalk = [for (final r in gone) ..._walkOf(r)];
    for (final r in gone) {
      r.controller.kill();
    }
    expect(e.soundBindingsOf(gone), goneWalk);
  });
}
