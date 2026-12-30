// Each frame's plan built on an isolate of its own (the build isolate):
// it keeps a replica of the game in step with the UI's, fed with the same
// snapshots and draw answers in the same order, builds each frame's plan
// there and sends it back through the plan codec, so the UI isolate only
// records it (docs/areas/perf.md "The process model").
import 'dart:async';
import 'dart:io' show Platform;
import 'dart:isolate';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_particles/minecraft2.dart'
    show ParticleWorkers, vertexBlocks;
import 'package:mcsm_paths/mcsm_paths.dart' show PlayerMods;
import 'package:mcsm_runtime/mcsm_runtime.dart' show SliceIndex;
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_jobs/prismarine_jobs.dart' show raiseThreadQos;
import 'package:prismarine_loop/prismarine_loop.dart';

import '../../mods.dart';
import '../../sim/isolate_sim.dart' show threadCpuNanos;
import '../mods/programs/mod_programs.dart';
import '../mods/programs/running_mods.dart';
import 'frame_plan_maker.dart';
import 'plan_maker.dart';
import 'plan_trace.dart';

/// The UI side of the build isolate (the frame plans built off the UI
/// isolate, over a replica of the game kept in step with the UI's).
class BuildIsolate {
  BuildIsolate._(
    this._isolate,
    this._send,
    this._ports,
    this._post,
    this._log,
    this._exited,
  );

  /// Spawns the build isolate over [slice]: its log lines go to [log]; the
  /// ops its replica owes the sim (touches, log lines) and the pose
  /// releases it allows go to [post].
  /// [kind]: the builder the slice asks for.
  static Future<BuildIsolate> spawn(
    String slice, {
    required void Function(String) log,
    required void Function(InputOp op) post,
    RenderPrefs prefs = const RenderPrefs(),
    required PlanKind kind,
  }) async {
    final replies = ReceivePort(), errors = ReceivePort();
    final exits = ReceivePort();
    final isolate = await Isolate.spawn(
      _main,
      (
        replies.sendPort,
        slice,
        prefs,
        kind,
        PlayerMods.root,
        [...ModPrograms.running.values],
      ),
      onError: errors.sendPort,
      onExit: exits.sendPort,
      debugName: 'mcsm plan build',
    );
    // A port closed without the exit message gives null.
    final exited = exits.first.then<Object?>(
      (m) => m,
      onError: (Object _) => null,
    );
    final ready = Completer<SendPort>();
    late final BuildIsolate b;
    errors.listen((e) {
      final m = e is List ? '${e.first}\n${e.length > 1 ? e[1] : ''}' : '$e';
      if (!ready.isCompleted) {
        ready.completeError(StateError('build isolate: $m'));
        return;
      }
      b._fail('build isolate: $m');
    });
    replies.listen((m) {
      switch (m) {
        case ('ready', final SendPort p):
          ready.complete(p);
        case ('log', final String line):
          log(line);
        default:
          b._reply(m);
      }
    });
    final port = await ready.future;
    return b = BuildIsolate._(
      isolate,
      port,
      [replies, errors, exits],
      post,
      log,
      exited,
    );
  }

  final Isolate _isolate;

  /// Completes when the isolate has ended.
  final Future<Object?> _exited;
  final SendPort _send;
  final List<ReceivePort> _ports;
  final void Function(InputOp op) _post;
  final void Function(String) _log;
  final _reader = PlanReader();
  int _ids = 0;
  final _builds = <int, Completer<BuiltPlan>>{};
  final _warms = <int, (Completer<void>, void Function(List<DrawPlan>))>{};
  final _aheads = <int, Completer<AheadChunk>>{};
  String? _failed;

  /// The UI replica's pose releases, held until this replica applied the
  /// frame that allows them: neither replica may read a block the sim has
  /// back.
  final _held = <ReleaseOp>[];

  /// The last snapshot frame this isolate's replica applied.
  int applied = -1;

  /// The UI's time forwarding snapshots and draw answers (ms, the copy a
  /// SendPort makes), since last taken: profiles.
  double forwardMs = 0;

