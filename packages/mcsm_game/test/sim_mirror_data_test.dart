@Tags(['slicedata'])
library;

// The sim/UI boundary (perf plan C2): a GameView fed each frame's snapshot
// and the sim's frame store answers what the player reads exactly as the
// live game does — every property set, the placement and the poses, the
// scenes, cameras, live agents and texts — along the treehouse opening and
// an episode start.

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

import 'support/slice.dart';

final _episode = convertedSlice('ep101_male', season: 's1');

/// The hosts a player would have: the first active 3D scene (a
/// single-scene slice's main scene) and every active UI scene.
DrawRequest _request(GameSession g) {
  final slice = g.slice;
  String? shown = slice.sceneName;
  if (slice.isEpisode) {
    shown = null;
    for (final s in g.scenes.active) {
      if (slice.sceneList.any(
        (x) => x.kind == '3d' && x.name.toLowerCase() == s.name.toLowerCase(),
      )) {
        shown = s.name;
        break;
      }
    }
  }
  return DrawRequest(shown, {
    for (final s in g.scenes.active)
      if (s.name.toLowerCase().startsWith('ui_')) s.name.toLowerCase(),
  });
}

/// Plays [g] for [frames] frames of [dt], mirroring each into a view; checks
/// every [every] frames. [shareLog]: one isolate (the view reads the sim's
/// log); else the view's log is a replica fed by tails.
void _mirror(
  GameSession g, {
  required int frames,
  required double dt,
  int every = 60,
  bool shareLog = true,
}) {
  final x = FrameExtractor(g, shareLog: shareLog);
  final v = GameView(
    SliceIndex(g.slice.root),
    log: shareLog ? g.runtime.log : null,
    store: x.simStore == null ? null : SimStoreReader(),
  );
  // One isolate: the view's touches and log lines reach the game at once.
  v.onInput = (op) => applyInput(g, [op]);
  for (var i = 0; i < frames && g.sliceEnded == null; i++) {
    g.tick(dt);
    v.apply(x.extract());
    v.applyDraw(x.extractDraw(_request(g)));
    // The player's reads: every live agent's properties (views made here
    // are touches the game repeats).
    if (i % every == 0) {
      for (final a in g.scenes.liveAgents) {
        v.runtime.properties(a.name, entry: v.slice.agentAt(a.data.index));
      }
      v.apply(x.extract());
      expect(mirrorDiff(g, v), isEmpty, reason: 't ${g.runtime.time}');
      expect(v.overlayModel.texts.length, g.overlay().texts.length);
      // A frame asked for ahead predicts the host the player will show.
      final req = _request(g);
      final predicted = x.extractDraw(
        DrawRequest(null, req.hosts, predictShown: true),
      );
      expect(predicted.shownCamera?.agent, v.shownCamera?.agent);
      expect(predicted.shownHidden, v.shownHidden);
      if (!shareLog) {
        expect(v.runtime.log.lines.length, g.runtime.log.lines.length);
      }
    }
  }
}

void main() {
  test(
    'the treehouse opening, 0–25 s: the view mirrors the game every frame',
    () {
      final g = GameSession(slicePath, timeSeed: fixedTimeSeed, dt: 1 / 60)
        ..boot()
        ..controls.focused = true;
      _mirror(g, frames: 1500, dt: 1 / 60);
    },
    skip: sliceSkip,
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'an episode start (the prologue), 0–15 s, with a replica log',
    () {
      final g = GameSession(_episode, timeSeed: fixedTimeSeed, dt: 1 / 60);
      g
        ..bootEpisode(g.slice.episodeSet ?? 'Minecraft101')
        ..controls.focused = true;
      _mirror(g, frames: 900, dt: 1 / 60, shareLog: false);
    },
    skip: SliceOverlays.playable(_episode) ? false : 'no ep101',
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
