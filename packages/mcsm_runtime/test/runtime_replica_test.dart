// A replica Runtime (perf plan C2): the UI isolate's copy of the sim's
// properties, fed by the sim store's deltas. Reads that would have made
// views or agent sets in the sim are reported as touches, in order.
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

void main() {
  late SliceFixture fx;
  setUp(() => fx = SliceFixture());
  tearDown(() => fx.close());

  test('a replica reads what the sim holds, layering left to the sim', () {
    final sim = Runtime(SliceIndex(fx.path))..props.startTracking();
    sim.properties('Reuben')['Runtime: Visible'] = false;
    final replica = Runtime.replica(SliceIndex(fx.path));
    replica.applyPropDelta(sim.props.takeDelta());
    expect(replica.properties('reuben')['Runtime: Visible'], false);
    // The scene set S isn't refilled over the sim's (the sim layered it).
    final s = replica.agentSceneSet('Reuben');
    expect(s.ownKeys.toSet(), sim.agentSceneSet('Reuben').ownKeys.toSet());
  });

  test('reads making views or sets in the replica are touches', () {
    final sim = Runtime(SliceIndex(fx.path))..props.startTracking();
    final replica = Runtime.replica(SliceIndex(fx.path));
    final touches = <String>[];
    replica.onTouch = (kind, agent, entry) => touches.add('$kind $agent');
    replica.applyPropDelta(sim.props.takeDelta());
    replica.properties('Reuben');
    replica.properties('Reuben');
    replica.agentSet('Jesse');
    replica.properties('Jesse');
    expect(touches, ['view Reuben', 'set Jesse', 'view Jesse']);
  });

  test('the sim replaying the touches makes the same sets and views', () {
    final sim = Runtime(SliceIndex(fx.path))..props.startTracking();
    final replica = Runtime.replica(SliceIndex(fx.path));
    replica.onTouch = (kind, agent, entry) => kind == 'view'
        ? sim.properties(
            agent,
            entry: entry == null ? null : sim.slice.agent(entry.name),
          )
        : sim.agentSet(agent);
    replica.applyPropDelta(sim.props.takeDelta());
    replica.properties('Reuben');
    replica.agentSet('Jesse');
    expect(sim.propertyAgents.toList(), ['Reuben']);
    expect(sim.props.hasAgent('jesse'), isTrue);
    replica.applyPropDelta(sim.props.takeDelta());
    sim.properties('Jesse')['Runtime: Visible'] = false;
    replica.applyPropDelta(sim.props.takeDelta());
    expect(replica.properties('Jesse')['Runtime: Visible'], false);
  });

  test('a replica log forwards its adds', () {
    final replica = Runtime.replica(SliceIndex(fx.path));
    final sent = <String>[];
    replica.log.forward = (t, type, fields) => sent.add('$t $type');
    replica.time = 2;
    replica.log.add(replica.time, 'held', {'frames': 1});
    expect(sent, ['2.0 held']);
    expect(replica.log.lines, isEmpty);
  });
}
