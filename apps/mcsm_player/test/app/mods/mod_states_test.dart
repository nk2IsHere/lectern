// The pipeline states of a mod's look: the wish of the mod becomes the work of
// the player.
import 'package:flutter_test/flutter_test.dart';
import 'package:lectern_mod/host.dart' show PipelineStates;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:mcsm_player/src/app/mods/programs/mod_states.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';

void main() {
  const folder = '../../mods/vibrant';

  testWidgets('a wish starts the states of its options and null ends them', (
    tester,
  ) async {
    final asked = <PipelineState>[];
    final states = LookStates((some) {
      asked.addAll(some);
      return [for (final _ in some) StateProgress.ready];
    });
    final work = ModStates(
      states: states,
      supported: () => true,
      load: () async {},
    );
    Future<Set<String>> pixels(PipelineStates? wish) async {
      asked.clear();
      work.wish('vibrant', folder, wish);
      for (var i = 0; i < 4000 && (i < 2 || states.busy); i++) {
        await tester.pump(states.tick);
      }
      expect(states.busy, isFalse);
      return {for (final s in asked) '${s.pixel} ${s.constants}'};
    }

    const file = 'look/states.json';
    final all = await pixels(const PipelineStates(file, reflections: 1));
    expect(all, contains('post/mirror_trace.frag [32.0]'));
    expect(work.progressOf('other'), isNull);
    final long = await pixels(const PipelineStates(file, reflections: 2));
    expect(long, contains('post/mirror_trace.frag [64.0]'));
    final less = await pixels(
      const PipelineStates(file, off: {vibrantReflectionsKey}),
    );
    expect(less.where((p) => p.contains('mirror_trace')), isEmpty);
    // Another mod without a wish does not end the work of this one.
    work.wish('hdr', folder, null);
    expect(await pixels(null), isEmpty);
    // A file that is not there leaves the states to the frames.
    expect(await pixels(const PipelineStates('look/none.json')), isEmpty);
  });
}
