import 'dart:convert';
import 'dart:io';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_game/mcsm_game.dart';

import 'compare.dart';
import 'fingerprint.dart';
import 'io.dart';

/// The player's bootRun (apps/mcsm_player debug/saves.dart).
void _boot(GameSession g, Map<String, Object?> start, {String? store}) {
  final set = g.bootEpisodeSet;
  switch (start['kind']) {
    case 'continue':
      g.bootContinue(set, save: start['save'] as String?);
    case 'load':
      var bundle = start['bundle']! as String;
      // A bundle inside the run's store snapshot, wherever the corpus put it.
      final from = start['store'] as String?;
      if (store != null && from != null && bundle.startsWith(from)) {
        bundle = store + bundle.substring(from.length);
      }
      g.bootLoadGame(set, bundle);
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

class _AudioTap implements AudioSink {
  _AudioTap(this.fp);
  final Fingerprinter fp;
  @override
  void command(AudioCommand c, {double? at}) => fp.audio(c);
}

/// `replay`: one run, or one chunk of it. Exit 0 (same or no baseline), 1
/// (diverged), 2 (error), 3 (the chunk's snapshot can't be read here).
///
/// A chunk starts from a snapshot of the route (--from-snap) and stops after
/// --to-frames route frames, unless it has diverged: then it plays on as a
/// whole run would (--tail after the first divergence, or --full), so its
/// report is the whole run's. `--snaps=<dir>` writes a snapshot (with the audio
/// bridge's state) every --snap-frames route frames; the baseline's become
/// the check's chunk starts.
Future<int> replayMain(List<String> args) async {
  final routePath = args.firstWhere((a) => !a.startsWith('--'));
  final slice = opt(args, 'slice')!;
  final out = opt(args, 'out')!;
  final until = double.parse(opt(args, 'until') ?? '1e9');
  final tail = double.parse(opt(args, 'tail') ?? '15');
  final full = args.contains('--full');
  final noFp = args.contains('--no-fp');
  final toFrames = int.tryParse(opt(args, 'to-frames') ?? '');
  final text = readRoute(routePath);
  // The driver's own calls (episode_probe --record) are made by the
  // replay before their frame (InputReplay.probeChunks).
  final replay = InputReplay.parse(text);
  final store = opt(args, 'store') ?? replay.start?['store'] as String?;
  late final GameSession g;
  g = GameSession(
    slice,
    time: () => replay.seed + g.clock.floor(),
    store: store == null ? null : UserStore(store, writable: false),
    dt: 1 / 30,
  );
  final registry = playerSnapRegistry();
  final from = switch (opt(args, 'from-snap')) {
    final String p => GameSnapshot.open(p),
    _ => null,
  };
  SnapshotTail? snapTail;
  if (opt(args, 'from-snap') != null) {
    if (from == null || replay.hashAt(from.frames) != from.routeHash) {
      stdout.writeln('SNAPSHOT not a snapshot of this route');
      return 3;
    }
    try {
      snapTail = g.readSnapshot(registry, from.body());
    } on Object catch (e) {
      stdout.writeln('SNAPSHOT not read: $e');
      return 3;
    }
    replay.skipTo(from.frames);
  } else {
    replay.bootWindow(g);
    _boot(g, replay.start!, store: store);
  }
  final fp = Fingerprinter(g);
  final audio = args.contains('--no-audio') ? null : SliceAudio.load(slice);
  AudioBridge? bridge;
  AudioBridge makeBridge() => AudioBridge(
    g.runtime,
    audio!.banks,
    _AudioTap(fp),
    symbols: audio.symbols,
    log: (_) {},
    agentLive: (a) => g.scenes.findAgent(a)?.alive ?? false,
    entryLive: g.scenes.isLive,
    entrySerial: g.scenes.serialOf,
    scenes: _Scenes(g),
  );
  // A restored run's bridge holds the snapshot's channels before the first
  // frame, as a straight run's has from its first frame on.
  if (snapTail != null && audio != null) {
    bridge = makeBridge();
    if (!snapTail.read(bridge, env: {AudioBridge: bridge})) {
      stdout.writeln('SNAPSHOT holds no audio bridge');
      return 3;
    }
  }
  final w = GzWriter(out);
  final baseline = switch (opt(args, 'baseline')) {
    final String p when File(p).existsSync() => LineReader(p),
    _ => null,
  };
  final cmp = baseline == null ? null : Compare(Tol(args));
  // From a snapshot: the baseline's state up to the snapshot's frame, so the
  // first frame compares the whole state.
  final startFrame = (from?.header['frame'] as num?)?.toInt() ?? 0;
  if (cmp != null && from != null) {
    while (true) {
      final l = baseline!.peek();
      if (l == null || frameOf(l) > startFrame) break;
      cmp.base.apply(baseline.next()!);
    }
    cmp.base.events = [];
  }
  final writer = switch (opt(args, 'snaps')) {
    final String d => ReplaySnapshots(
      d,
      replay,
      registry: registry,
      prune: false,
    ),
    _ => null,
  };
  final snapFrames = int.parse(opt(args, 'snap-frames') ?? '15000');
  final snaps = <Map<String, Object?>>[];
  final sw = Stopwatch()..start();
  var n = 0;
  String? stopped;
  while (g.sliceEnded == null && g.runtime.time < until) {
    if (toFrames != null &&
        replay.played >= toFrames &&
        (cmp == null || cmp.first.isEmpty)) {
      break;
    }
    final dt = replay.beforeTick(g);
    if (dt == null) break;
    g.tick(dt);
    // The extensions read the game after each tick, as the player has
    // them read for each frame it extracts.
    g.extensions.afterTick(g);
    n++;
    if (audio != null) {
      bridge ??= makeBridge();
      bridge.update();
    }
    // --no-fp: no fingerprint (timing the replay alone).
    final lines = noFp ? const <String>[] : fp.frame();
    for (final l in lines) {
      w.writeln(l);
    }
    if (writer != null && replay.played % snapFrames == 0) {
      writer.take(g, why: 'corpus', tail: bridge);
      snaps.add({
        'file': writer.written.last.$1.split('/').last,
        'frames': replay.played,
        'frame': g.frame,
        'time': g.runtime.time,
        'wall': sw.elapsedMilliseconds / 1000,
      });
    }
    if (cmp != null) {
      for (final l in lines) {
        cmp.now.apply(l);
      }
      final f = g.frame;
      while (true) {
        final l = baseline!.peek();
        if (l == null || frameOf(l) > f) break;
        cmp.base.apply(baseline.next()!);
      }
      cmp.endFrame(f);
      final e = cmp.earliest;
      if (!full &&
          e != null &&
          (g.runtime.time > e.t + tail ||
              cmp.first.length == channels.length)) {
        stopped =
            'stopped ${tail.toStringAsFixed(0)} s after the first divergence';
        break;
      }
    }
    if (n % 9000 == 0) {
      stderr.writeln(
        't=${g.runtime.time.toStringAsFixed(0)} frames $n '
        'wall ${sw.elapsed.inSeconds} s',
      );
    }
  }
  w.close();
  final result = {
    'route': routePath,
    'frames': n,
    'end': g.runtime.time,
    'wall': sw.elapsed.inMilliseconds / 1000,
    'sliceEnded': ?g.sliceEnded,
    'stopped': ?stopped,
    if (from != null) 'fromFrame': startFrame,
    if (writer != null) 'snaps': snaps,
    if (cmp != null) ...{
      'baselineLeft': baseline!.peek() != null,
      'first': [
        for (final ch in channels)
          if (cmp.first[ch] case final d?) d.toJson(),
      ],
    },
  };
  if (opt(args, 'result') case final String r) {
    File(
      r,
    ).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(result));
  }
  final diverged = cmp != null && cmp.first.isNotEmpty;
  stdout.writeln(
    '${diverged ? 'DIVERGED' : 'ok'} frames $n t ${g.runtime.time.toStringAsFixed(1)} '
    'wall ${sw.elapsed.inSeconds} s',
  );
  return diverged ? 1 : 0;
}
