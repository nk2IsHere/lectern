// The game simulation on its own isolate: the
// SimHost runs there; the player's UI isolate sends input and frame
// requests and receives each frame's snapshot, so the game's tick overlaps
// the UI's paint (real time runs one frame ahead, `pipelined`).
import 'dart:async';
import 'dart:ffi';
import 'dart:io' show Platform;
import 'dart:isolate';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:mcsm_audio/mcsm_audio.dart' show AudioSink;
import 'package:mcsm_audio_out/mcsm_audio_out.dart' show RemoteAudioSink;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show PlayerMods;
import 'package:mcsm_runtime/mcsm_runtime.dart' show EventLog;
import 'package:prismarine_jobs/prismarine_jobs.dart' show raiseThreadQos;

import '../app/debug/fast_forward.dart';
import '../app/debug/game_info.dart';
import '../app/launch/args.dart';
import '../app/mods/programs/mod_programs.dart';
import '../app/mods/programs/running_mods.dart';
import '../mods.dart';
import 'sim_client.dart';
import 'sim_host.dart';

/// One game frame from the sim isolate: its snapshot, the bridge's answer
/// (sections timed, the run trace's fields) and the draw answers for the
/// hosts the player had when it asked; [dt] is the frame's step. A frame
/// that changes the shown 3D scene holds the bridge and the draw answers
/// (null both) until the player shows that scene's host
/// ([IsolateSim.present]): the scene's sounds start with its picture, as
/// in one isolate (and in the exe, whose scene load blocks its frame).
typedef SimFrame = ({
  double dt,
  FrameSnapshot core,
  AfterFrame? after,
  DrawFrame? draw,
});

/// The sim on its own isolate.
class IsolateSim implements SimClient {
  IsolateSim._(this._isolate, this._send, this._replies, this.scripted);

  /// The reader of the sim's event ring.
  final _events = EventRingReader();

  /// Spawns the sim isolate and opens the game there as [a] (or [start])
  /// says; its log lines come to [log]; [onError] hears a crash.
  static Future<IsolateSim> spawn(
    PlayerArgs a, {
    required void Function(String) log,
    SimStart? start,
    void Function(String error)? onError,
  }) async {
    final replies = ReceivePort(), errors = ReceivePort();
    final exits = ReceivePort();
    // An uncaught error is the sim's crash, which [errors] reports. The
    // isolate stays alive after it until [close] kills it. Its frame store
    // is freed with the isolate, and the build and UI isolates read the
    // store's slots in place until the session closes them.
    final isolate = await Isolate.spawn(
      _main,
      (
        replies.sendPort,
        a,
        start,
        // The menu's hidden sessions run without the mods' Lua.
        a.modsRoot == null ? null : PlayerMods.root,
        [
          for (final m in ModPrograms.running.values)
            if (m.hasGame) m,
        ],
      ),
      onError: errors.sendPort,
      onExit: exits.sendPort,
      errorsAreFatal: false,
      debugName: 'mcsm sim',
    );
    final ready = Completer<(SendPort, bool)>();
    late final IsolateSim sim;
    errors.listen((e) {
      final m = e is List ? '${e.first}\n${e.length > 1 ? e[1] : ''}' : '$e';
      if (!ready.isCompleted) {
        ready.completeError(StateError('sim isolate: $m'));
        return;
      }
      sim._fail('sim isolate: $m');
      onError?.call(m);
    });
    // An isolate that ends without an error (killed, Isolate.exit): its
    // requests would never be answered.
    exits.listen((_) {
      const m = 'the sim isolate exited';
      if (!ready.isCompleted) {
        ready.completeError(StateError(m));
        return;
      }
      if (sim._closing || sim._failed != null) return;
      sim._fail(m);
      onError?.call(m);
    });
    replies.listen((m) {
      switch (m) {
        case ('ready', final SendPort p, final bool scripted):
          ready.complete((p, scripted));
        case ('log', final String line):
          log(line);
        case ('reply', final int id, final Object? value):
          // The frames' events from the sim's ring, in the replies' order.
          switch (value) {
            case final FrameSnapshot f:
              sim._events.fill(f);
            case (dt: _, core: final FrameSnapshot f, after: _, draw: _):
              sim._events.fill(f);
          }
          sim._pending.remove(id)?.complete(value);
          if (sim._pending.isEmpty) sim.onIdle?.call();
        case ('progress', final int id, final double t):
          sim._progress[id]?.call(t);
        case ('error', final int id, final String error):
          sim._pending.remove(id)?.completeError(StateError(error));
      }
    });
    final (port, scripted) = await ready.future;
    sim = IsolateSim._(isolate, port, [replies, errors, exits], scripted);
    return sim;
  }

