// The game simulation: the GameSession running S1's Lua on the
// slice, its input (script, route, recorder, autopilot) and its audio bridge.
// The player's UI side reads it only through FrameSnapshot / DrawFrame
// (mcsm_game's sim boundary); in real time it runs on its own isolate.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_audio_out/mcsm_audio_out.dart'
    show AudioOutput, RemoteAudioSink, SliceSamples, sliceNativeEngine;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show EventLog;
import 'package:prismarine_audio_out/prismarine_audio_out.dart' show PcmCache;
import 'package:prismarine_jobs/prismarine_jobs.dart' show threadHasFrameRole;
import 'package:prismarine_loop/prismarine_loop.dart';
import 'package:prismarine_snap/prismarine_snap.dart' show SnapRegistry;

import '../app/debug/dump.dart';
import '../app/debug/fast_forward.dart';
import '../app/debug/game_info.dart';
import '../app/debug/saves.dart';
import '../app/launch/args.dart';
import '../app/launch/season_store.dart';
import '../app/run_trace.dart' show traceFields;
import 'audio_preload.dart';
import 'isolate_sim.dart' show threadCounts, threadCpuNanos;
import 'pref_volumes.dart';
import 'snapshot_shadow.dart';

/// The sim's answer after the bridge: sections timed, the run trace's game
/// fields.
typedef AfterFrame = ({
  List<(String, double)> timings,
  Map<String, Object?>? trace,
});

/// How a session starts: the route, script and start a restart or the
/// launcher chose (null: the command line's).
typedef SimStart = ({
  InputReplay? route,
  String? script,
  bool noRoute,
  Map<String, Object?>? start,
  // A `t:` fast-forward target that follows the open: the route's latest
  // snapshot before it is restored instead of booting.
  double? restoreAt,
});

