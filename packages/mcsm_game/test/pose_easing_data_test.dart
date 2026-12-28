@Tags(['slicedata'])
library;

import 'dart:io';
import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart' show PoseView;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart' show registerUiMod;
import 'package:test/test.dart';

/// The option Smooth Transitions on the recap of Ep107, in which Petra takes
/// another pose at 17.17 s without a cut.
void main() {
  registerUiMod();
  final slice = convertedSlice('ep107_male', season: 's1');
  late Directory player;
  setUp(() => player = Directory.systemTemp.createTempSync('pose_easing'));
  tearDown(() {
    PlayerMods.root = null;
    SliceOverlays.forgetAll();
    player.deleteSync(recursive: true);
  });

  /// Plays the episode to [until] and returns for each frame from [from] on that
  /// the player sees the largest step of a joint of
  /// [agent] in the pose that the frame shows and in the session's, the greatest
  /// difference between the two and the number of eased poses.
  List<({double shown, double own, double apart})> play(
    String agent, {
    required bool smooth,
    double from = 17,
    double until = 17.6,
    void Function(GameSession g, SimStore store)? atEnd,
  }) {
    PlayerMods.root = player.path;
    PlayerMods.setOption('fixes', 'smooth', smooth);
    final g = GameSession(
      slice,
      timeSeed: fixedTimeSeed,
      dt: 1 / 30,
      log: (_) {},
    )..bootEpisode('Minecraft107', choices: 'A');
    final x = FrameExtractor(g, shareLog: true, frameStore: true);
    final reader = SimStoreReader();
    List<double>? shown, own;
    final out = <({double shown, double own, double apart})>[];
    double step(List<double>? a, List<double> b) {
      if (a == null || a.length != b.length) return 0;
      var most = 0.0;
      for (var i = 0; i < b.length; i += 3) {
        var d = 0.0;
        for (var k = i; k < i + 3; k++) {
          d += (a[k] - b[k]) * (a[k] - b[k]);
        }
        most = math.max(most, math.sqrt(d));
      }
      return most;
    }

    while (g.runtime.time < until) {
      g.tick();
      final f = x.extract();
      reader.apply(f.store);
      if (f.storeFrame != 0) reader.bind(f.storeFrame);
      final pose = g.runtime.world.pose(agent);
      final id = reader.idOf(agent);
      if (g.runtime.time < from || !g.render.drawn) continue;
      if (pose is! PoseView || id < 0) continue;
      final p = reader.tables!.pose, r = reader.reader!;
      p.view(r.chunkOf(id));
      final at = p.jointsOffsetAt(r.rowOf(id));
      final n = pose.length;
      final s = [
        for (var i = 0; i < n; i++)
          for (var k = 4; k < 7; k++) p.jointsData[at + i * 7 + k],
      ];
      final o = [
        for (var i = 0; i < n; i++)
          for (var k = 4; k < 7; k++) pose.data[pose.offset + i * 7 + k],
      ];
      out.add((shown: step(shown, s), own: step(own, o), apart: step(o, s)));
      shown = s;
      own = o;
    }
    atEnd?.call(g, x.simStore!);
    return out;
  }

  test(
    'a frame shows the way to a new pose and the session keeps the pose',
    () {
      final places = <List<double>>[];
      void keep(GameSession g, SimStore _) => places.add([
        for (final a in ['Petra', 'Lukas', 'Ivor', 'Jesse'])
          ...g.runtime.world.worldOf(a).storage,
        for (final a in ['petra', 'lukas'])
          if (g.runtime.world.pose(a) case final PoseView p)
            for (var k = 0; k < p.length * 7; k++) p.data[p.offset + k],
      ]);

      final off = play('petra', smooth: false, atEnd: keep);
      expect(off.map((f) => f.apart), everyElement(0));
      final leap = off.map((f) => f.own).reduce(math.max);
      expect(leap, greaterThan(0.5));

      final on = play(
        'petra',
        smooth: true,
        atEnd: (g, store) {
          keep(g, store);
          expect(store.easer!.eased, greaterThan(0));
        },
      );
      // The session plays the same.
      expect(places[1], places[0]);
      expect([for (final f in on) f.own], [for (final f in off) f.own]);
      expect(on.map((f) => f.shown).reduce(math.max), lessThan(leap / 2));
      // The shown pose is the session's again after a fifth of a second.
      final eased = on.where((f) => f.apart > 0).length;
      expect(eased, inInclusiveRange(4, 7));
      expect(on.last.apart, 0);
    },
    skip: SliceOverlays.playable(slice) ? false : 'no slice',
  );

  test('a pose of a frame that nobody saw does not show', () {
    // Between two exchanges Ivor stands in his idle for one frame, which
    // RenderDelay holds.
    final on = play('ivor', smooth: true, from: 195.3, until: 196.4);
    expect(on, isNotEmpty);
    expect(on.map((f) => f.apart), everyElement(0));
  }, skip: SliceOverlays.playable(slice) ? false : 'no slice');
}