  final Isolate _isolate;
  final SendPort _send;
  final List<ReceivePort> _replies;

  @override
  final bool scripted;

  int _ids = 0;
  final _pending = <int, Completer<Object?>>{};

  /// Whether the sim works on a request. A pipelined frame's tick runs while
  /// the UI records the frame before, where a collection would stop it
  /// (GcPacing.othersBusy).
  bool get busy => _pending.isNotEmpty;

  /// Called when the sim answered the last request in flight.
  void Function()? onIdle;
  final _progress = <int, void Function(double)>{};
  final _ops = <InputOp>[];
  String? _failed;
  bool _closing = false;

  void _fail(String m) {
    _failed = m;
    for (final c in _pending.values) {
      c.completeError(StateError(m));
    }
    _pending.clear();
  }

  Future<T> _call<T>(String kind, [Object? arg]) {
    if (_failed case final f?) return Future.error(StateError(f));
    final id = ++_ids;
    final c = _pending[id] = Completer<Object?>();
    _send.send((kind, id, arg));
    return c.future.then((v) => v as T);
  }

  /// The ops queued since the last request (they go with it).
  List<InputOp> _takeOps() {
    if (_ops.isEmpty) return const [];
    final ops = [..._ops];
    _ops.clear();
    return ops;
  }

  /// [req] for a message: null when it is the request sent last (the sim
  /// keeps it; perf: the request and its set copied each frame).
  DrawRequest? _changed(DrawRequest req) {
    if (identical(req, _sentRequest)) return null;
    return _sentRequest = req;
  }

  DrawRequest? _sentRequest;

  @override
  bool get inline => false;

  @override
  EventLog? get sharedLog => null;

  @override
  void post(InputOp op) => _ops.add(op);

  @override
  Future<FrameSnapshot> snapshot() =>
      _call<FrameSnapshot>('snapshot', _takeOps());

  /// The next game frame of [dt] seconds: the ops queued so far applied
  /// first, then the tick, the bridge ([trace]: the run trace's fields) and
  /// the draw answers for [req].
  Future<SimFrame> frame(double dt, DrawRequest req, {bool trace = false}) =>
      _call<SimFrame>('frame', (dt, _takeOps(), _changed(req), trace));

  /// A held frame's rest ([SimFrame]), once the player synced its hosts:
  /// the bridge ([trace]: the run trace's fields), then the draw answers
  /// for [req]. Asked before the next [frame] (the sim serves in order).
  Future<(AfterFrame, DrawFrame)> present(
    DrawRequest req, {
    bool trace = false,
  }) => _call<(AfterFrame, DrawFrame)>('present', (_changed(req), trace));

  @override
  FutureOr<FrameSnapshot> tick(double dt) =>
      throw UnsupportedError('an isolate sim steps by frame()');

  @override
  FutureOr<AfterFrame> after({bool trace = false}) =>
      throw UnsupportedError('an isolate sim steps by frame()');

  @override
  FutureOr<DrawFrame> draw(DrawRequest req) =>
      _call<DrawFrame>('draw', (_takeOps(), _changed(req)));

  @override
  void startAudio(AudioSink? output) => _send.send((
    'audio',
    0,
    // Sendable as a whole (a SendPort and the native mixer's address).
    output is RemoteAudioSink ? output : null,
  ));

  @override
  Future<FastForwardResult> fastForward(
    FastForwardTarget target, {
    void Function(double time)? onProgress,
  }) {
    final id = _ids + 1;
    if (onProgress != null) _progress[id] = onProgress;
    return _call<FastForwardResult>('ff', (
      _takeOps(),
      target,
    )).whenComplete(() => _progress.remove(id));
  }

  @override
  Future<List<InfoSection>> info() => _call('info');

  @override
  Future<List<(String, String)>> gameSaves() => _call('saves');

  @override
  Future<String?> routeLines() => _call('route');

  @override
  void recordTo(String path) => _send.send(('recordTo', 0, path));

