/// Replays a window of a recorded route headless as the player's three
/// isolates run it and prints the bytes that each one's part of a frame
/// allocates, as one JSON line. Run the product AOT build of this file
/// that `alloc_check.dart` makes: a JIT allocates other bytes.
///
/// The sim ticks and sends its snapshot and draw answer, the UI applies
/// them, the build isolate applies them and sends its plan through the plan
/// codec, and the UI reads it. The parts run one after another on one
/// isolate, each send copying its message.
/// ```
/// alloc_run --route=<route.jsonl> --slice=<dir> --from=<t> --until=<t>
///     [--warm=<s>] [--window=<w>x<h>] [--snapshot=<file>] [--parts]
///     [--phases] [--groups] [--loads] [--write-snapshot=<file>]
///     [--plain [--clock=<file>] [--hold=<s>]]
/// ```
/// `--parts` also counts each isolate's steps, `--phases` the sim's game
/// phases and `--groups` the S2 build's pass groups. `--loads` writes each
/// file that the sim parses in the window to stderr. `--plain` runs without
/// the counts for a site profile, `--clock` writing each frame's game time,
/// `--hold` waiting before the exit.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_particles/minecraft2.dart' show vertexBlocks;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show SliceIndex;
import 'package:prismarine_frame/prismarine_frame.dart';

import 'src/alloc_makers.dart';
import 'src/alloc_meter.dart';
import 'src/build_mods.dart';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

/// The snapshot at [path] of [replay]'s route, or null with a line on
/// stderr when this build cannot read it.
GameSnapshot? _snapshotOf(String path, InputReplay replay) {
  try {
    final snap = GameSnapshot.open(path);
    if (snap != null && replay.hashAt(snap.frames) == snap.routeHash) {
      return snap;
    }
  } on Object catch (e) {
    stderr.writeln('alloc_run: $path: $e');
  }
  stderr.writeln(
    'alloc_run: $path is not a snapshot of the route that this build reads; '
    'the replay starts from the route\'s start',
  );
  return null;
}