  void _fail(String m) {
    _failed = m;
    for (final c in _builds.values) {
      c.completeError(StateError(m));
    }
    for (final (c, _) in _warms.values) {
      c.completeError(StateError(m));
    }
    for (final c in _aheads.values) {
      c.completeError(StateError(m));
    }
    _builds.clear();
    _warms.clear();
    _aheads.clear();
  }

  void _reply(Object? m) {
    switch (m) {
      case ('applied', final int frame, final List<InputOp> ops):
        applied = frame;
        ops.forEach(_post);
        while (_held.isNotEmpty && _held.first.frame <= frame) {
          _post(_held.removeAt(0));
        }
      case (
        'built',
        final int id,
        final PlanMessage? message,
        final List<String> warnings,
        final Map<String, double> timings,
        final String? lookEntry,
        final String? error,
      ):
        // Read now, in arrival order: each message may name objects the
        // next ones refer to.
        final sw = Stopwatch()..start();
        final recvAt = PlanTrace.on ? PlanTrace.now : 0;
        final read = message == null ? null : _reader.read(message);
        if (PlanTrace.on) _log('plan-recv $id $recvAt ${PlanTrace.now}');
        final c = _builds.remove(id);
        if (error != null) {
          c?.completeError(StateError(error));
          return;
        }
        c?.complete(
          BuiltPlan(
            read?.$1,
            message: message?.index,
            potential: read?.$2 ?? const [],
            warnings: warnings,
            lookEntry: lookEntry,
            timings: {
              ...timings,
              'decode': sw.elapsedMicroseconds / 1000,
              'count.planInts': (message?.intCount ?? 0).toDouble(),
              'count.plan.newPasses': read?.$1 == null
                  ? 0
                  : _reader.newPasses.toDouble(),
              // Plans arrive between the UI's frames, so a profile frame
              // may sum two: this counts them.
              'count.plans': 1,
            },
          ),
        );
      case (
        'warmed',
        final int id,
        final PlanMessage? m,
        final bool done,
        final String? e,
      ):
        final recvAt = PlanTrace.on ? PlanTrace.now : 0;
        final draws = m == null ? null : _reader.read(m).$2;
        if (PlanTrace.on) _log('warm-recv $id $recvAt ${PlanTrace.now}');
        final w = done || e != null ? _warms.remove(id) : _warms[id];
        if (w != null && e != null) {
          w.$1.completeError(StateError(e));
        } else if (w != null) {
          w.$2(draws ?? const []);
          if (done) w.$1.complete();
        }
      case (
        'ahead',
        final int id,
        final PlanMessage? m,
        final bool done,
        final List<String> computes,
        final double ms,
        final String? e,
      ):
        final draws = m == null ? null : _reader.read(m).$2;
        final c = _aheads.remove(id);
        aheadMs += ms;
        if (e != null) {
          c?.completeError(StateError(e));
        } else {
          c?.complete((draws ?? const [], done, computes));
        }
    }
  }

  /// Sends [f] to the build isolate's replica (before the UI's replica
  /// applies it), without what the builder never reads.
  void forward(FrameSnapshot f) {
    final sw = Stopwatch()..start();
    _send.send(('snap', _slim(f)));
    forwardMs += sw.elapsedMicroseconds / 1000;
    if (PlanTrace.on && sw.elapsedMicroseconds > 1000) {
      _log('snap-fwd ${f.frame} ${PlanTrace.now} ${sw.elapsedMicroseconds}');
    }
  }

  /// The UI no longer reads any plan before message [message] (the render
  /// host's runs): the builder frees blocks only those named.
  void released(int message) => _send.send(('released', message));

  /// Sends the draw answers [d] (before the UI's replica applies them).
  void forwardDraw(DrawFrame d) {
    final sw = Stopwatch()..start();
    _send.send(('draw', d));
    forwardMs += sw.elapsedMicroseconds / 1000;
  }

  /// The run's own render settings anew (the F1 panel; the builder puts
  /// them over the game's prefs from its next frame).
  void setPrefs(Map<String, String> prefs) => _send.send(('prefs', prefs));

  /// The agents that the screens of play draw in the renderer's place
  /// (PlanMaker.hostHidden).
  void setHostHidden(Set<String> agents) =>
      _send.send(('hidden', agents.toList()));

