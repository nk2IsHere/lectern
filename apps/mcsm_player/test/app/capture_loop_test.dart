import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/capture_mode.dart';

void main() {
  test(
    'the binding is applied every step; frames only at the --at times',
    () async {
      var t = 0.0, steps = 0, applies = 0;
      final shots = <(double, int)>[];
      await captureLoop(
        at: const [0.05, 0.1],
        end: 0.2,
        finished: () => false,
        time: () => t,
        step: () async {
          t += 1 / 60;
          steps++;
        },
        apply: () => applies++,
        shoot: (at) async => shots.add((at, applies)),
      );
      expect(applies, steps);
      expect(shots.map((s) => s.$1), [0.05, 0.1]);
      // Each frame shows the binding of the step that reached its time.
      expect(shots.first.$2, (0.05 * 60).ceil());
    },
  );
}
