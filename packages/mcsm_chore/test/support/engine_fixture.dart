// Shared fixtures of the chore engine's tests: a synthetic slice per test,
// chore resources and a frame stepper.
import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

late SliceFixture fx;

/// A fresh slice fixture around each test of the calling file.
void useSliceFixture() {
  setUp(() => fx = SliceFixture());
  tearDown(() => fx.close());
}

Map<String, Object?> anm(
  String clip,
  int priority, {
  Map<String, double> groups = const {},
  List<Map<String, Object?>> contribution = const [],
}) => resource(
  file: '$clip.anm',
  typeCrc: TypeCrc.animation,
  resLength: 4,
  priority: priority,
  groups: [for (final e in groups.entries) (e.key, e.value)],
  values: [
    kv('float', 'Time', [sample(0, 0.0), sample(4, 1.0)]),
    if (contribution.isNotEmpty) kv('float', 'contribution', contribution),
  ],
);

ChoreEngine engine() => ChoreEngine(SliceIndex(fx.path));

/// Plays [chore] and steps to [t] in 1/30 s frames (the play frame shows 0).
Map<String, AgentState> playTo(
  ChoreEngine e,
  String chore,
  double t, {
  int priority = 100,
}) {
  e.play(chore, priority: priority);
  e.advance(1 / 30); // the play frame
  var state = e.evaluate();
  var now = 0.0;
  while (now < t - 1e-9) {
    final dt = (t - now).clamp(0.0, 1 / 30);
    e.advance(dt);
    now += dt;
    state = e.evaluate();
  }
  return state;
}

Map<String, Object?> trs(double x, double y, double z) => {
  r'$type': 'Transform',
  'mRot': [0.0, 0.0, 0.0, 1.0],
  'mTrans': [x, y, z],
};