  /// The offset and the easing of the drawn camera
  /// (PlanMaker.cameraShift).
  void setCameraShift(CameraShift? shift) => _send.send(('camera', shift));

  /// Drops [scene]'s listing ahead of its open (FramePlanMaker.forgetAhead):
  /// its loads were given back, so a later prediction lists it anew.
  void forgetAhead(String scene) => _send.send(('forgetAhead', scene));

  /// Counts [scene]'s agents as seen (FramePlanMaker.markSeen) before the
  /// next plan's build.
  void markSeen(String scene) => _send.send(('seen', scene));

  /// Runs the first-frame reads of [scene]'s hidden agents
  /// (FramePlanMaker.readHidden) before the next plan's build.
  void readHidden(String scene) => _send.send(('readHidden', scene));

  /// Holds the UI replica's [op] until this replica applied its frame.
  void release(ReleaseOp op) {
    if (op.frame <= applied) {
      _post(op);
    } else {
      _held.add(op);
    }
  }

  /// The plan of the frame forwarded last, with a game step of [step],
  /// sized as FramePlanMaker.make sizes it for [aspect] and [window].
  Future<BuiltPlan> build(double step, double? aspect, [(int, int)? window]) {
    if (_failed case final f?) return Future.error(StateError(f));
    final id = ++_ids;
    final c = _builds[id] = Completer<BuiltPlan>();
    if (PlanTrace.on) _log('plan-ask $id ${PlanTrace.now}');
    _send.send(('build', id, (step, aspect, window)));
    return c.future;
  }

  /// Lists what every agent of [scene] could draw (FramePlanMaker
  /// .sceneDraws) in chunks of about [budgetMs] of the build isolate's time.
  /// The build isolate sends each chunk as it is listed and [onChunk]
  /// receives it. Completes after the last chunk.
  Future<void> sceneDraws(
    String scene,
    double budgetMs,
    void Function(List<DrawPlan> draws) onChunk,
  ) {
    if (_failed case final f?) return Future.error(StateError(f));
    final id = ++_ids;
    final c = Completer<void>();
    _warms[id] = (c, onChunk);
    _send.send(('warm', id, scene, budgetMs));
    return c.future;
  }

  /// The next of [scene]'s draws while it is added and not shown, listed
  /// for about [budgetMs] between the frames' builds
  /// (FramePlanMaker.warmNext), and whether every agent is listed.
  Future<AheadChunk> warmNext(String scene, double budgetMs) {
    if (_failed case final f?) return Future.error(StateError(f));
    final id = ++_ids;
    final c = _aheads[id] = Completer<AheadChunk>();
    _send.send(('ahead', id, scene, budgetMs));
    return c.future;
  }

  /// The build isolate's time listing [warmNext]'s draws and encoding them
  /// (ms), since last taken: profiles.
  double aheadMs = 0;

  /// Ends the isolate once it has freed its plan blocks. The UI must not read
  /// a plan of this isolate after the call. An isolate that does not end
  /// within 5 s is killed with its blocks.
  Future<void> close() async {
    if (_closing) return;
    _closing = true;
    _fail('the build isolate closed');
    _send.send('close');
    await _exited.timeout(const Duration(seconds: 5), onTimeout: () => null);
    _isolate.kill();
    for (final p in _ports) {
      p.close();
    }
    // Nothing reads the pose blocks any more.
    _held.forEach(_post);
    _held.clear();
  }

  bool _closing = false;

