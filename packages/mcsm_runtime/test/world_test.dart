import 'dart:math' as math;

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
          'name': 'Jesse',
          'kind': 'character',
          'skeleton': 'skM1_jesse.skl',
          'translation': [1.0, 0.0, 0.0],
          'rotation': [0.0, 0.0, 0.0, 1.0],
        },
        {
          'name': 'sword',
          'kind': 'mesh',
          'skeleton': null,
          'translation': [0.0, 0.0, 5.0],
          'rotation': [0.0, 0.0, 0.0, 1.0],
        },
      ],
    });
  });
  tearDown(() => fx.close());

  AgentState mover(Vector3 t, [double w = 1, JointValue? add]) => AgentState(
    const {},
    const {},
    JointValue(Quaternion.identity(), t),
    w,
    add,
  );

  Object? noProps(String a, String k) => null;

  test('a partial mover moves the anchor toward the target each frame '
      '(0x7daf10): halfway, then halfway again', () {
    final w = AgentWorld(SliceIndex(fx.path));
    w.update({'sword': mover(Vector3(4, 0, 4), 0.5)}, noProps);
    expect(w.local('sword').translation.storage, [2.0, 0.0, 4.5]);
    w.update({'sword': mover(Vector3(4, 0, 4), 0.5)}, noProps);
    expect(w.local('sword').translation.storage, [3.0, 0.0, 4.25]);
  });

  test('the additive part is composed onto the anchor and kept; weight 0 '
      'keeps the anchor', () {
    final w = AgentWorld(SliceIndex(fx.path));
    w.update({
      'sword': mover(
        Vector3(1, 0, 0),
        1,
        JointValue(Quaternion.identity(), Vector3(0, 0, 2)),
      ),
    }, noProps);
    expect(w.local('sword').translation.storage, [1.0, 0.0, 2.0]);
    w.update({'sword': mover(Vector3(9, 9, 9), 0)}, noProps);
    expect(w.local('sword').translation.storage, [1.0, 0.0, 2.0]);
  });

  // Episode M0 (review): an agent's world state goes with it; a same-named
  // agent of the next scene starts from its own scene data.
  test('forget drops an agent\'s pose and runtime attachment', () {
    final w = AgentWorld(SliceIndex(fx.path));
    w.update(
      {
        'Jesse': AgentState({'head': JointValue.identity()}, const {}, null, 0),
      },
      (a, k) => a == 'sword' && k == 'Scene: Location Info'
          ? {
              'mAttachmentAgent': 'Jesse',
              'mAttachmentNode': {r'$sym': 'ffffffffffffffff'},
              'mInitialLocalTransform': {
                'mRot': [0.0, 0.0, 0.0, 1.0],
                'mTrans': [0.0, 0.0, 0.0],
              },
            }
          : null,
      propertyAgents: const ['sword'],
    );
    expect(w.pose('Jesse'), isNotNull);
    expect(w.parentOf('sword')?.agent, 'Jesse');
    w
      ..forget('Jesse')
      ..forget('sword');
    expect(w.pose('Jesse'), isNull);
    expect(w.parentOf('sword'), isNull);
  });

  test('an undriven agent is at its scene transform', () {
    final w = AgentWorld(SliceIndex(fx.path));
    expect(w.anchor('sword'), isNull);
    expect(w.local('sword').translation.storage, [0.0, 0.0, 5.0]);
    expect(w.worldOf('Jesse').getTranslation().storage, [1.0, 0.0, 0.0]);
  });

  test('attach then mover: one anchor, applied once (Review Focus 5)', () {
    final w = AgentWorld(SliceIndex(fx.path));
    final info = LocationInfo(
      'Jesse',
      LocationInfo.rootNode,
      const [0, 0, 0, 1],
      const [1, 2, 3],
    ).toJson();
    Object? props(String a, String k) =>
        a == 'sword' && k == 'Scene: Location Info' ? info : null;
    w.update({}, props, propertyAgents: ['sword']);
    expect(w.local('sword').translation.storage, [1.0, 2.0, 3.0]);
    expect(w.worldOf('sword').getTranslation().storage, [2.0, 2.0, 3.0]);
    // The same info again changes nothing; a mover then replaces the anchor.
    w.update(
      {'sword': mover(Vector3(0.1, 0, 0))},
      props,
      propertyAgents: ['sword'],
    );
    expect(w.local('sword').translation.x, closeTo(0.1, 1e-6));
    expect(w.worldOf('sword').getTranslation().x, closeTo(1.1, 1e-6));
    w.update(
      {'sword': mover(Vector3(0.1, 0, 0))},
      props,
      propertyAgents: ['sword'],
    );
    expect(w.local('sword').translation.x, closeTo(0.1, 1e-6));
  });

  test('an attach to an agent that doesn\'t exist (a clip\'s authoring '
      'name, "Donkey") keeps the parent and anchor (INFERRED, 0x4ebfa0)', () {
    final w = AgentWorld(SliceIndex(fx.path));
    Object? Function(String, String) at(String to) =>
        (a, k) => a == 'sword' && k == 'Scene: Location Info'
        ? LocationInfo(
            to,
            LocationInfo.rootNode,
            const [0, 0, 0, 1],
            const [1, 2, 3],
          ).toJson()
        : null;
    w.update({}, at('Jesse'), propertyAgents: ['sword']);
    w.update({}, at('Donkey'), propertyAgents: ['sword']);
    expect(w.parentOf('sword')?.agent, 'Jesse');
    expect(w.worldOf('sword').getTranslation().storage, [2.0, 2.0, 3.0]);
  });

  test('a joint\'s world is the agent world through the skeleton chain '
      '(pose locals T·R), by name or by Symbol', () {
    final w = AgentWorld(SliceIndex(fx.path));
    final h = math.sqrt1_2;
    final pose = {
      'root': JointValue(Quaternion.identity(), Vector3(0, 1, 0)),
      'head': JointValue(Quaternion(0, h, 0, h), Vector3(0, 0.5, 0)),
    };
    final m = w.worldOf('Jesse', joint: 'head', pose: pose);
    expect(m.getTranslation().x, closeTo(1, 1e-6));
    expect(m.getTranslation().y, closeTo(1.5, 1e-6));
    // The head's +Z turns to +X (90° about Y).
    final fwd = m.getRotation().transformed(Vector3(0, 0, 1));
    expect(fwd.x, closeTo(1, 1e-6));
    final bySym = w.worldOf('Jesse', joint: symbolOf('head'), pose: pose);
    expect(bySym.getTranslation().y, closeTo(1.5, 1e-6));
  });

  test('the last pose and absolute pose are kept per agent (the look-at\'s '
      'stage 2 and stage 0 sources)', () {
    final w = AgentWorld(SliceIndex(fx.path));
    expect(w.pose('Jesse'), isNull);
    final full = {'head': JointValue(Quaternion.identity(), Vector3(0, 2, 0))};
    final abs = {'head': JointValue(Quaternion.identity(), Vector3(0, 1, 0))};
    w.update({
      'Jesse': AgentState(full, const {}, null, 1, null, abs),
    }, noProps);
    expect(w.pose('jesse'), same(full));
    expect(w.pose('Jesse', absolute: true), same(abs));
  });

  test('an agent attached to a bone sits in that joint\'s frame', () {
    final w = AgentWorld(SliceIndex(fx.path));
    final info = LocationInfo(
      'Jesse',
      symbolOf('head'),
      const [0, 0, 0, 1],
      const [0, 0, 1],
    ).toJson();
    w.update(
      {
        'Jesse': AgentState(
          {
            'root': JointValue(Quaternion.identity(), Vector3(0, 1, 0)),
            'head': JointValue(Quaternion.identity(), Vector3(0, 0.5, 0)),
          },
          const {},
          null,
        ),
      },
      (a, k) => a == 'sword' && k == 'Scene: Location Info' ? info : null,
      propertyAgents: ['sword'],
    );
    expect(w.worldOf('sword').getTranslation().storage, [1.0, 1.5, 1.0]);
  });

  test(
    'anchors live in the node store: a mover writes it, local reads it (4d2)',
    () {
      final nodes = _Nodes();
      final w = AgentWorld(SliceIndex(fx.path), nodes: nodes);
      expect(w.local('sword').translation.storage, [0.0, 0.0, 5.0]);
      w.update({'sword': mover(Vector3(4, 0, 4))}, noProps);
      expect(nodes.m['sword']!.translation.storage, [4.0, 0.0, 4.0]);
      nodes.m['sword'] = JointValue(Quaternion.identity(), Vector3(7, 0, 0));
      expect(w.local('sword').translation.storage, [7.0, 0.0, 0.0]);
    },
  );
}

class _Nodes implements AgentNodes {
  final m = <String, JointValue>{};
  @override
  JointValue? anchor(String agent) => m[agent.toLowerCase()];
  @override
  void setAnchor(String agent, JointValue v) => m[agent.toLowerCase()] = v;
}
