// A replica Runtime: the UI isolate's copy of the sim's
// properties, read in place from the sim's published store. Reads that would have made
// views or agent sets in the sim are reported as touches, in order.
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

/// Feeds [replica] the sim's frame as a view does: the reader binds the
/// published frame and the replica takes its tables.
void feed(PropertyStore sim, PropertyStore replica, PropsReader reader) {
  sim.encodePending();
  final t = sim.takeTables();
  reader.apply(t);
  final store = sim.storesMade, f = sim.publish();
  expect(reader.bind(store, f), isTrue);
  replica.applyTables(t);
}

void main() {
  late SliceFixture fx;
  setUp(() => fx = SliceFixture());
  tearDown(() => fx.close());

  test('a replica reads what the sim holds, layering left to the sim', () {
    final sim = Runtime(SliceIndex(fx.path));
    sim.properties('Reuben')['Runtime: Visible'] = false;
    final replica = Runtime.replica(SliceIndex(fx.path));
    final reader = PropsReader();
    addTearDown(reader.close);
    replica.props.backing = reader;
    feed(sim.props, replica.props, reader);
    expect(replica.properties('reuben')['Runtime: Visible'], false);
    // The scene set S isn't refilled over the sim's (the sim layered it).
    final s = replica.agentSceneSet('Reuben');
    expect(s.ownKeys.toSet(), sim.agentSceneSet('Reuben').ownKeys.toSet());
  });

  test('reads making views or sets in the replica are touches', () {
    final sim = Runtime(SliceIndex(fx.path));
    final replica = Runtime.replica(SliceIndex(fx.path));
    final reader = PropsReader();
    addTearDown(reader.close);
    replica.props.backing = reader;
    final touches = <String>[];
    replica.onTouch = (kind, agent, entry) => touches.add('$kind $agent');
    feed(sim.props, replica.props, reader);
    replica.properties('Reuben');
    replica.properties('Reuben');
    replica.agentSet('Jesse');
    replica.properties('Jesse');
    expect(touches, ['view Reuben', 'set Jesse', 'view Jesse']);
  });

  test('the sim replaying the touches makes the same sets and views', () {
    final sim = Runtime(SliceIndex(fx.path));
    final replica = Runtime.replica(SliceIndex(fx.path));
    final reader = PropsReader();
    addTearDown(reader.close);
    replica.props.backing = reader;
    replica.onTouch = (kind, agent, entry) => kind == 'view'
        ? sim.properties(
            agent,
            entry: entry == null ? null : sim.slice.agent(entry.name),
          )
        : sim.agentSet(agent);
    feed(sim.props, replica.props, reader);
    replica.properties('Reuben');
    replica.agentSet('Jesse');
    expect(sim.propertyAgents.toList(), ['Reuben']);
    expect(sim.props.hasAgent('jesse'), isTrue);
    feed(sim.props, replica.props, reader);
    sim.properties('Jesse')['Runtime: Visible'] = false;
    feed(sim.props, replica.props, reader);
    expect(replica.properties('Jesse')['Runtime: Visible'], false);
  });

  test('a replica log forwards its adds', () {
    final replica = Runtime.replica(SliceIndex(fx.path));
    final reader = PropsReader();
    addTearDown(reader.close);
    replica.props.backing = reader;
    final sent = <String>[];
    replica.log.forward = (t, type, fields) => sent.add('$t $type');
    replica.time = 2;
    replica.log.add(replica.time, 'held', {'frames': 1});
    expect(sent, ['2.0 held']);
    expect(replica.log.lines, isEmpty);
  });
}
