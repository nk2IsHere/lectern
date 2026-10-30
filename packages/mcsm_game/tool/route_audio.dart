// Headless audio session of a route: replays a recorded route (`route.jsonl`,
// a run's or a dump's) as route_bench does, runs the audio bridge after each
// frame as the player does (sim_host.dart startAudio, made before the first
// frame; updated after each), and writes
// every command the bridge sends with its frame, in the format of the
// player's MCSM_AUDIO_SESSION=1 capture (`audio_session.jsonl`), so
// mcsm_audio's tool/session_levels.dart can replay and measure it.
//
//   dart run tool/route_audio.dart <route.jsonl> --out=<session.jsonl>
//       [--until=<s>] [--slice=<dir>] [--frames] [--snapshot=<file>]
//       [--write-snapshots=<dir>]
//
// Problems the bridge reports go to stderr with their game time.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

/// The player's bootRun (apps/mcsm_player debug/saves.dart).
void _boot(GameSession g, Map<String, Object?> start) {
  final set = g.slice.episodeSet ?? 'Minecraft101';
  switch (start['kind']) {
    case 'continue':
      g.bootContinue(set, save: start['save'] as String?);
    case 'load':
      g.bootLoadGame(set, start['bundle']! as String);
    case 'debug':
      g.bootDebugEntry(
        set,
        start['script']! as String,
        start['command'] as String?,
      );
    case 'episode':
      g.bootEpisode(set, choices: start['choices'] as String? ?? 'random');
    default:
      g.boot();
  }
}

/// The player's GameAudioScenes (sim_host.dart).
class _Scenes implements AudioScenes {
  _Scenes(this.game);
  final GameSession game;

  @override
  String? sceneOf(String agent) => game.scenes.findAgent(agent)?.scene.name;

  @override
  double timeScale(String scene) =>
      game.scenes.sceneExact(scene)?.timeScale ?? 1;

  @override
  String? get bottom => game.scenes.bottomScene?.name;

  @override
  bool drifting(String scene) =>
      game.musicDrift.any((d) => d.toLowerCase() == scene.toLowerCase());

  @override
  String? get camera => game.scenes.bottomScene?.camera?.name;
}

class _Recorder implements AudioSink {
  _Recorder(this.out);
  final IOSink out;

  @override
  void command(AudioCommand c, {double? at}) => out.writeln(
    jsonEncode({'f': ((at ?? 0) * 48000).round(), 'c': commandToJson(c)}),
  );
}

Future<void> main(List<String> args) async {
  final routePath = args.firstWhere((a) => !a.startsWith('--'));
  final until = double.parse(_opt(args, 'until') ?? '1e9');
  final outPath = _opt(args, 'out') ?? 'audio_session.jsonl';
  final replay = InputReplay.file(routePath);
  final slice = _opt(args, 'slice') ?? mcsmPath('converted/s1/slices/ep101');
  late final GameSession g;
  g = GameSession(
    slice,
    time: () => replay.seed + g.clock.floor(),
    store: switch (replay.start?['store']) {
      final String store => UserStore(store, writable: false),
      _ => null,
    },
    dt: 1 / 30,
  );
  final registry = gameSnapRegistry(extra: registerBridgeSnap);
  // --snapshot=<file>: from that snapshot of the route, its bridge state
  // included (state snapshots spec R4): the commands from there are the
  // straight replay's from that frame on.
  final snap = switch (_opt(args, 'snapshot')) {
    final String p =>
      GameSnapshot.open(p) ?? (throw ArgumentError('$p: not a snapshot')),
    _ => null,
  };
  SnapshotTail? tail;
  if (snap != null) {
    if (replay.hashAt(snap.frames) != snap.routeHash) {
      throw ArgumentError('${snap.path} is not a snapshot of this route');
    }
    tail = g.readSnapshot(registry, snap.body());
    replay.skipTo(snap.frames);
  } else {
    replay.bootWindow(g);
    _boot(g, replay.start!);
  }
  final out = File(outPath).openWrite();
  // --frames: a {"frame": n} line before each frame's commands (two runs'
  // files compared from a frame on).
  final frameLines = args.contains('--frames');
  final audio = SliceAudio.load(slice);
  // --write-snapshots=<dir>: the replay's snapshots with the bridge's state.
  final writer = switch (_opt(args, 'write-snapshots')) {
    final String d => ReplaySnapshots(
      d,
      replay,
      registry: registry,
      prune: false,
      log: (m) => stderr.writeln(m),
    ),
    _ => null,
  };
  AudioBridge? bridge;
  AudioBridge makeBridge() => AudioBridge(
    g.runtime,
    audio.banks,
    _Recorder(out),
    symbols: audio.symbols,
    log: (m) => stderr.writeln(
      'problem ${g.runtime.time.toStringAsFixed(3)} $m',
    ),
    agentLive: (a) => g.scenes.findAgent(a)?.alive ?? false,
    entryLive: g.scenes.isLive,
    scenes: _Scenes(g),
  );
  if (tail != null) {
    bridge = makeBridge();
    if (!tail.read(bridge, env: {AudioBridge: bridge})) {
      throw StateError('${snap!.path} holds no bridge state');
    }
  }
  // The player makes its bridge once the game is open, before the first
  // frame (Session.open → startAudio).
  bridge ??= makeBridge();
  var n = 0;
  while (g.sliceEnded == null && g.runtime.time < until) {
    final dt = replay.beforeTick(g);
    if (dt == null) break;
    g.tick(dt);
    if (frameLines) out.writeln('{"frame": ${g.frame}}');
    bridge.update();
    writer?.afterFrame(g, tail: bridge);
    if (++n % 3000 == 0) {
      stderr.writeln('t=${g.runtime.time.toStringAsFixed(1)}');
      await out.flush();
    }
  }
  await out.close();
  stderr.writeln('done t=${g.runtime.time.toStringAsFixed(2)} frames $n');
}