  @override
  Future<String> dump(
    String runDir, {
    List<int>? screenshot,
    List<String> notes = const [],
  }) => _call('dump', (runDir, screenshot, notes));

  @override
  Future<String?> saveHere(String runDir) => _call('saveHere', runDir);

  @override
  Future<void> branch(String slot, String script) =>
      _call('branch', (slot, script));

  @override
  Future<List<String>> captureReport(String outDir) => _call('report', outDir);

  @override
  Future<int> engineProblems() => _call('problems');

  @override
  Future<String> eventsJson() => _call('events');

  /// Tests: makes the sim isolate crash (an uncaught error there) or, with
  /// [exit], end without one.
  @visibleForTesting
  void debugCrash({bool exit = false}) => _send.send(('crash', 0, exit));

  @override
  Future<void> close() async {
    _closing = true;
    if (_failed == null) {
      // A crash heard while the close is out fails it; the sim is gone
      // either way, and the player's teardown doesn't await the close.
      await _call<Object?>('close')
          .timeout(const Duration(seconds: 5), onTimeout: () => null)
          .catchError((Object _) => null);
    }
    _isolate.kill();
    for (final p in _replies) {
      p.close();
    }
  }

  /// The sim isolate: opens the game, then serves requests in order.
  static Future<void> _main(
    (SendPort, PlayerArgs, SimStart?, String?, List<RunningMod>) args,
  ) async {
    final (reply, a, start, modsRoot, running) = args;
    PlayerMods.root = modsRoot;
    // Keeps the isolate alive after a crash ends the request loop.
    final alive = RawReceivePort();
    registerBuildMods(running: running);
    final host = SimHost.open(
      a,
      log: (m) => reply.send(('log', m)),
      start: start,
      shareLog: false,
    );
    RemoteAudioSink? sink;
    // The draw request sent last: a message without one means it again.
    DrawRequest? lastRequest;
    final port = ReceivePort();
    reply.send(('ready', port.sendPort, host.script != null));
    final sendClock = Stopwatch();
    await for (final msg in port) {
      final (String kind, int id, Object? arg) = msg as (String, int, Object?);
      // Work of this request that may run after its answer is sent.
      void Function()? afterReply;
      try {
        final Object? value;
        switch (kind) {
          case 'frame':
            // The game's frame is the player's frame: its thread has the
            // frame's role (Dart may run the isolate on any pool thread, so
            // it is set per frame). By default a busy machine can put it on
            // the efficiency cores or below the UI's threads.
            raiseThreadQos();
            final (dt, ops, sent, trace) =
                arg! as (double, List<InputOp>, DrawRequest?, bool);
            final req = lastRequest = sent ?? lastRequest!;
            host.input(ops);
            // A scene add waits for its scene's reads on the workers (the
            // exe's loading thread's), so its tick reads none of them.
            await host.loadsBeforeTick();
            // Pipelined: the frame is presented about one frame from now.
            sink?.delay = dt;
            final core = host.tick(dt);
            // Another 3D scene shown: its host may still be loading on the
            // player's side; the bridge and the draw wait for 'present'.
            final held = host.extractor.switchesShown(req);
            final after = held
                ? null
                : host.after(trace: trace, deferBridge: true);
            // A replayed route steps its own recorded dt.
            value = (
              dt: host.lastDt,
              core: core,
              after: after,
              draw: held ? null : host.draw(req),
            );
            // The audio bridge once the frame is on its way: the player's
            // next request doesn't wait for it.
            if (!held) afterReply = host.updateBridge;
          case 'present':
            final (sent, trace) = arg! as (DrawRequest?, bool);
            final req = lastRequest = sent ?? lastRequest!;
            final after = host.after(trace: trace, deferBridge: true);
            value = (after, host.draw(req));
            afterReply = host.updateBridge;
          case 'snapshot':
            host.input(arg! as List<InputOp>);
            value = host.snapshot();
          case 'draw':
            final (ops, sent) = arg! as (List<InputOp>, DrawRequest?);
            final req = lastRequest = sent ?? lastRequest!;
            host.input(ops);
            value = host.draw(req);
          case 'crash':
            if (arg == true) Isolate.exit();
            Timer.run(() => throw StateError('debug crash on the sim isolate'));
            continue;
          case 'audio':
            sink = arg as RemoteAudioSink?;
            host.startAudio(sink);
            continue;
          case 'ff':
            final (ops, target) = arg! as (List<InputOp>, FastForwardTarget);
            host.input(ops);
            value = await host.fastForward(
              target,
              onProgress: (t) => reply.send(('progress', id, t)),
            );
          case 'info':
            value = host.info();
          case 'saves':
            value = host.gameSaves();
          case 'route':
            value = host.routeLines();
          case 'recordTo':
            host.recordTo(arg! as String);
            continue;
          case 'dump':
            final (dir, png, notes) =
                arg! as (String, List<int>?, List<String>);
            value = host.dump(dir, screenshot: png, notes: notes);
          case 'saveHere':
            value = host.saveHere(arg! as String);
          case 'branch':
            final (slot, script) = arg! as (String, String);
            host.branch(slot, script);
            value = null;
          case 'report':
            value = host.captureReport(arg! as String);
          case 'problems':
            value = host.engineProblems;
          case 'events':
            value = host.eventsJson();
          case 'close':
            host.close();
            reply.send(('reply', id, null));
            port.close();
            alive.close();
            return;
          default:
            throw StateError('unknown sim request $kind');
        }
        if (kind == 'frame' && host.extractor.timesParts) {
          // The frame message's copy, in the next frame's timings.
          sendClock
            ..reset()
            ..start();
          reply.send(('reply', id, value));
          host.timeSection('sim.send', sendClock.elapsedMicroseconds / 1000);
        } else {
          reply.send(('reply', id, value));
        }
      } catch (e, st) {
        reply.send(('error', id, '$e\n$st'));
        continue;
      }
      // Outside the try: its request is answered, so an error here ends the
      // request loop (the player hears it as a sim crash).
      afterReply?.call();
    }
  }
}