Future<void> main(List<String> args) async {
  final route = _opt(args, 'route'), sliceArg = _opt(args, 'slice');
  final from = double.tryParse(_opt(args, 'from') ?? '');
  final until = double.tryParse(_opt(args, 'until') ?? '');
  if (route == null || sliceArg == null || from == null || until == null) {
    stderr.writeln(
      'usage: alloc_run --route=<route.jsonl> --slice=<dir> --from=<t> '
      '--until=<t> [--warm=<s>] [--window=<w>x<h>]',
    );
    exit(2);
  }
  final warm = double.tryParse(_opt(args, 'warm') ?? '') ?? 4;
  final plain = args.contains('--plain');
  final clock = switch (_opt(args, 'clock')) {
    final String p => File(p).openSync(mode: FileMode.append),
    null => null,
  };
  final size = RegExp(r'^(\d+)x(\d+)$').firstMatch(_opt(args, 'window') ?? '');
  final width = size == null ? 1920 : int.parse(size[1]!);
  final height = size == null ? 1080 : int.parse(size[2]!);
  registerBuildMods();
  final slice = resolveSlice(sliceArg);
  final replay = InputReplay.file(route);
  late final GameSession g;
  g = GameSession(
    slice,
    time: () => replay.seed + g.clock.floor(),
    store: replay.start!['store'] is String
        ? UserStore(replay.start!['store']! as String, writable: false)
        : null,
    dt: 1 / 60,
    log: (_) {},
  );
  // --snapshot=<file>: the replay starts from that snapshot of the route
  // when this build reads it, else from the route's start.
  final snap = switch (_opt(args, 'snapshot')) {
    final String p => _snapshotOf(p, replay),
    null => null,
  };
  if (snap != null) {
    g.readSnapshot(gameSnapRegistry(), snap.body());
    replay.skipTo(snap.frames);
  } else {
    replay.bootWindow(g);
    bootStart(g, replay.start!);
  }
  final extractor = FrameExtractor(g);
  // The frames before the warm-up tick the game alone, as a fast-forward
  // start does: the replicas start from the first snapshot.
  while (g.runtime.time < from - warm) {
    final dt = replay.beforeTick(g);
    if (dt == null || g.sliceEnded != null) break;
    g.tick(dt);
  }
  // --write-snapshot=<file>: the game at the warm-up's start, for
  // --snapshot.
  if (_opt(args, 'write-snapshot') case final String path) {
    final body = g.writeSnapshot(gameSnapRegistry());
    final frames = replay.played;
    await gameSnapshots.write(
      path,
      snapshotHeader(
        g,
        frames: frames,
        routeHash: replay.hashAt(frames),
        bodyBytes: body.length,
        writeMs: 0,
      ),
      body,
    );
    stdout.writeln('alloc_run: wrote $path at ${g.runtime.time} s');
    exit(0);
  }

  final ops = <InputOp>[];
  // The UI's view reads the store and keeps only what the UI reads, as the
  // player's does with plans built on the build isolate.
  final uiView = GameView(
    SliceIndex(g.slice.root),
    store: extractor.simStore == null ? null : SimStoreReader(),
    plans: false,
  )..onInput = ops.add;
  // The build isolate's replica reads the store, as the player's does.
  final buildView =
      GameView(
          SliceIndex(g.slice.root),
          store: extractor.simStore == null ? null : SimStoreReader(),
        )
        ..onInput = (op) {
          // This replica's releases are the UI's.
          if (op is! ReleaseOp) ops.add(op);
        };
  // The player asks for the overlay model only for a slice whose UI scenes
  // have no assets of their own.
  final uiAssets = uiView.slice.sceneList.any(
    (s) => s.kind == 'ui' && s.fscene != null,
  );
  // With --groups an S2 build is split at each pass group.
  void Function(String)? onGroup;
  final make = sliceSeasonName(slice) == 's2'
      ? exePassesMaker(
          buildView,
          slice,
          width,
          height,
          onGroup: (g) => onGroup?.call(g),
        )
      : await lookMaker(buildView, slice, width, height);
  final blocks = NativePlanBlocks();
  final writer = PlanWriter(sentThroughPort: true, store: blocks);
  vertexBlocks = blocks;
  final reader = PlanReader();

  final mail = ReceivePort();
  final inbox = StreamIterator(mail);
  final post = mail.sendPort;
  // The profile VM exports no embedding API: no meter in a plain run.
  final meter = plain ? null : AllocMeter();
  final sim = PhaseTally('sim'),
      ui = PhaseTally('ui'),
      build = PhaseTally('build');
  // --parts: each isolate's part also split into its steps.
  var parts = args.contains('--parts') ? <String, PhaseTally>{} : null;
  var measuring = false;
  // Ends the stretch of [isolate]'s step [step], and begins the next one
  // when [next].
  void end(PhaseTally isolate, String step, {bool next = false}) {
    if (!measuring) return;
    final bytes = meter!.end();
    isolate.add(meter, bytes);
    parts?.putIfAbsent(step, () => PhaseTally(step)).add(meter, bytes);
    if (next) meter.begin();
  }

  // With --phases the sim's tick is split at each game phase, and the
  // stretch before the first phase is `sim.prelude`.
  var phase = 'prelude';
  // The labels are made before the stretches. A string made inside a
  // stretch would count.
  final labels = <String, String>{};
  String label(String phase) => labels[phase] ??= 'sim.$phase';
  if (args.contains('--phases')) {
    parts ??= <String, PhaseTally>{};
    g.onPhase = (p) {
      if (p.isEmpty) return;
      end(sim, label(phase), next: true);
      phase = p;
    };
  }

  if (args.contains('--groups')) {
    parts ??= <String, PhaseTally>{};
    final names = <String, String>{};
    onGroup = (g) => end(build, names[g] ??= 'build.$g', next: true);
  }

  // With --loads each parse inside the window is written to stderr.
  if (args.contains('--loads')) {
    g.slice.onLoad = (kind, name, ms) {
      if (!measuring) return;
      stderr.writeln(
        'alloc_run: load at ${g.runtime.time.toStringAsFixed(3)} s in '
        '${g.phase}: $kind $name, ${ms.toStringAsFixed(1)} ms',
      );
    };
  }

  int? released;
  String? scene;
  var frames = 0;
  while (g.runtime.time < until && g.sliceEnded == null) {
    final inWindow = g.runtime.time >= from;
    measuring = inWindow && !plain;
    if (inWindow) scene ??= uiView.bottomScene ?? '';
    clock
      ?..writeStringSync('{"t":${g.runtime.time}}\n')
      ..flushSync();
    // The UI's hosts from its replica, which the player sends only when
    // they change.
    final active = [
      for (final s in uiView.active)
        (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
    ];
    final shown = firstDrawn3dScene(uiView.slice, active);
    final req = DrawRequest(
      shown,
      {
        for (final s in active)
          if (s.name.toLowerCase().startsWith('ui_') || !s.hidden)
            s.name.toLowerCase(),
      }..remove(shown?.toLowerCase()),
      overlay: !uiAssets,
    );
    final input = [...ops];
    ops.clear();

    // The sim.
    if (measuring) meter!.begin();
    applyInput(g, input);
    final dt = replay.beforeTick(g);
    if (dt == null) break;
    phase = 'prelude';
    g.tick(dt);
    if (parts != null) {
      end(sim, g.onPhase == null ? 'sim.tick' : label(phase), next: true);
    }
    post.send((extractor.extract(), extractor.extractDraw(req)));
    end(sim, 'sim.send');
    await inbox.moveNext();
    final (snap, draw) = inbox.current as (FrameSnapshot, DrawFrame);

    // The UI forwards the frame and applies it.
    if (measuring) meter!.begin();
    post.send((snap, draw));
    if (parts != null) end(ui, 'ui.forward', next: true);
    uiView
      ..apply(snap)
      ..applyDraw(draw);
    end(ui, 'ui.apply');
    await inbox.moveNext();
    final (snapB, drawB) = inbox.current as (FrameSnapshot, DrawFrame);

    // The build isolate.
    if (measuring) meter!.begin();
    if (released != null) writer.release(released);
    buildView
      ..apply(snapB)
      ..applyDraw(drawB);
    if (parts != null) end(build, 'build.apply', next: true);
    final (plan, potential) = make(dt);
    if (parts != null) end(build, 'build.make', next: true);
    post.send(writer.write(plan, potential));
    end(build, 'build.write');
    await inbox.moveNext();
    final message = inbox.current as PlanMessage;

    // The UI reads the plan.
    if (measuring) meter!.begin();
    reader.read(message);
    released = message.index - 1;
    end(ui, 'ui.read');
    if (measuring) {
      for (final t in parts?.values ?? const <PhaseTally>[]) {
        t.frameDone();
      }
      sim.frameDone();
      ui.frameDone();
      build.frameDone();
      frames++;
    }
  }
  mail.close();
  final hold = double.tryParse(_opt(args, 'hold') ?? '');
  if (hold != null) {
    stdout.writeln('alloc_run: the window ended; holding $hold s');
    await Future<void>.delayed(Duration(milliseconds: (hold * 1000).round()));
  }
  stdout.writeln(
    jsonEncode({
      'scene': scene,
      'frames': frames,
      'to': g.runtime.time,
      'sim': sim.toJson(),
      'ui': ui.toJson(),
      'build': build.toJson(),
      if (parts != null)
        'parts': {for (final t in parts.values) t.name: t.toJson()},
    }),
  );
  await stdout.flush();
  exit(0);
}