  static Future<void> _main(
    (SendPort, String, RenderPrefs, PlanKind, String?, List<RunningMod>) args,
  ) async {
    final (reply, slice, prefs, kind, modsRoot, running) = args;
    PlayerMods.root = modsRoot;
    registerBuildMods(running: running);
    // The build store's workers run their part of a frame in the frame's role.
    CasterStore.workers = buildWorkers;
    CasterStore.onWorkerThread = raiseThreadQos;
    ParticleWorkers.workers = buildWorkers;
    ParticleWorkers.onThread = raiseThreadQos;
    final ops = <InputOp>[];
    // The replica reads the anchors and the poses from the sim's frame
    // store unless `MCSM_ECS=off`.
    final view =
        GameView(SliceIndex(slice), store: simStoreOn ? SimStoreReader() : null)
          ..onInput = (op) {
            // This replica's releases are the UI's (BuildIsolate.release).
            if (op is! ReleaseOp) ops.add(op);
          };
    final maker = await kind.open(
      view,
      slice,
      prefs: prefs,
      log: (line) => reply.send(('log', line)),
    );
    // Frame roles' bytes in native memory the UI reads in place, freed as
    // the UI reports its runs ('released') and all at the session's end
    // ('close').
    final blocks = NativePlanBlocks();
    final writer = PlanWriter(sentThroughPort: true, store: blocks);
    // The particle fills write their vertices into the store's blocks.
    vertexBlocks = blocks;
    List<InputOp> takeOps() {
      final out = [...ops];
      ops.clear();
      return out;
    }

    // Warnings go once: the UI logs each once, and a kept draw's come with
    // every frame (perf: the list and its strings copied, then formatted,
    // each frame).
    final sentWarnings = <String>{};
    List<String> newWarnings(List<String> all) {
      if (all.isEmpty) return const [];
      List<String>? out;
      for (var i = 0; i < all.length; i++) {
        if (sentWarnings.add(all[i])) (out ??= []).add(all[i]);
      }
      return out ?? const [];
    }

    // The sim's frame store, held slot by slot. A checked build compares
    // each snapshot's slot with the replica and fails at the first
    // difference.
    final store = view.store ?? SimStoreReader();
    final check = Platform.environment['MCSM_ECS_CHECK'] == '1'
        ? SimStoreCheck(store, states: false)
        : null;
    // The snapshots' apply since the last plan, in ms, and the snapshots
    // whose store slot was not there to read.
    var applyMs = 0.0;
    var missed = 0;
    final mem = MemLog('build');
    final trace = PlanTrace.open();
    final port = ReceivePort();
    reply.send(('ready', port.sendPort));
    await for (final msg in port) {
      final start = trace == null ? 0 : PlanTrace.now;
      var kind = 'other';
      switch (msg) {
        case 'close':
          if (check != null) reply.send(('log', check.census));
          store.close();
          vertexBlocks = null;
          blocks.dispose();
          ProgramLook.leaveAll();
          Isolate.exit();
        case ('snap', final FrameSnapshot f):
          kind = 'snap';
          final sw = Stopwatch()..start();
          store.apply(f.store);
          // A store attached with this snapshot sends its slots after it.
          if (view.store != null &&
              f.storeFrame != 0 &&
              !store.has(f.storeFrame)) {
            await store.arrival(f.storeFrame, const Duration(seconds: 1));
          }
          view.apply(f);
          applyMs += sw.elapsedMicroseconds / 1000;
          if (view.store case final s? when s.missed != missed) {
            missed = s.missed;
            if (missed == 1 || missed % 600 == 0) {
              reply.send(('log', _missedLine(f, s)));
            }
          }
          if (check != null) {
            if (check.check(view, f.storeFrame) case final d?) {
              reply.send(('log', d));
              throw StateError(d);
            }
            if (check.compared % 600 == 1) reply.send(('log', check.census));
          }
          reply.send(('applied', f.frame, takeOps()));
        case ('draw', final DrawFrame d):
          view.applyDraw(d);
        case ('released', final int message):
          writer.release(message);
        case ('prefs', final Map<String, String> p):
          maker.prefs = RenderPrefs.fromPrefs(p);
        case ('hidden', final List<String> agents):
          maker.hostHidden = agents.toSet();
        case ('camera', final CameraShift? shift):
          maker.cameraShift = shift;
        case ('forgetAhead', final String scene):
          maker.forgetAhead(scene);
        case ('seen', final String scene):
          maker.markSeen(scene);
        case ('readHidden', final String scene):
          if (maker.readHidden(scene) case final line?) {
            reply.send(('log', line));
          }
        case (
          'build',
          final int id,
          (final double step, final double? aspect, final (int, int)? window),
        ):
          // The UI's frame waits on this: in the frame's role, as the sim.
          raiseThreadQos();
          kind = 'build';
          final sw = Stopwatch()..start();
          // The build's own CPU time: against render.build, whether the
          // thread ran slowly or waited off the CPU.
          final cpu0 = threadCpuNanos();
          try {
            final b = maker.make(step, aspect, window);
            final buildMs = sw.elapsedMicroseconds / 1000;
            final cpu1 = threadCpuNanos();
            final built = trace == null ? 0 : PlanTrace.now;
            final m = writer.write(b.plan, b.potential);
            final encoded = trace == null ? 0 : PlanTrace.now;
            reply.send((
              'built',
              id,
              m,
              newWarnings(b.warnings),
              {
                ...b.timings,
                'build': buildMs,
                if (cpu0 != null && cpu1 != null)
                  'buildCpu': (cpu1 - cpu0) / 1e6,
                'encode': sw.elapsedMicroseconds / 1000 - buildMs,
                'snapApply': applyMs,
              },
              b.lookEntry,
              null,
            ));
            trace?.build(id, start, built, encoded, PlanTrace.now);
            applyMs = 0;
          } catch (e, st) {
            reply.send((
              'built',
              id,
              null,
              const <String>[],
              const <String, double>{},
              null,
              '$e\n$st',
            ));
          }
          if (ops.isNotEmpty) reply.send(('applied', view.frame, takeOps()));
          if (mem.due && maker is FramePlanMaker) {
            reply.send((
              'log',
              mem.line('${maker.census}; codec ${writer.tableSize}'),
            ));
          }
        case ('ahead', final int id, final String scene, final double budget):
          kind = 'ahead';
          final sw = Stopwatch()..start();
          try {
            final (draws, done, computes) = maker.warmNext(scene, budget);
            final m = writer.writeDraws(draws);
            final ms = sw.elapsedMicroseconds / 1000;
            reply.send(('ahead', id, m, done, computes, ms, null));
          } catch (e, st) {
            reply.send((
              'ahead',
              id,
              null,
              true,
              const <String>[],
              0.0,
              '$e\n$st',
            ));
          }
          if (ops.isNotEmpty) reply.send(('applied', view.frame, takeOps()));
        case ('warm', final int id, final String scene, final double budget):
          kind = 'warm';
          try {
            for (var done = false; !done;) {
              final (draws, finished) = maker.sceneDraws(
                scene,
                budgetMs: budget,
              );
              done = finished;
              reply.send(('warmed', id, writer.writeDraws(draws), done, null));
            }
            if (maker is FramePlanMaker && maker.restLine != null) {
              reply.send(('log', maker.restLine));
              maker.restLine = null;
            }
          } catch (e, st) {
            reply.send(('warmed', id, null, true, '$e\n$st'));
          }
          if (ops.isNotEmpty) reply.send(('applied', view.frame, takeOps()));
      }
      trace?.message(kind, start);
    }
  }
}

