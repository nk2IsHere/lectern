// The placement's replication (perf plan C2): a replica AgentWorld fed the
// sim world's deltas answers local, anchor, parentOf, pose and worldOf the
// same.
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  late SliceFixture fx;
  setUp(() {
    fx = SliceFixture();
    fx.json('manifest.json', {
      'agents': [
        {'name': 'adv_x.scene', 'kind': 'scene', 'skeleton': null},
        {
          'name': 'sword',
          'kind': 'mesh',
          'skeleton': null,
          'translation': [0.0, 0.0, 5.0],
          'rotation': [0.0, 0.0, 0.0, 1.0],
        },
        {
          'name': 'shield',
          'kind': 'mesh',
          'skeleton': null,
          'translation': [1.0, 0.0, 0.0],
          'rotation': [0.0, 0.0, 0.0, 1.0],
        },
      ],
    });
  });
  tearDown(() => fx.close());

  AgentState mover(Vector3 t) => AgentState(
    {'root': JointValue(Quaternion.identity(), t)},
    const {},
    JointValue(Quaternion.identity(), t),
  );

  void expectSame(AgentWorld a, AgentWorld b, List<String> agents) {
    for (final n in agents) {
      expect(b.local(n).translation.storage, a.local(n).translation.storage);
      expect(b.local(n).rotation.storage, a.local(n).rotation.storage);
      expect(
        b.anchor(n)?.translation.storage,
        a.anchor(n)?.translation.storage,
      );
      expect(b.parentOf(n), a.parentOf(n));
      expect(b.pose(n)?.keys, a.pose(n)?.keys);
      expect(b.worldOf(n).storage, a.worldOf(n).storage);
    }
  }

  test('moves, attachments and forgets replicate', () {
    final sim = AgentWorld(SliceIndex(fx.path));
    final replica = AgentWorld(SliceIndex(fx.path));
    final props = <String, Object?>{};
    Object? read(String a, String k) => a == 'shield' ? props[k] : null;
    WorldDelta delta() => sim.takeDelta(
      anchors: {
        for (final n in ['sword', 'shield']) n: sim.anchor(n),
      },
    );

    sim.update({'sword': mover(Vector3(4, 0, 4))}, read);
    replica.applyDelta(delta());
    expectSame(sim, replica, ['sword', 'shield']);

    props['Scene: Location Info'] = {
      'mAttachmentAgent': 'sword',
      'mAttachmentNode': {r'$sym': 'ffffffffffffffff'},
      'mInitialLocalTransform': {
        'mRot': [0.0, 0.0, 0.0, 1.0],
        'mTrans': [0.0, 1.0, 0.0],
      },
    };
    sim.update(
      {'sword': mover(Vector3(4, 0, 3))},
      read,
      propertyAgents: ['shield'],
    );
    expect(sim.parentOf('shield')?.agent, 'sword');
    replica.applyDelta(delta());
    expectSame(sim, replica, ['sword', 'shield']);

    sim.forget('sword');
    replica.applyDelta(delta());
    expectSame(sim, replica, ['sword', 'shield']);
  });

  test('nothing changed: an empty delta', () {
    final sim = AgentWorld(SliceIndex(fx.path));
    sim.update({'sword': mover(Vector3(4, 0, 4))}, (_, _) => null);
    sim.takeDelta(anchors: {'sword': sim.anchor('sword')});
    final d = sim.takeDelta(anchors: {'sword': sim.anchor('sword')});
    expect(d.isEmpty, isTrue);
  });
}