/// A run's time() seed (os.time is it plus the game clock's whole seconds):
/// a replayed route's (its header), else --seed, else a capture's
/// [fixedTimeSeed] (the same frames every run) or a live run's start epoch
/// ([now]), as the exe's time(). Never 0 for a new run: the exe's time()
/// never is, and 0 sticks the engine RNG at 0 (lua-runtime.md "The all-zero
/// state").
int runTimeSeed(PlayerArgs a, InputReplay? replay, {DateTime? now}) =>
    replay?.seed ??
    a.seed ??
    (a.capture != null
        ? fixedTimeSeed
        : (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000);

/// The game side of a player session.

final _everyLua = Platform.environment['MCSM_EVERY_LUA'];
final _jobLog = Platform.environment['MCSM_JOB_LOG'] == '1';

class SimHost {
  final _mem = MemLog('sim');

  SimHost._(this.game, this.args, this.extractor, this._log);

  final GameSession game;
  final PlayerArgs args;
  final FrameExtractor extractor;
  final void Function(String) _log;

  /// `--input`'s script, fed before each game tick.
  InputScriptRunner? script;

  /// The run's os.time seed; the route a fast-forward replays; the run's
  /// own recording (real time, when the run keeps its record for diagnosis,
  /// [PlayerArgs.diagnostics]).
  int seed = 0;
  InputReplay? route;
  InputRecorder? recorder;

  /// Answers struggles and QTEs: in a fast-forward always and as fast as
  /// the prompts allow; in real time when the panel's toggle is on, and
  /// then for someone watching ([Autopilot.patient]).
  late final autopilot = Autopilot(game, pad: args.autopilotPad);

  /// The launcher's input device kind, posted at the first focused frame of
  /// a live run (a replayed route carries it already).
  InputKind? _startInput;
  bool autopilotLive = false;

  /// The audio: a bridge from the runtime into lockstep rendering (capture,
  /// `audio.wav`) or the real-time output.
  AudioBridge? bridge;
  LockstepAudio? lockstep;

  /// Real time's audio preload into the decoded-audio cache (`--preload`).
  SimAudioPreload? audioPreload;

  final _phases = <(String, double)>[];
  final _timings = <(String, double)>[];
  final _phaseClock = Stopwatch();
  String? _phase;

  void _closePhase() {
    if (_phase case final p?) {
      _phases.add((p, _phaseClock.elapsedMicroseconds / 1000));
      // The lazy loads it waited on (the frame graph shows them apart).
      if (_phaseLoads > 0) _time('phase.loads.$p', _phaseLoads);
    }
    _phase = null;
    _phaseLoads = 0;
  }

  double _phaseLoads = 0;

  void _time(String section, double ms) => _timings.add((section, ms));

  /// Adds [ms] as [section] to the next frame's timings.
  void timeSection(String section, double ms) => _time(section, ms);

  /// Opens the slice's game as the player's command line [a] says, or as a
  /// restart chose ([start]). [output]: the real-time audio sink (null:
  /// none; a capture renders its own).
  static SimHost open(
    PlayerArgs a, {
    required void Function(String) log,
    SimStart? start,
    bool shareLog = true,
  }) {
    // Distinct dev-log lines once each (a free-walk ScriptError repeats
    // every frame).
    final seen = <String>{};
    final route = start?.route;
    final script = start?.script;
    final noRoute = start?.noRoute ?? false;
    // The route: a recording (.jsonl) replays frame by frame; an input
    // script (.json) runs as --input does.
    var replay = route;
    // A chosen route replaces the command line's.
    final chosen = route != null || script != null || noRoute;
    var scriptPath = chosen ? script : a.input;
    if (!chosen && a.route != null) {
      if (a.route!.endsWith('.jsonl')) {
        replay = InputReplay.file(a.route!);
      } else {
        scriptPath = a.route;
      }
    }
    // os.time: the run's time() seed plus the game clock's whole seconds,
    // so a recording replays the same random numbers.
    final seed = runTimeSeed(a, replay);
    // How the run starts. A replayed route's start reopens its store
    // snapshot read-only; a live start plays on the user store (--saves) and
    // records a snapshot of it for its replays; a route from before starts
    // were recorded keeps the store in memory.
    var runStart = start?.start ?? replay?.start;
    final replayed = runStart?['store'] != null;
    final UserStore? store;
    if (replayed) {
      final path = runStart!['store']! as String;
      // A run copied from another machine without its store snapshot boots
      // on an empty store, and its snapshots, which name the store's
      // bundles, cannot be read (InputReplay's localStorePath looks under
      // this machine's saves/snapshots).
      if (!Directory(path).existsSync()) {
        log(
          'route: its store $path is not on this machine; copy it into '
          '${mcsmPath('saves/snapshots')} for its saves and snapshots',
        );
      }
      store = UserStore(path, writable: false);
    } else if (replay != null && start?.start == null) {
      store = null;
    } else {
      final live = seasonStore(a.saves, a.slice);
      // A jump of the developer tools plays without writing a save.
      final keeps = runStart?['readOnly'] != true;
      store = live == null ? null : UserStore(live, writable: keeps);
      runStart = {
        // The chosen start's fields (a save, a debug button's script and
        // command), recorded for replays.
        ...?runStart,
        'kind': ?runStart?['kind'] ?? a.start,
        if (runStart?['choices'] == null && a.choices != null)
          'choices': a.choices,
        if (runStart?['jesse'] == null && a.jesse != null) 'jesse': a.jesse,
        if (live != null)
          'store': snapshotStore(
            live,
            root: '${Directory(live).absolute.parent.path}/snapshots',
          ),
      };
    }
    GameSession make() {
      late final GameSession game;
      return game = GameSession(
        a.slice,
        store: store,
        log: (m) {
          if (seen.add(m)) log('dev: $m');
        },
        time: () => seed + game.clock.floor(),
        dt: 1 / 60,
        // Real time preloads on worker isolates; captures
        // keep the synchronous loads.
        preload: a.capture == null,
        poseWorkers: GameSession.poseWorkersOfEnvironment(),
      )..debugMenuAllowed = a.developerOptions;
    }

    var game = make();
    // A `t:` target along a recording: its run's latest snapshot before
    // the target, when one fits the route; the
    // fast-forward plays the route on from there.
    final registry = snapshotRegistry();
    GameSnapshot? restored;
    SnapshotTail? tail;
    if (replay != null && a.snapshotRead) {
      if (start?.restoreAt case final at?) {
        if (GameSnapshot.latestBeforeTime(replay, time: at) case final snap?) {
          final sw = Stopwatch()..start();
          try {
            tail = game.readSnapshot(registry, snap.body());
            replay.skipTo(snap.frames);
            restored = snap;
            log(
              'snapshot: ${snap.path} (t ${snap.time.toStringAsFixed(3)}, '
              'route frame ${snap.frames}) read in ${sw.elapsedMilliseconds} ms',
            );
          } on Object catch (e) {
            log(
              'snapshot: ${snap.path} not read ($e); the route from its start',
            );
            game.stopPreloading();
            unawaited(game.runtime.engine.closePoses());
            game = make();
          }
        }
      }
    }
    // The open scenes' reads ahead (and the player's loads ahead of the
    // scenes they lead to) began at their opens, before the snapshot.
    if (restored != null) {
      // Once the restored scene is shown, as at a boot.
      game.aheadOpensAt = game.clock + 2;
      for (final sc in game.scenes.active) {
        game.readAheadFrom(sc.name);
      }
    }
    game.onFrameTime = qteProbe(game, (m) => log('qte: $m'));
    // --render-quality pins what Project.lua passes (RenderSetCurQualityLevel)
    // (a restored game has its pin and level from the snapshot).
    if (a.renderQuality case final q? when restored == null) {
      game
        ..display.renderQualityPin = q
        ..setRenderQuality(q);
    }
    // The sim boundary tracks the game's properties from the start.
    // A player on another isolate reads the one-shot events from a ring.
    final extractor = FrameExtractor(
      game,
      shareLog: shareLog,
      eventRing: !shareLog,
    );
    // Boot after the assignment: RandomSeed reads os.time (the closure
    // above) during boot. An episode slice starts a new game (the
    // prologue) unless --start says otherwise.
    final kind =
        runStart?['kind'] as String? ??
        (game.slice.isEpisode ? 'episode' : 'treehouse');
    runStart = {...?runStart, 'kind': kind};
    if (restored == null) {
      // A replayed route boots on its recorded device (the window); a live
      // run's window arrives as a WindowOp before the first tick.
      replay?.bootWindow(game);
      bootRun(game, runStart);
    }
    // A restored session runs no boot: the start's flag is set here.
    if (runStart['mainMenu'] == true) game.endAtMainMenu = true;
    if (runStart['choices'] case final String c) {
      final asked = runStart['choicesAsked'];
      log(
        'game: earlier episodes\' choices: $c'
        '${asked != null && asked != c ? ' (asked $asked)' : ''}',
      );
    }
    // Capture runs have no window focus to wait for.
    if (a.capture != null) game.controls.focused = true;
    // A real-time run keeps a window of its event log: its replica and its
    // run's events.jsonl have every line (a capture writes the log whole).
    if (a.capture == null) game.runtime.log.window = EventLog.realTimeWindow;
    final runtime = game.runtime;
    final s = SimHost._(game, a, extractor, log)
      ..seed = seed
      ..autopilotLive = a.autopilot
      ..route = replay
      ..dumpAt = a.dumpAt
      .._registry = registry
      .._tail = tail
      ..restored = restored
      ..recorder = a.capture == null && a.diagnostics
          ? (restored == null
                ? InputRecorder(
                    game,
                    seed: seed,
                    slice: a.slice,
                    start: runStart,
                    // The player's renderer posts the duster results.
                    dusters: true,
                  )
                // A restored run records on from the route's frames before
                // the snapshot (its recording is the route's, then its own).
                : InputRecorder.resume(
                    game,
                    seed: seed,
                    lines: replay!.prefixLines(restored.frames),
                    slice: a.slice,
                    start: runStart,
                  ))
          : null;
    // A capture writes its own snapshots only when asked (--snapshots=on or
    // write), under its directory.
    if (a.capture != null && a.snapshotWrite && a.snapshotWriteAsked) {
      s._snapshotsTo('${a.capture}/snapshots');
    }
    if (replay == null && a.inputDevice.kind != InputKind.auto) {
      s._startInput = a.inputDevice.kind;
    }
    // A capture's --dump-at dump goes under its directory.
    s._runDir = a.capture;
    if (scriptPath case final path?) {
      s.script = InputScriptRunner(
        game,
        InputScript.parse(File(path).readAsStringSync()),
      );
    }
    // The game's phases, the slice's lazy loads and the preload pool's jobs
    // reach the profiler with the snapshots.
    game.onPhase = (p) {
      s._closePhase();
      s._phase = p;
      s._phaseClock
        ..reset()
        ..start();
    };
    game.slice.onLoad = (kind, name, ms) {
      s._time('load.$kind', ms);
      if (s._phase != null) s._phaseLoads += ms;
    };
    game.onJobStats = (st) {
      s._time('job.wait.${st.priority.name}', st.waitMs);
      s._time('job.run', st.runMs);
      // `MCSM_JOB_LOG=1`: each worker job by name (a job's parse is the
      // allocation no site profile sees: its isolate is gone by the read).
      if (_jobLog) {
        log(
          'job ${st.priority.name} ${st.label}: '
          '${st.runMs.toStringAsFixed(1)} ms at '
          '${runtime.time.toStringAsFixed(2)} s',
        );
      }
    };
    // A frame that waited on a load the preloader didn't cover (only when
    // preloading: captures load synchronously and log nothing extra).
    if (game.slice.jobs != null) {
      game.slice.onHitch = (kind, name, ms) {
        s._time('hitch.$kind', ms);
        runtime.log.add(runtime.time, 'hitch', {
          'what': '$kind $name',
          'ms': (ms * 100).round() / 100,
        });
      };
    }
    return s;
  }

  /// The audio bridge, after the player's first host sync (as the player
  /// made it): into lockstep rendering in capture (`audio.wav`), else into
  /// [output] (the real-time sink).
  void startAudio(AudioSink? output) {
    final a = args;
    final runtime = game.runtime;
    final log = _log;
    final s = this;
    if (a.audio) {
      void warn(String m) {
        runtime.log.add(runtime.time, 'warning', {'what': m});
        log('warning at ${runtime.time.toStringAsFixed(2)} s: $m');
      }

      // A capture renders the banks that the extensions ask for, as the
      // real-time output plays them.
      final audio = SliceAudio.load(
        a.slice,
        extraBanks: a.capture == null
            ? const []
            : GameExtensions.audioBanksOf(a.slice),
      );
      AudioSink? sink = output;
      if (a.capture != null) {
        final AudioRenderer engine;
        if (a.mixer == 'native') {
          // The native mixer: the same bits as the Dart engine.
          engine = sliceNativeEngine(audio, slice: a.slice);
          engine.problems.forEach(warn);
        } else {
          final samples = SliceSamples(a.slice, extraBanks: audio.extraBanks);
          engine = audio.engine(
            samples.waveform,
            voices: samples.voice,
            log: warn,
          );
        }
        Directory(a.capture!).createSync(recursive: true);
        // MCSM_AUDIO_SESSION=1: every command the bridge sends, with its
        // frame, to audio_session.jsonl (mcsm_audio tool/session_levels.dart
        // replays it offline).
        final session = Platform.environment['MCSM_AUDIO_SESSION'] == '1'
            ? File(
                '${a.capture}/audio_session.jsonl',
              ).openSync(mode: FileMode.write)
            : null;
        sink = s.lockstep = LockstepAudio(
          engine,
          wav: WavWriter('${a.capture}/audio.wav'),
          record: session == null
              ? null
              : (f, c) => session.writeStringSync(
                  '${jsonEncode({'f': f, 'c': commandToJson(c)})}\n',
                ),
        );
      }
      // Real time decodes ahead what the game's preload signals reach (the
      // output's render isolate plays from the same cache).
      final scene = switch (output) {
        final AudioOutput o => o.sceneChanged,
        final RemoteAudioSink o => o.sceneChanged,
        _ => null,
      };
      if (output case final RemoteAudioSink o) o.log = warn;
      if (a.capture == null && a.preload && scene != null) {
        PcmCache.budget = realTimePcmBudget;
        s.audioPreload = SimAudioPreload(game, audio, sceneChanged: scene)
          ..attach();
      }
      if (sink != null) {
        s.bridge = AudioBridge(
          runtime,
          audio.banks,
          sink,
          symbols: audio.symbols,
          log: warn,
          // Only agents of open scenes (the pause menu's music agent exists
          // only while its scene is open).
          agentLive: (n) => game.scenes.findAgent(n)?.alive ?? false,
          // Each module is its scene's entry (episode slices share names).
          entryLive: game.scenes.isLive,
          entrySerial: game.scenes.serialOf,
          scenes: GameAudioScenes(game),
          // MCSM_AUDIO_3D=off: events at FMOD's default 3D attributes (A/B).
          spatial: Platform.environment['MCSM_AUDIO_3D'] != 'off',
        );
        // A restored game's bridge takes the snapshot's channels; what was
        // playing starts again on this output (resync) after the
        // fast-forward that follows, or before the next frame.
        if (_tail case final t?) {
          _tail = null;
          if (t.read(s.bridge!, env: {AudioBridge: s.bridge})) {
            _resyncPending = true;
          }
        }
      }
    }
  }

  /// The player's input, in order (before the next [tick]). While a route
  /// replays, the window's own input (keys, pointer, pad, focus, god mode) is
  /// dropped: the route's frames set all of it, and a stray pointer move
  /// would steer the game off the recording.
  void input(Iterable<InputOp> ops) {
    final live = replaying
        ? ops.where(
            (op) => switch (op) {
              KeyOp() ||
              PostOp() ||
              HostCursorOp() ||
              FocusOp() ||
              PadOp() ||
              WindowOp() ||
              // The route's frames make the recorded run's touches and
              // Render Quality changes at their frames; the replica's own
              // would land at other frames (when this run's player happens
              // to read an agent first).
              TouchOp() ||
              RenderQualityOp() ||
              PrefOp() ||
              // The route's frames give the recorded UI input.
              ExtensionOp() => false,
              // A route that recorded its duster results gives them at
              // their frames; this run's renderer's would come again.
              DusterOp() => !(route?.recordsDust ?? false),
              FlagOp(:final name) => name != 'godMode',
              _ => true,
            },
          )
        : ops;
    final flags = applyInput(game, live);
    if (flags['autopilot'] case final v?) autopilotLive = v;
    if (flags['debugMenu'] case final v?) game.debugMenuAllowed = v;
    // A restart along this run's recording plays live from its target.
    if (flags['routeEnd'] == true) route = null;
  }

  /// [route] still has frames: each [tick] plays the next one (its dt, host
  /// state and events), whatever dt the player asked for — after a
  /// fast-forward (`--start-at`) the rest of the recording plays in real
  /// time, frame for frame as it was recorded, then the window's input takes
  /// over.
  bool get replaying => (route?.remaining ?? 0) > 0;

  /// The dt of the last [tick] (a replayed frame's own).
  double lastDt = 0;

  /// `--dump-at`: the time of the dump the sim writes as it gets there,
  /// under [_runDir] (exact: the frame that reaches it, no screenshot).
  double? dumpAt;
  String? _runDir;

  /// The game's state now, without a tick (after the open, a fast-forward).
  FrameSnapshot snapshot() => extractor.extract(timings: _takeTimings());

  /// The bridge's channels are the game's but not yet on the output (a
  /// restored bridge): [resync] before the next frame.
  bool _resyncPending = false;

  /// Waits, at most [limit], for the reads the next tick's queued scene
  /// adds need (GameSession.loadsBeforeTick: a preloaded scene's on the
  /// workers), timed as `load.adds`: the add then reads none itself.
  Future<void> loadsBeforeTick({
    Duration limit = const Duration(seconds: 3),
  }) async {
    final w = game.loadsBeforeTick;
    if (w == null) return;
    final sw = Stopwatch()..start();
    try {
      await w.timeout(limit);
    } on Object {
      // Too slow, or failed: the tick reads what is missing itself.
    }
    _time('load.adds', sw.elapsedMicroseconds / 1000);
  }

  /// One game frame of [dt] seconds.
  FrameSnapshot tick(double dt) {
    if (_resyncPending) {
      _resyncPending = false;
      bridge?.resync();
    }
    final sw = Stopwatch()..start();
    if (replaying) {
      dt = route!.beforeTick(game)!;
      if (!replaying) {
        _log(
          'route: its last frame plays at '
          '${(game.runtime.time + dt).toStringAsFixed(3)} s (frame '
          '${game.frame + 1}); the window\'s input from there',
        );
      }
    } else {
      // The launcher's input device, as the first event once the game
      // listens (Input.lua's map is on: boot activates it) and the window
      // has focus (the gate would drop it): a pad's or a mouse's, which S1's
      // Input.lua turns into its input mode.
      if (_startInput case final k?
          when game.controls.focused && game.input.isActive('Input')) {
        _startInput = null;
        switch (k) {
          case InputKind.pad:
            // A pad's stick back at rest: Input_OnGamepadEvent.
            game.post(InputEvent(0x400, 0));
          case InputKind.kbm:
            // The middle button (only Input_OnMouseEvent maps it).
            final (x, y) = (game.controls.cursor.x, game.controls.cursor.y);
            game
              ..post(InputEvent(0x302, 0, x: x, y: y))
              ..post(InputEvent(0x302, 1, x: x, y: y));
          case InputKind.auto:
        }
      }
      script?.beforeTick();
      if (autopilotLive) {
        autopilot
          ..patient = true
          ..episodeEnds = true
          ..beforeTick();
      } else {
        game.godNoMash = false;
      }
    }
    lastDt = dt;
    // --profile: the tick's thread CPU, clock and IPC.
    final counted = args.profile != null;
    final cpu0 = counted ? threadCpuNanos() : null;
    final counts0 = counted ? threadCounts() : null;
    // MCSM_EVERY_LUA: Lua run before each tick, as the oracle harness's
    // `every` hook runs it (private/oracle; the S2 acceptance frames hide
    // Ellie's banner this way), so a capture matches those frames.
    if (_everyLua case final code? when code.isNotEmpty) {
      game.runSceneCode(code);
    }
    game.tick(dt);
    if (cpu0 != null) {
      // The tick's own CPU time: against sim.tick, whether the thread ran
      // slowly or waited; its clock and IPC, which core and how stalled
      // (perf).
      final cpu = threadCpuNanos()! - cpu0;
      _time('sim.tickCpu', cpu / 1e6);
      if (threadHasFrameRole() == false) _time('sim.qosLow', 1);
      final counts1 = threadCounts();
      if (counts0 != null && counts1 != null && cpu > 0) {
        final cycles = counts1.$2 - counts0.$2;
        _time('sim.tickGHz', cycles / cpu);
        if (cycles > 0) {
          _time('sim.tickIPC', (counts1.$1 - counts0.$1) / cycles);
        }
      }
    }
    if (dumpAt case final at? when game.runtime.time >= at) {
      dumpAt = null;
      if (_runDir case final dir?) {
        _log('dump (--dump-at): ${dump(dir, notes: const ['dump-at'])}');
      }
    }
    _closePhase();
    if (audioPreload case final p?) {
      final a = Stopwatch()..start();
      p.afterTick();
      _time('audio.preload', a.elapsedMicroseconds / 1000);
    }
    if (_mem.due) {
      _log(
        _mem.line(
          '${game.slice.census}; scenes ${game.scenes.active.length}, '
          'preloaded ${game.preloader?.requested} evicted '
          '${game.preloader?.evicted}; ${game.materialRuntime?.census}; '
          '${game.drawnAgents?.census}; log ${game.runtime.log.lines.length}',
        ),
      );
    }
    final phases = [..._phases];
    _phases.clear();
    final tickMs = sw.elapsedMicroseconds / 1000;
    sw.reset();
    final timings = _takeTimings();
    final snap = extractor.extract(dt: dt, phases: phases, timings: timings);
    // The game's tick and the snapshot's extraction (the sim's own time).
    timings
      ..add(('sim.tick', tickMs))
      ..add(('sim.extract', sw.elapsedMicroseconds / 1000));
    return snap;
  }

  List<(String, double)> _takeTimings() {
    final t = [..._timings];
    _timings.clear();
    return t;
  }

  /// After the player synced its scene hosts: the audio bridge (and, in
  /// capture, the audio up to the runtime's time). Returns the sim sections
  /// timed meanwhile and, with [trace], the run trace's game fields.
  ///
  /// With [deferBridge] (the sim isolate) the bridge is left out: the sim
  /// runs [updateBridge] once it has sent the frame, so the player's next
  /// request doesn't wait for it. Nothing the frame's answer holds reads
  /// what the bridge writes (its own channels, the audio commands, the
  /// footsteps it consumes), so the answer is the same.
  AfterFrame after({bool trace = false, bool deferBridge = false}) {
    if (!deferBridge) updateBridge();
    lockstep?.advanceTo(game.runtime.time);
    return (timings: _takeTimings(), trace: trace ? traceFields(game) : null);
  }

  /// The audio bridge's update for the frame ticked last (its time lands in
  /// the next answer's sections when [after] deferred it).
  void updateBridge() {
    final sw = Stopwatch()..start();
    bridge?.update();
    if (bridge != null) game.extensions.takeSounds(_extensionSound);
    // A fast-forward's sink takes nothing, and the output keeps its volumes.
    if (bridge?.sink case final sink? when sink is! _DropSink) {
      _volumes.apply(game, sink);
    }
    _time('bridge', sw.elapsedMicroseconds / 1000);
    // The frame is complete (game and bridge): a snapshot, when one is due.
    snapshotIfDue();
  }

  /// Plays a sound that an extension started at this frame, on ids apart
  /// from the bridge's. It is no channel of the bridge and a snapshot does
  /// not hold it. An aside start leaves the seeds of the game's events as
  /// they are without it.
  void _playExtensionSound(String event, double volume) {
    final sink = bridge!.sink;
    final at = game.runtime.time;
    final id = _extensionSoundId++;
    // alloc: an extension's sound, a few in an episode
    sink.command(StartEvent(id, event, aside: true), at: at);
    sink.command(channelVolume(id, volume), at: at);
  }

  late final _extensionSound = _playExtensionSound;
  int _extensionSoundId = 1 << 30;
  final _volumes = PrefVolumes();

  // State snapshots: the registry with
  // the bridge's codecs, a restored game's unread tail (the bridge's
  // state), and where and when this run writes its own.
  late SnapRegistry _registry;
  SnapshotTail? _tail;

  /// The snapshot this game was restored from (null: booted).
  GameSnapshot? restored;
  String? _snapshotDir;
  final _schedule = SnapshotSchedule.fromEnvironment();

  /// The game as the schedule reads it.
  late final _scheduled = GameReplaySim(game);
  bool _snapshotFailed = false;

  /// The codecs a player snapshot needs (the game's and the audio
  /// bridge's).
  static SnapRegistry snapshotRegistry() => playerSnapRegistry();

  void _snapshotsTo(String dir) {
    _snapshotDir = dir;
    _schedule.taken(_scheduled);
  }

  /// Writes a snapshot when the schedule says one is due (a capture: it
  /// waits for every frame anyway; real time writes through the shadow).
  void snapshotIfDue() {
    if (_snapshotDir == null || _snapshotFailed) return;
    final why = _schedule.due(_scheduled);
    if (why == null) return;
    _schedule.taken(_scheduled);
    final sw = Stopwatch()..start();
    final Uint8List body;
    try {
      body = game.writeSnapshot(_registry, tail: bridge);
    } on Object catch (e, st) {
      // A state the codecs miss: reported once, and the run goes on
      // without snapshots.
      _snapshotFailed = true;
      _log('snapshot: not written ($e)\n$st');
      return;
    }
    final ms = sw.elapsedMicroseconds / 1000;
    _time('snapshot.write', ms);
    // The route frames so far and their hash: the recording's (a capture
    // without one: its route's, else the frame count).
    final rec = recorder;
    final frames = rec?.frames ?? route?.played ?? game.frame;
    final hash = rec?.routeHash ?? route?.hashAt(frames) ?? 0;
    final header = snapshotHeader(
      game,
      frames: frames,
      routeHash: hash,
      bodyBytes: body.length,
      writeMs: ms,
      reason: why,
    );
    final path = '$_snapshotDir/${snapshotFileName(frames)}';
    final t = game.runtime.time;
    gameSnapshots
        .write(path, header, body, pruneAt: t)
        .then(
          (size) => _log(
            'snapshot ($why) at ${t.toStringAsFixed(2)} s: '
            '${snapshotSize(body.length)} → ${snapshotSize(size)} on disk, '
            'written in ${ms.toStringAsFixed(1)} ms',
          ),
          onError: (Object e) => _log('snapshot: $path not written ($e)'),
        );
  }

  /// The string [a] shows (one isolate: read as the player lays it out).
  /// The game resolved every shown text at the end of its tick; a read here
  /// changes nothing, so what the player draws and when can't move the
  /// game (a resolve evaluates a dialog: visit counts, instance ids).
  String liveText(ViewAgent a) {
    final e = game.slice.agentAt(a.data.index);
    final g = e.scene == null
        ? game.scenes.findAgent(a.name)
        : game.scenes.agentOf(e);
    if (g == null) return '';
    return game.textOf(g);
  }

  /// What the player draws now, for the hosts it has; while a route
  /// replays, at the size of the window it recorded.
  DrawFrame draw(DrawRequest req) =>
      extractor.extractDraw(req, timings: _takeTimings(), replaying: replaying);

  /// The seconds after a skip in which a voice line waits for the next one.
  static const _skimQuiet = 0.8;

  /// Fast-forwards the game's logic to [target] along [route] or the
  /// script; the audio bridge resumes from the state it reaches.
  Future<FastForwardResult> fastForward(
    FastForwardTarget target, {
    void Function(double time)? onProgress,
  }) {
    // A script passes the input gate as in a scripted run (a recording sets
    // the gate itself, frame by frame).
    if (route == null && script != null) game.controls.focused = true;
    // Nothing is asked of the audio cache on the way: what a fast-forward
    // passes never plays (the first frame after asks for its scene).
    final p = audioPreload;
    p?.detach();
    // The bridge follows the game on the way into a sink that drops its
    // commands; at the target what was playing then starts on the output
    // (resync), as it plays in a run that got there in real time, whether
    // the game started at the route's start or at a snapshot.
    final b = bridge;
    final out = b?.sink;
    if (target.skims) b?.leave();
    if (b != null) b.sink = const _DropSink();
    autopilot
      ..patient = false
      ..episodeEnds = false;
    final f = fastForwardGame(
      game,
      target,
      route: route,
      script: script,
      autopilot: autopilot,
      onProgress: onProgress,
      afterTick: b?.update,
    );
    // A capture's audio.wav starts where the fast-forward stops.
    final done = f.whenComplete(() {
      if (lockstep case final l?) {
        l.engine.position = (game.runtime.time * 48000).round();
      }
      if (b != null) {
        b.sink = out!;
        _resyncPending = false;
        target.skims ? b.arrive(quiet: _skimQuiet) : b.resync();
      }
    });
    return p == null ? done : done.whenComplete(p.attach);
  }

  /// The panel's game state sections.
  List<InfoSection> info() => gameInfo(game);

  /// The store's game saves (bundle, its script and checkpoint).
  List<(String, String)> gameSaves() => gameSaveRows(game);

  /// This run's recording so far (JSON lines), if it records.
  String? routeLines() => recorder?.toJsonLines();

  /// The recording goes to [path] as it grows and is no longer kept in
  /// memory.
  void recordTo(String path) {
    _runDir = File(path).parent.path;
    recorder?.recordTo(path);
    // The run's snapshots go beside its recording, written by a shadow
    // game that replays the recording on its own isolate (the playing sim
    // never stops for one).
    if (args.snapshotWrite && recorder != null && _shadow == null) {
      _startShadow('$_runDir/snapshots');
    }
  }

  SnapshotShadowFeed? _shadow;

  void _startShadow(String dir) {
    _shadow = SnapshotShadowFeed(
      recorder!,
      config: {
        'slice': args.slice,
        'dir': dir,
        'restoredFrom': ?restored?.path,
        'renderQuality': ?args.renderQuality,
        'bridge': bridge != null,
        'spatial': Platform.environment['MCSM_AUDIO_3D'] != 'off',
        'mods': ?PlayerMods.root,
      },
      log: _log,
    );
  }

  /// F12: `dumps/<n>/` under [runDir] (state, [screenshot], route).
  String dump(
    String runDir, {
    List<int>? screenshot,
    List<String> notes = const [],
  }) => writeDump(
    Directory(runDir),
    game,
    screenshot: screenshot,
    route: recorder?.toJsonLines(),
    slice: game.slice.root,
    notes: notes,
  ).path;

  /// F5: this run's route to now under [runDir], with the game save of the
  /// moment beside it; null when the run doesn't record.
  String? saveHere(String runDir) {
    final rec = recorder;
    if (rec == null) return null;
    final out = writeDebugSave(
      Directory(runDir),
      route: rec.toJsonLines(),
      t: game.runtime.time,
      frame: game.frame,
      scene: game.scenes.bottomScene?.name ?? '',
      slice: game.slice.root,
    );
    // The game save of this moment beside the route: the load's fallback
    // when the route no longer replays (another build).
    game.saveMoment(UserStore('${out.path}/store'));
    return out.path;
  }

  /// The capture's closing report lines (audio, coverage).
  List<String> captureReport(String outDir) {
    final out = <String>[];
    if (lockstep case final l?) {
      out.add(
        'audio.wav: ${l.wav!.frames} frames (${(l.wav!.frames / 48000).toStringAsFixed(3)} s); audio problems: ${l.engine.problems}',
      );
      // FMOD 1.06 has 64 real channels (more go virtual, not modelled).
      if (l.engine case final AudioEngine e) {
        out.add('audio channels at most: ${e.player.peakChannels}');
      }
    }
    final g = game;
    // The coverage report: every engine name the Lua called, bound or stub.
    final cov = g.apiCalls.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    File('$outDir/coverage.txt').writeAsStringSync(
      [
        'called ${cov.length} (bound ${cov.where((e) => g.apiBound.contains(e.key)).length})',
        for (final e in cov)
          '${g.apiBound.contains(e.key) ? 'B' : '-'} ${e.value.toString().padLeft(6)} ${e.key}',
      ].join('\n'),
    );
    return out;
  }

  /// The engine's problem count (capture's last line).
  int get engineProblems => game.runtime.engine.problems.length;

  /// The event log as JSON lines.
  String eventsJson() => game.runtime.log.toJsonLines();

  /// The session is going: preloading stops, the capture's audio closes.
  /// Ends the session's sim. The player closes its renderer and build
  /// isolate first, since both read the pose store's blocks in place.
  void close() {
    if (extractor.simStore case final s?) _log(s.census);
    _shadow?.close();
    recorder?.close();
    game.dispose();
    lockstep?.wav?.close();
    // The pose store's blocks are native memory as well.
    extractor
      ..poseStore?.dispose()
      ..close();
  }

  /// The run directory's default root (`<data>/runs`).
  static String get runsRoot => mcsmPath('runs');

  void Function(String) get log => _log;
}

/// An audio sink that drops every command (the bridge during a
/// fast-forward).
class _DropSink implements AudioSink {
  const _DropSink();

  @override
  void command(AudioCommand c, {double? at}) {}
}