// alloc-cold: a log line of a frame without a store slot
String _missedLine(FrameSnapshot f, SimStoreReader s) =>
    'build isolate: no sim store slot for frame ${f.frame} '
    '(store frame ${f.storeFrame}), ${s.missed} so far; the plan reads the '
    'slot of store frame ${s.reader?.frame ?? 0}';

/// [f] without what the builder's replica never reads: the event log's
/// tail, the game's phases, the sim's timings and the agents' chore states
/// (the builder reads properties from the property delta; perf: the states
/// were most of each forward's copy).
FrameSnapshot _slim(FrameSnapshot f) => FrameSnapshot(
  time: f.time,
  frame: f.frame,
  clock: f.clock,
  dt: f.dt,
  props: f.props,
  stateOrder: null,
  world: f.world,
  skeletons: f.skeletons,
  scenes: f.scenes,
  liveAgents: f.liveAgents,
  runtimeEntries: f.runtimeEntries,
  propertyAgents: f.propertyAgents,
  visibilityChanged: f.visibilityChanged,
  preloadRequests: f.preloadRequests,
  cameraCurrent: f.cameraCurrent,
  rendered: f.rendered,
  sliceEnded: f.sliceEnded,
  focused: f.focused,
  godMode: f.godMode,
  renderQuality: f.renderQuality,
  renderQualityPref: f.renderQualityPref,
  antiAliasing: f.antiAliasing,
  textureVersion: f.textureVersion,
  textures: f.textures,
  cursorSets: f.cursorSets,
  extensions: f.extensions,
  storeFrame: f.storeFrame,
  store: f.store,
);