/// The calling thread's CPU time in nanoseconds (macOS
/// `clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)`, Linux `clock_gettime`
/// of the same clock), or null elsewhere. With the wall time of the same span it tells
/// a thread that ran slowly from one that waited (perf: the player's sim).
int? threadCpuNanos() {
  final f = _threadCpu;
  return f == null ? null : f();
}

final int Function()? _threadCpu = () {
  try {
    if (Platform.isMacOS) {
      final f = DynamicLibrary.process()
          .lookupFunction<Uint64 Function(Int32), int Function(int)>(
            'clock_gettime_nsec_np',
          );
      return () => f(16); // CLOCK_THREAD_CPUTIME_ID
    }
    if (Platform.isLinux) {
      final lib = DynamicLibrary.process();
      final get = lib
          .lookupFunction<
            Int32 Function(Int32, Pointer<Int64>),
            int Function(int, Pointer<Int64>)
          >('clock_gettime');
      // A timespec of two longs, made once for the thread clock's reads.
      final ts = lib
          .lookupFunction<
            Pointer<Int64> Function(IntPtr),
            Pointer<Int64> Function(int)
          >('malloc')(16);
      return () {
        get(3, ts); // CLOCK_THREAD_CPUTIME_ID
        return ts[0] * 1000000000 + ts[1];
      };
    }
  } on Object {
    return null;
  }
  return null;
}();

/// The calling thread's retired instructions and cycles so far (macOS
/// `thread_selfcounts`), or null elsewhere. Cycles over CPU time are the
/// core's clock (a P core ~3.3 GHz, an E core under 2.5); instructions over
/// cycles show memory stalls (perf: the player's sim).
(int, int)? threadCounts() {
  final f = _selfCounts;
  final b = _countsBuf;
  if (f == null || b == null || f(1, b, 16) != 0) return null;
  return (b[0], b[1]);
}

final int Function(int, Pointer<Uint64>, int)? _selfCounts = () {
  if (!Platform.isMacOS) return null;
  try {
    return DynamicLibrary.process().lookupFunction<
      Int32 Function(Int32, Pointer<Uint64>, IntPtr),
      int Function(int, Pointer<Uint64>, int)
    >('thread_selfcounts');
  } on Object {
    return null;
  }
}();

// One process-lifetime buffer per isolate (libc malloc; never freed).
final Pointer<Uint64>? _countsBuf = () {
  if (!Platform.isMacOS) return null;
  try {
    return DynamicLibrary.process().lookupFunction<
      Pointer<Uint64> Function(IntPtr),
      Pointer<Uint64> Function(int)
    >('malloc')(16);
  } on Object {
    return null;
  }
}();
