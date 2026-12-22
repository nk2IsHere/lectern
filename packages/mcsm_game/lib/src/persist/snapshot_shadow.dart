// The session as prismarine_replay's sim and game, and the snapshot shadow:
// a real-time run's snapshots are written by a second game in its own
// process (apps/mcsm_shadow) that replays the run's recording as it is
// made. A replay of a route is exact (what dump replays rely on), so its
// state is the playing game's; the playing sim never stops to write one,
// and the shadow's allocations and collections stay out of the player's
// isolate group.
import 'dart:typed_data';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_paths/mcsm_paths.dart'
    show OverlayFit, PlayerMods, gameFormat, overlayProblem;
import 'package:prismarine_replay/prismarine_replay.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import '../scenes/audio_scenes.dart';
import '../scenes/boot_start.dart';
import '../session/session.dart';
import 'recording.dart';
import 'snapshot.dart';
import 'snapshot_file.dart';
import 'user_store.dart';

/// The codecs a player snapshot needs: the game's and the audio bridge's
/// (its state is the snapshot's tail).
SnapRegistry playerSnapRegistry() =>
    gameSnapRegistry(extra: registerBridgeSnap);

/// A [GameSession] as a replayed sim, with the audio bridge whose state is
/// its snapshots' tail.
final class GameReplaySim implements ReplaySim {
  GameReplaySim(this.game, {this.bridge});
  final GameSession game;
  AudioBridge? bridge;

  /// A restored snapshot's tail, read once the bridge is made.
  SnapshotTail? tail;

  @override
  double get time => game.runtime.time;
  @override
  int get frame => game.frame;
  @override
  int get sceneOpens => game.scenes.opens;
  @override
  bool get frameHeld => game.render.held;

  /// Ticks the game and the bridge as the player's sim does, without its
  /// frame extraction (the replica's visibility changes and the preloader's
  /// requests are dropped).
  @override
  void step(double dt) {
    game.tick(dt);
    game.visibilityChanged.clear();
    game.preloadRequests.clear();
    bridge?.update();
  }
}

/// mcsm's replays for prismarine_replay: the session made and booted as the
/// player makes it, its routes and its snapshots. A shadow's [config] says
/// how the player opened its game: `slice`, `renderQuality` its pin,
/// `bridge` whether it has an audio bridge, `spatial`, `mods` the folder of
/// the player's mods in a run with them.
class GameReplay implements ReplayGame<GameReplaySim, InputReplay> {
  GameReplay({SnapRegistry? registry})
    : registry = registry ?? playerSnapRegistry();

  final SnapRegistry registry;

  @override
  SnapshotFormat get snapshots => gameSnapshots;

  @override
  InputReplay route(List<String> lines, {String? path}) =>
      InputReplay.lines(lines, path: path);

  @override
  GameReplaySim open(InputReplay route, Map<String, Object?> config) {
    final slice = config['slice']! as String;
    if (config['mods'] case final String root) PlayerMods.root = root;
    // A shadow built from another tree than the player's can read another
    // format of the game folder.
    switch (overlayProblem(slice)) {
      case (fit: OverlayFit.newer, :final overlay):
        throw StateError(
          'the overlay $overlay is of a newer format than this shadow reads '
          '($gameFormat). Build the shadow from the player\'s tree.',
        );
      case (:final fit, :final overlay):
        throw StateError(
          'the overlay $overlay does not fit this shadow (${fit.name}). '
          'Run mcsm game update.',
        );
      case null:
    }
    late final GameSession g;
    g = GameSession(
      slice,
      store: switch (route.start?['store']) {
        final String s => UserStore(s, writable: false),
        _ => null,
      },
      log: (_) {},
      time: () => route.seed + g.clock.floor(),
      dt: 1 / 60,
      preload: false,
    );
    return GameReplaySim(g);
  }

  @override
  void boot(GameReplaySim sim, InputReplay route, Map<String, Object?> config) {
    final g = sim.game;
    if (config['renderQuality'] case final num q) {
      g
        ..display.renderQualityPin = q
        ..setRenderQuality(q);
    }
    route.bootWindow(g);
    bootStart(g, {...?route.start});
  }

  @override
  void started(GameReplaySim sim, Map<String, Object?> config) {
    final tail = sim.tail;
    sim.tail = null;
    if (config['bridge'] != true) return;
    final g = sim.game;
    final audio = SliceAudio.load(config['slice']! as String);
    final rt = g.runtime;
    final b = sim.bridge = AudioBridge(
      rt,
      audio.banks,
      const _DropSink(),
      symbols: audio.symbols,
      log: (m) => rt.log.add(rt.time, 'warning', {'what': m}),
      agentLive: (n) => g.scenes.findAgent(n)?.alive ?? false,
      entryLive: g.scenes.isLive,
      entrySerial: g.scenes.serialOf,
      scenes: GameAudioScenes(g),
      spatial: config['spatial'] != false,
    );
    tail?.read(b, env: {AudioBridge: b});
  }

  @override
  double? input(GameReplaySim sim, InputReplay route) =>
      route.beforeTick(sim.game);

  @override
  Uint8List writeState(GameReplaySim sim) =>
      sim.game.writeSnapshot(registry, tail: sim.bridge);

  @override
  void readState(GameReplaySim sim, Uint8List body) =>
      sim.tail = sim.game.readSnapshot(registry, body);

  @override
  Map<String, Object?> snapshotFields(GameReplaySim sim) =>
      gameSnapshotFields(sim.game);

  @override
  List<String> snapshotDirs(InputReplay route) =>
      route.path == null ? const [] : GameSnapshot.dirsFor(route.path!);

  @override
  void close(GameReplaySim sim) => sim.game.stopPreloading();
}

/// Runs a shadow: [config] says how the player opened its game (`slice`,
/// `dir` for the snapshots, `restoredFrom` the snapshot it was restored
/// from, `renderQuality` its pin, `bridge` whether it has an audio bridge,
/// `spatial`), [lines] is the recording as it is made (header first); ends
/// when [lines] does. [frame] runs before each replayed frame (the caller's
/// pacing).
Future<void> runSnapshotShadow(
  Map<String, Object?> config,
  Stream<String> lines, {
  required void Function(String) log,
  void Function()? frame,
}) => runShadow(GameReplay(), config, lines, log: log, beforeFrame: frame);

/// An audio sink that drops every command.
class _DropSink implements AudioSink {
  const _DropSink();

  @override
  void command(AudioCommand c, {double? at}) {}
}
