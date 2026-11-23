// The snapshot shadow: a real-time
// run's snapshots are written by a second game in its own process
// (apps/mcsm_shadow) that replays the run's recording as it is
// made. A replay of a route is exact (what dump replays rely on), so its
// state is the playing game's; the playing sim never stops to write one,
// and the shadow's allocations and collections stay out of the player's
// isolate group.
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import '../scenes/audio_scenes.dart';
import '../scenes/boot_start.dart';
import '../session/session.dart';
import 'recording.dart';
import 'snapshot.dart';
import 'snapshot_file.dart';
import 'snapshot_replay.dart';
import 'user_store.dart';

/// The codecs a player snapshot needs: the game's and the audio bridge's
/// (its state is the snapshot's tail).
SnapRegistry playerSnapRegistry() =>
    gameSnapRegistry(extra: registerBridgeSnap);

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
}) async {
  final slice = config['slice']! as String;
  InputReplay? replay;
  GameSession? game;
  AudioBridge? bridge;
  ReplaySnapshots? writer;
  final registry = playerSnapRegistry();
  var failed = false;

  void open(String header) {
    final r = replay = InputReplay.lines([header]);
    late final GameSession g;
    g = game = GameSession(
      slice,
      store: switch (r.start?['store']) {
        final String s => UserStore(s, writable: false),
        _ => null,
      },
      log: (_) {},
      time: () => r.seed + g.clock.floor(),
      dt: 1 / 60,
      preload: false,
    );
  }

  // The game is booted (or restored) once the recording reaches the frame
  // to start from: the snapshot's, or 0.
  void start() {
    final g = game!, r = replay!;
    SnapshotTail? tail;
    if (config['restoredFrom'] case final String path) {
      final snap = GameSnapshot.open(path)!;
      tail = g.readSnapshot(registry, snap.body());
      r.skipTo(snap.frames);
    } else {
      if (config['renderQuality'] case final num q) {
        g
          ..display.renderQualityPin = q
          ..setRenderQuality(q);
      }
      r.bootWindow(g);
      bootStart(g, {...?r.start});
    }
    if (config['bridge'] == true) {
      final audio = SliceAudio.load(slice);
      final rt = g.runtime;
      final b = bridge = AudioBridge(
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
    writer = ReplaySnapshots(
      config['dir']! as String,
      r,
      registry: registry,
      // The schedule starts here, as the player's game does.
      schedule: SnapshotSchedule.fromEnvironment()..taken(g),
      log: log,
    );
  }

  final restoredFrames = switch (config['restoredFrom']) {
    final String path => GameSnapshot.open(path)?.frames,
    _ => 0,
  };
  if (restoredFrames == null) {
    log('not started: ${config['restoredFrom']} is no snapshot');
    return;
  }
  var started = false;
  await for (final line in lines) {
    if (line.trim().isEmpty) continue;
    if (replay == null) {
      open(line);
      continue;
    }
    final r = replay!;
    r.addLine(line);
    if (!started) {
      if (r.length < restoredFrames) continue;
      start();
      started = true;
    }
    if (failed) continue;
    final g = game!;
    while (true) {
      frame?.call();
      final dt = r.beforeTick(g);
      if (dt == null) break;
      g.tick(dt);
      // What the player's frame extraction takes from the game each frame
      // (the replica's visibility changes, the preloader's requests).
      g.visibilityChanged.clear();
      g.preloadRequests.clear();
      bridge?.update();
      try {
        writer!.afterFrame(g, tail: bridge);
      } on Object catch (e, st) {
        // A state the codecs miss: reported once; the shadow stops writing.
        log('not written ($e)\n$st');
        failed = true;
        break;
      }
    }
  }
  game?.stopPreloading();
}

/// An audio sink that drops every command.
class _DropSink implements AudioSink {
  const _DropSink();

  @override
  void command(AudioCommand c, {double? at}) {}
}
