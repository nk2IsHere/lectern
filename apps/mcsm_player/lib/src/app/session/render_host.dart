import 'dart:async';
import 'dart:developer' show Timeline;
import 'dart:io' show Platform;
import 'dart:isolate' show Isolate;
import 'dart:math' as math;
import 'dart:typed_data' show Int64List;
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;
import 'package:mcsm_chore/mcsm_chore.dart' show SliceIndex;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show replacedTextures;
import 'package:prismarine_audio_out/prismarine_audio_out.dart' show PcmCache;
import 'package:prismarine_debug/prismarine_debug.dart' show UiWork;
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_jobs/prismarine_jobs.dart'
    show JobPool, MemoryReadings, MemoryRoom, readMemory, returnFreeMemory;
import 'package:prismarine_loop/prismarine_loop.dart';
import 'package:prismarine_render/prismarine_render.dart';

import '../brightness.dart' show brightnessExponent, brightnessOf;
import 'build_isolate.dart';
import 'device_check.dart' show volumesWritable;
import 'frame_ends.dart';
import 'frame_plan_maker.dart';
import 'plan_maker.dart';
import 'prediction.dart';
import 'program_log.dart';

part 'render_host_ahead.dart';
part 'render_host_output.dart';
part 'render_host_predict.dart';
part 'render_host_warm.dart';
part 'render_host_pictures.dart';
part 'gpu_parts.dart';
part 'render_host_record.dart';

/// The renderer in the player, for either season: each applied frame, the
/// frame plan its [PlanMaker] builds from the replica (FramePlanMaker's
/// exe passes or LookPlanMaker's Telltale effects), run on this GPU; the
/// painter shows the last finished frame's back buffer, its UI scenes
/// included. The plan is built on the build isolate ([BuildIsolate]) when
/// there is one, else here. The scene hosts keep only the agents' nodes.
class RenderHost {
  RenderHost._(
    this.view,
    this.runner,
    this.assets,
    this._log,
    this._maker,
    this._remote, {
    this.drawsCursor = true,
    this.everyFrame = true,
  });

  /// The renderer for [slice] with its shader [index], drawing [kind]'s
  /// plans: built by [remote] when given, else on this isolate.
  static Future<RenderHost> open(
    GameView view,
    String slice,
    PlanKind kind,
    ShaderIndex index, {
    required void Function(String) log,
    RenderPrefs prefs = const RenderPrefs(),
    BuildIsolate? remote,
  }) async {
    // Our own programs (the app's assets), once per run.
    if (FramePrograms.loaded == null) {
      try {
        await FramePrograms.load(rootBundle.load, rootBundle.loadString);
      } on Object catch (e) {
        log('renderer: our own programs not loaded: $e');
      }
    }
    final maker = remote == null
        ? await kind.open(view, slice, prefs: prefs, log: log)
        : null;
    final streams = maker is FramePlanMaker
        ? maker.passes.assets.streams
        : null;
    final assets = Assets(
      slice,
      index,
      streams: streams,
      library: sliceLibraryShaders(slice),
      heads: _meshHeads,
    );
    final runner = FrameRunner(assets, sliceShaders)
      ..warn = log
      ..warmForms = _warmFormsOf
      // The build isolate's plans come through the codec: their blocks are
      // never changed once read.
      ..keepBlocks = remote != null
      ..onReadBack = enlightenReadBack(view);
    // Each load over a few ms on this isolate, on the frame log's clock.
    if (Platform.environment['MCSM_FRAME_LOG'] != null) {
      assets.onSlow = (what, ms, bytes, phase) => log(
        'slow ${Timeline.now} $phase ${ms.toStringAsFixed(1)} ms $bytes B $what',
      );
    }
    ProgramLog.shared?.watch(runner);
    // Our renderer's pulled passes (the own-renderer design, R0) over the
    // slice's fresh cooked cache.
    if (slicePulledSource(slice) case final cooked?) {
      // Each season's cooked cache in `cooked/`, read by its own layout.
      final packs = replacedTextures(slice);
      runner.pulled = (kind == PlanKind.exePasses ? pulledFrom : ttPulledFrom)(
        withLentMeshes(cooked, await prepareLentMeshes(slice, log: log)),
        replaced: packs,
      );
      log('renderer: pulled passes, ${packs.length} textures from packs');
    }
    return RenderHost._(
      view,
      runner,
      assets,
      log,
      maker,
      remote,
      drawsCursor: kind.drawsCursor,
      everyFrame: kind.everyFrame,
    ).._output.open(kind, prefs.given);
  }

  final GameView view;
  final FrameRunner runner;

  /// The slice's assets that [runner] draws with.
  final Assets assets;

  /// [PlanKind.drawsCursor].
  final bool drawsCursor;

  /// [PlanKind.everyFrame].
  final bool everyFrame;
  final void Function(String) _log;
  final PlanMaker? _maker;
  final BuildIsolate? _remote;

  /// Sets the run's own render settings, which the next built frame takes.
  void setPrefs(Map<String, String> prefs) {
    final p = _output.prefsOf(prefs);
    _remote?.setPrefs(p);
    _maker?.prefs = RenderPrefs.fromPrefs(p);
  }

  /// The last pass of a registered FrameOutput.
  late final _output = _Output(this);

  /// Frames asked for and not yet done on the GPU (a build isolate's from
  /// the request on).
  int _inFlight = 0;
  Future<void>? _pending;

  /// The runs recorded and not yet done on the GPU. The runner keeps three
  /// copies of each frame buffer and presentation texture: two frames on
  /// the GPU besides the one being recorded (or shown), no more.
  final _onGpu = <Future<void>>[];

  /// The replica frame the last plan was built from.
  int _built = -1;
  int skipped = 0;

  /// Pictures painted for the first time so far (the run trace's `render`).
  int shown = 0;

  /// Plans asked for so far, the newest one done on the GPU, and a call
  /// with a plan's number when its frame first shows (SwitchClock): at its
  /// picture's first paint, or at once for a plan that draws no picture
  /// while none is on its way.
  int asked = 0, _doneSeq = 0;
  void Function(int seq)? onPainted;

  /// The replica frame of each plan asked for, by its sequence number in
  /// a ring longer than the frames that can be on their way.
  final _frameOfSeq = Int64List(16);

  /// The replica frame of the newest picture done on the GPU.
  int get doneFrame => _frameOfSeq[_doneSeq & 15];

  /// What the next picture waits for now, for the run trace: room on the
  /// GPU (two runs on it), a recording (a plan arrived), the plan (asked of
  /// the builder), or null when no frame is on its way. A trace whose
  /// pictures stop while its ticks go on names the stage that held them.
  String? get waitingOn => _awaitingRoom || _onGpu.length >= _gpuFrames
      ? 'gpu'
      : _waiting != null
      ? 'record'
      : _inFlight > _onGpu.length
      ? 'plan'
      : null;

  /// The game steps of frames skipped since the last built one, and the
  /// replica frame last skipped: the next build steps them too, since its
  /// motion vectors and scene clock span every step since the last build
  /// (the exe builds every frame; formats/s2/frame.md "BufferPost":
  /// sMotionBlurIntensity divides by the step).
  double _carried = 0;
  int _skippedFrame = -1;

  /// `--profile`'s sections: the builder's CPU time per pass group.
  void Function(String section, double ms)? onTiming;
  ui.Image? _image;
  Object? _shown;

  /// The painted viewport's width over height.
  double? _aspect;

  /// The window in pixels: in real time the painted viewport's physical
  /// pixels, so the frame is drawn at the screen's resolution as the exe
  /// draws at its window's (EffectPasses.fitWindow; the 3D view's own work
  /// size follows the "Render - Scale" pref there); a capture's `--size`.
  (int, int)? _window;

  /// Sizes the frame for a window of [width] x [height] pixels (a
  /// capture's, which shoots the back buffer whole instead of painting it).
  void fitWindow(int width, int height) {
    _aspect = width / height;
    _window = (width, height);
    _captured = true;
  }

  bool _captured = false;
  final _warned = <String>{};

  /// Builds and submits this frame's plan ([dt]: the frame's game step).
  /// Every frame is built, as the exe's last-frame inputs (previous view
  /// and world matrices, last frame's shadow maps) assume; only when two
  /// frames are already on their way is this one skipped, since the runner
  /// keeps three copies of each frame buffer. With the build isolate a
  /// third may be building meanwhile: its plan waits for room on the GPU.
  void frame(double dt) {
    _ask(dt);
    releaseRecords();
  }

  void _ask(double dt) {
    // While the plans draw no picture, the next one most likely draws none
    // either: the screens over the kept picture show this frame at once.
    if (_noPictures && _onGpu.isEmpty && _waiting == null) {
      view.showFrame(view.frame);
    }
    if (_inFlight >= (_remote == null ? 2 : 3)) {
      skipped++;
      onTiming?.call('count.render.skipped', 1);
      _carried += dt;
      _skippedFrame = view.frame;
      return;
    }
    final step = dt + _carried;
    _carried = 0;
    final seq = ++asked;
    _frameOfSeq[seq & 15] = view.frame;
    if (_remote case final r?) {
      _built = view.frame;
      onTiming?.call('render.forward', r.forwardMs);
      r.forwardMs = 0;
      if (r.aheadMs > 0) {
        // A background scene's listing and encoding since the last frame.
        onTiming?.call('render.aheadList', r.aheadMs);
        r.aheadMs = 0;
      }
      _inFlight++;
      final asked = Stopwatch()..start();
      final built = r.build(step, _aspect, _window);
      if (!_paced) {
        _pending = built
            .then(
              (b) => _runWhenRoom(b, asked, seq),
              onError: (Object e) {
                _builtSeq = seq;
                _once('frame build failed: $e');
              },
            )
            .whenComplete(() => _inFlight--);
        return;
      }
      final done = Completer<void>();
      _pending = done.future.whenComplete(() => _inFlight--);
      built.then(
        (b) => _arrived(_Waiting(b, asked, done, seq)),
        onError: (Object e) {
          _builtSeq = seq;
          _once('frame build failed: $e');
          done.complete();
          onBuilt?.call();
        },
      );
      return;
    }
    final BuiltPlan built;
    try {
      built = _maker!.make(step, _aspect, _window);
    } catch (e, st) {
      _once('frame build failed: $e\n$st');
      return;
    }
    _built = view.frame;
    final run = _run(built, seq);
    if (run == null) {
      _noPicture(seq);
      return;
    }
    _inFlight++;
    _pending = run.whenComplete(() => _inFlight--);
  }

  /// Whether at most one plan is recorded per UI frame, the newest
  /// ([paceToFrames]): real time; not in captures, which await each plan in
  /// turn.
  bool _paced = false, _closed = false;

  /// The recording time the plans recorded since the UI's last frame
  /// ended took (each as the runner's last record took: what a record of
  /// this shot costs).
  double _recordedMs = 0;

  /// The recording a UI frame takes before a plan waits for the frame's
  /// end: a 60 Hz frame's.
  static const _recordBudgetMs = 1000 / 60;

  /// Whether a plan may be recorded now: the frame's first, or one that
  /// still fits the frame's budget (a shot of a few hundred draws, ~7 ms a
  /// record, records as plans land; the title shot's ~20 ms records one a
  /// frame).
  bool get _mayRecord =>
      _recordedMs == 0 || _recordedMs + runner.lastRecordMs <= _recordBudgetMs;

  /// The most frames on the GPU at once: the runner keeps three copies of
  /// each frame buffer, one for the plan being recorded.
  static const _gpuFrames = 2;

  /// MCSM_FRAME_LOG runs: each plan's record and completion and each first
  /// paint of a presentation copy, on the frame log's clock.
  static final _trace = Platform.environment['MCSM_FRAME_LOG'] != null;

  /// Whether a record waits for room on the GPU (it takes the newest plan
  /// when room comes).
  bool _awaitingRoom = false;
  final _roomClock = Stopwatch(), _recordClock = Stopwatch();

  /// True while the step records the plan that its hold kept.
  bool _inStep = false;

  /// The newest plan arrived and not yet recorded.
  _Waiting? _waiting;

  /// True while a plan that arrives waits for the step's ask (RecordHold).
  bool _holding = false;

  /// Records the newest plan arrived, and no more in a UI frame than its
  /// recording budget allows: a plan that lands when the frame has spent it
  /// waits for the frame's end, and a newer one landing meanwhile replaces
  /// it. Plans arrive while
  /// the UI isolate records the one before, and of two recorded in one
  /// frame the screen shows only the last; its record held up the frame.
  /// Every frame is still built, so the builder's last-frame inputs and
  /// clocks run as the exe's; a plan not recorded only goes unshown, its
  /// new agents' draws made ready all the same.
  void paceToFrames() {
    if (_remote == null || _paced) return;
    _paced = true;
    FrameEnds.add(_frameEnds);
  }

  late final _frameEnds = _frameEnded;

  /// Runs after the frame's paint (persistent callbacks run in order of
  /// registration, the renderer's first).
  void _frameEnded(Duration _) {
    if (_closed) return;
    _recordedMs = 0;
    _aheadStep();
    _releaseStep();
    _memStep();
    if (_waiting == null) return;
    // After the messages already queued: a newer plan among them replaces
    // the waiting one first.
    Timer.run(() {
      if (_mayRecord && !_holding) _recordWaiting();
    });
  }

  /// After a plan is recorded and submitted: the frame's idle point (the
  /// player's GC pacing collects there).
  void Function()? onRecorded;

  /// Whether a plan is asked for or waits to be recorded.
  bool get awaitingRecord => _inFlight > _onGpu.length;

  /// The number of the newest plan that came back from the build isolate,
  /// built or failed.
  int _builtSeq = 0;

  /// True while the build isolate works on a plan that was asked for.
  bool get building => _remote != null && _builtSeq < asked;

  /// After a plan comes back from the build isolate and is not recorded at
  /// once. A step holds it, or it waits for room on the GPU or for the end
  /// of the frame.
  void Function()? onBuilt;

  /// Runs [b]'s plan once fewer than two frames are on the GPU (plans
  /// arrive in order, and wait in it). [asked] runs from its build
  /// request: profiles split the frame's wait into the plan's
  /// (`render.awaitPlan`) and the GPU's room (`render.awaitRoom`).
  Future<void> _runWhenRoom(BuiltPlan b, Stopwatch asked, int seq) async {
    _builtSeq = seq;
    final arrived = asked.elapsedMicroseconds;
    while (_onGpu.length >= _gpuFrames) {
      await _onGpu.first;
    }
    onTiming?.call('render.awaitPlan', arrived / 1000);
    onTiming?.call(
      'render.awaitRoom',
      (asked.elapsedMicroseconds - arrived) / 1000,
    );
    final run = _run(b, seq);
    if (run == null) {
      _noPicture(seq);
      return;
    }
    _onGpu.add(run);
    await run.whenComplete(() => _onGpu.remove(run));
  }

  /// Whether the last plan run drew no picture, as every plan does while a
  /// pause menu hides the scene. Such frames owe no picture.
  bool get noPictures => _noPictures;
  bool _noPictures = false;

  /// Shows the UI model of the frame of [seq], whose plan draws no picture,
  /// when no picture is on its way. The screen keeps the last picture. Every
  /// plan while a pause menu shows is one of these.
  void _noPicture(int seq) {
    _noPictures = true;
    if (_onGpu.isEmpty && _waiting == null) {
      view.showFrame(_frameOfSeq[seq & 15]);
      onPainted?.call(seq);
    }
  }

  /// Runs [b]'s plan, its potential draws made ready first; null when it
  /// has none.
  Future<void>? _run(BuiltPlan b, int seq) {
    _report(b);
    return _record(b, seq);
  }

  /// [b]'s warnings and build timings.
  void _report(BuiltPlan b) {
    // Formatted only when new (perf: a kept draw's warnings come with every
    // frame when plans are made on this isolate).
    final warnings = b.warnings;
    for (var i = 0; i < warnings.length; i++) {
      if (_rendererWarned.add(warnings[i])) {
        _once('renderer: ${warnings[i]}');
      }
    }
    lastBuildMs = (b.timings['build'] ?? 0) + (b.timings['encode'] ?? 0);
    if (onTiming != null) b.timings.forEach(_timing_);
  }

  /// The last arrived plan's build and encode, the last record and the
  /// last finished frame's own time on the GPU, in ms (the frame pacing's
  /// stage times).
  double lastBuildMs = 0;
  double get lastRecordMs => runner.lastRecordMs;
  double get lastGpuOwnMs => runner.lastGpuOwnMs;

  /// Takes a finished picture by the runner's picture choice before the
  /// screens over it build, so they show its frame's UI model in the frame
  /// that paints it, and returns whether it is new. [paint] then draws the
  /// picture taken last.
  bool latch() {
    _latching = true;
    return _takeNewest();
  }

  /// Whether the frames take their pictures at their start, and whether
  /// the picture taken last waits for its first paint.
  bool _latching = false, _taken = false;

  bool _takeNewest() {
    // A real-time frame takes the picture of the runner's picture choice.
    final t = _latching ? runner.takePicture() : runner.presented;
    final fresh = t != null && !identical(t, _shown);
    if (fresh) {
      if (_trace) _log('paint ${Timeline.now} copy ${identityHashCode(t)}');
      shown++;
      final seq = _copySeqs.seqOf(t, _doneSeq);
      onPainted?.call(seq);
      view.showFrame(_frameOfSeq[seq & 15]);
      _image?.dispose();
      _image = t.asImage();
      _shown = t;
      _taken = true;
    }
    runner.showing(_shown); // The raster thread reads it after this frame.
    return fresh;
  }

  /// The plan of each presentation copy, noted as its frame finishes.
  final _copySeqs = _CopySeqs();

  final _rendererWarned = <String>{};

  // The section names made once per key (perf: two strings per timing a
  // frame), the map walked by forEach.
  final _timingNames = <String, String>{};

  void _timing(String key, double value) => onTiming?.call(
    _timingNames[key] ??= key.startsWith('count.')
        ? 'count.render.${key.substring(6)}'
        : 'render.$key',
    value,
  );

  late final _timing_ = _timing;

  /// The UI isolate's time of each step of [_readyFirst]'s prepare before it
  /// returns to the event loop (FrameRunner.prepare's stepMs), in ms. A hold
  /// behind black makes its draws ready without steps, which there only
  /// lengthen it.
  static const _prepareStepMs = 4.0;

  /// Whether a switch makes its scene's first plan ready before recording
  /// it and leaves the rest of the scene to the background warm-up, in place
  /// of a hold that lists every draw of the scene, such as the main menu's
  /// backdrop under the menu's own frames.
  bool firstFrameFirst = false;

  /// A switch of [firstFrameFirst] waits for its first plan.
  bool _firstPending = false;

  /// The making ready of a first plan of [firstFrameFirst] while it runs:
  /// the plans after it wait for it too.
  Future<void>? _firstReady;

  // alloc-cold: once per switch of firstFrameFirst.
  /// [plan]'s draws made ready in steps before its record, when it is the
  /// first plan after a switch of [firstFrameFirst], or the making ready
  /// that a later plan waits for; else null.
  Future<void>? _readyFirst(FramePlan plan) {
    if (!_firstPending) return _firstReady;
    _firstPending = false;
    final draws = [
      for (final p in plan.passes)
        if (p is RenderPassPlan) ...p.allDraws,
    ];
    final sw = Stopwatch()..start();
    assets.readAhead(draws);
    return _firstReady = runner
        .prepare(draws, stepMs: _prepareStepMs)
        .whenComplete(() => _firstReady = null)
        .then((_) {
          _log(
            'first plan made ready: ${draws.length} draws, '
            '${(sw.elapsedMicroseconds / 1000).toStringAsFixed(1)} ms (its own '
            '${runner.lastPrepareMs.toStringAsFixed(1)} ms, loads '
            '${runner.lastPrepareLoadMs.toStringAsFixed(1)})',
          );
        });
  }

  /// What agents new to [b]'s frame could draw, made ready, so a cut to
  /// them later does not stall.
  void _prepare(BuiltPlan b) {
    if (b.potential.isEmpty) return;
    runner.prepare(b.potential).catchError((Object e) {
      _once('prepare failed: $e');
    });
  }

  /// Records [b]'s plan and submits it, its potential draws made ready
  /// first; null when it has none.
  Future<void>? _record(BuiltPlan b, int seq) {
    final plan = b.plan;
    // A plan without a picture records nothing: the runner's times below are
    // still the last recorded frame's.
    if (plan == null) return null;
    if (onTiming case final t?) {
      // The last finished frame's command recording and GPU time.
      t('count.render.records', 1);
      t('render.record', runner.lastRecordMs);
      t('render.gpu', runner.lastGpuMs);
      _reportGpu(runner, t);
      // Its first-use work: asset loads and pipeline creation.
      t('render.recordLoad', runner.lastLoadMs);
      t('render.pipelines', runner.lastPipelineMs);
      t('render.prepare', runner.lastPrepareMs);
      t('render.record.setup', runner.lastSetupMs);
      t('render.record.targets', runner.lastTargetsMs);
      t('render.record.buffers', runner.lastBuffersMs);
      t('render.record.render', runner.lastRenderMs);
      t('render.record.compute', runner.lastComputeMs);
      t('count.render.draws', runner.lastDraws.toDouble());
      t('count.render.dispatches', runner.lastDispatches.toDouble());
      t('count.render.retained', runner.lastRetained.toDouble());
      final kept = runner.lastKeptCounts;
      t('count.render.kept.sent', kept[0].toDouble());
      t('count.render.kept.recorded', kept[1].toDouble());
      t('count.render.kept.plain', kept[2].toDouble());
      t('count.render.newDraws', runner.lastNewDraws.toDouble());
      _reportPulled(runner, t);
      t('count.ui.bytes', view.extensionBytes + 0.0);
      view.extensionBytes = 0;
    }
    _noPictures = false;
    // This frame takes the preparing instead.
    _prepare(b);
    final message = b.message;
    if (message != null) {
      _reading.add(message);
      if (message > _started) _started = message;
    }
    final asked = _trace ? Timeline.now : 0;
    final first = _readyFirst(plan);
    final run = first == null
        ? _runPlan(plan)
        : first.then((_) => _runPlan(plan));
    // A run that loads nothing submits before it returns.
    final submitted = _trace && first == null ? runner.lastSubmitAt : 0;
    return run
        .then(
          (_) {},
          onError: (Object e, StackTrace st) {
            _once('frame failed on the GPU: $e${_users(plan, e)}\n$st');
          },
        )
        .whenComplete(() {
          if (seq > _doneSeq) _doneSeq = seq;
          _copySeqs.note(runner.presented, seq);
          if (message != null) _ran(message);
          if (_trace) {
            _log(
              'plan $message asked $asked submit $submitted gpu '
              '${runner.lastDoneAt} done ${Timeline.now} copy '
              '${identityHashCode(runner.presented)}',
            );
          }
        });
  }

  /// The build isolate's messages whose plans are running (a run reads
  /// its plan's blocks while it records).
  final _reading = <int>[];

  /// The newest message whose plan started to run: plans start newest
  /// first, so none before it runs again.
  int _started = -1;

  /// [message]'s run ended: the build isolate may free the blocks that
  /// only plans before the oldest plan still running named.
  void _ran(int message) {
    _reading.remove(message);
    final oldest = _reading.isEmpty ? _started + 1 : _reading.reduce(math.min);
    _remote?.released(oldest);
  }

  /// The scene whose draws are made ready in the background ([ahead]), the
  /// draws listed and not yet ready, whether the listing is done, the wait
  /// of the next draw for its files, and the scenes warmed so.
  String? _ahead;
  final _aheadDraws = <DrawPlan>[];
  bool _aheadListed = false, _aheadListing = false, _aheadPreparing = false;
  final _aheadReadWait = Stopwatch();
  final _aheadDone = <String>{};
  final _aheadWaiting = <String>[];
  final _aheadClock = Stopwatch();
  var _aheadCount = 0;

  /// Since the last switch ([warm]), and how long the background warm-ups
  /// wait after one.
  final _switchedAt = Stopwatch();
  static const _quietMs = 1500;

  /// The first scene close not released yet (RunnerRelease.closed's
  /// epoch), the time since the latest, and how long a closed scene's loads
  /// wait for the scene to come back (the recap shows Beacon Town twice)
  /// and the open scenes' warm-ups to ask for theirs, at most.
  /// MCSM_FREE=off keeps everything (the before).
  int? _releaseSince;
  final _closedAt = Stopwatch();
  static const _graceMs = 5000, _graceMaxMs = 20000;
  static final _free = Platform.environment['MCSM_FREE'] != 'off';

  /// The shown scene whose bit Assets.owners has.
  String? _shownOwner;

  /// Each scene [predict] named, with its source and when (on [_clock]).
  final _named = <String, (String?, int)>{};
  final _clock = Stopwatch()..start();

  /// [scene]'s bit among the scenes that ask for assets (Assets.owners);
  /// past 62 scenes, one shared bit every release keeps.
  int _bit(String scene) => assets.sceneBits[scene] ??=
      1 << math.min(assets.sceneBits.length, RenderHost._sharedBit);
  static const _sharedBit = 62;

  /// The build isolate's listing of a background scene, and the UI's
  /// making ready, each frame (ms): a 60 Hz frame has room for little more
  /// next to a heavy shot's build and record.
  static const _aheadListMs = 2.0, _aheadPrepareMs = 2.0;

  /// Those budgets' scale: three times while the shown scene is hidden (the
  /// pause menu's SceneHide: the frames draw its UI alone, and the menu
  /// scene predicted then is ~17,000 draws) or a menu's prediction is held
  /// (the menu shows: a new game's first scene).
  double get _aheadScale => view.shownHidden || _menuHeld ? 3 : 1;

  /// Makes [scene]'s draws ready over the frames while it is added and
  /// not shown (real time, with the build isolate), a little each frame:
  /// the exe loads a scene added in the background then, so its open finds
  /// it loaded (formats/s2/exe.md "Background loads"); [warm] at the switch
  /// does what is left. One scene at a time, each once.
  void ahead(String scene) {
    final key = scene.toLowerCase();
    if (!_paced || _remote == null || _aheadDone.contains(key)) return;
    _queue(scene);
  }

  void _queue(String scene, {bool first = false}) {
    final key = scene.toLowerCase();
    if (_ahead?.toLowerCase() == key || _aheadWaiting.contains(key)) return;
    if (_ahead != null) {
      first ? _aheadWaiting.insert(0, key) : _aheadWaiting.add(key);
      return;
    }
    // The manifest's name: a waiting one was kept lower-cased, and the
    // cooked scene's directory goes by the name's case.
    _ahead = view.slice.sceneEntry(scene)?.name ?? scene;
    _aheadDraws.clear();
    _aheadListed = false;
    _aheadCount = 0;
    // Set aside for a prediction ([_letPredictionFirst]): it goes on.
    if (_setAside.remove(key) case (final draws, final listed, final count)) {
      _aheadDraws.addAll(draws);
      _aheadListed = listed;
      _aheadCount = count;
    }
    _aheadClock
      ..reset()
      ..start();
  }

  /// Background warm-ups set aside for a prediction: the draws they listed
  /// and had not made ready, whether they were listed whole, and their
  /// count (the build isolate keeps its own place in the listing).
  final _setAside = <String, (List<DrawPlan>, bool, int)>{};

  /// A scene the game is about to open ([named]: its ScenePreload, or a
  /// scene an open scene's dialogs or scripts open next, [source]): its
  /// draws made ready over the frames as [ahead] makes an added scene's,
  /// its agents as the slice gives them until it opens
  /// (FramePlanMaker.warmNext), so its switch holds no warm-up ([warm]).
  /// Two predicted scenes are held while memory is to spare, one when
  /// short. A higher [rank] replaces the weakest held one, which waits as
  /// does an equal one not made ready yet. Rank 4 is a scene's scripts while
  /// it shows, with [shown] for the menu under the pause menu, 3 the game's
  /// own preload and 1 a scene some dialog loads. [at] is the game time of
  /// need.
  void predict(
    String named, {
    int rank = 3,
    String? source,
    bool shown = false,
    double at = double.infinity,
  }) => _predict(named, rank, source?.toLowerCase(), shown, at);

  /// The game needs [named] at game time [at], from its `ScenePreload`. A
  /// held or waiting prediction of it takes the time, else the scene is
  /// [predict]ed with [source] once [at] is within the horizon of the memory
  /// to spare (60 s, 15 s when short, none when critical).
  void schedule(String named, double at, {String? source}) =>
      _schedule(named, at, source?.toLowerCase());

  /// The predicted scenes held (their hosts are kept for them).
  Iterable<String> get heldScenes => _held.map((p) => p.scene);

  /// Called with a scene as it starts being made ready ahead of its open
  /// (the session preloads its host then).
  void Function(String scene)? onPredicted;

  /// The predicted scenes held, best first ([Prediction.order]), and those
  /// waiting for a slot, best first; scenes [predict]ed and listed and made
  /// ready whole, and the scenes [warm] made ready at a switch (lower-case).
  final _held = <Prediction>[];
  final _wanted = <Prediction>[];
  final _predictReady = <String>{}, _switched = <String>{};

  /// Scenes [schedule]d beyond the horizon, by lower-case name.
  final _later = <String, ({String scene, double at, String? source})>{};

  /// The held scenes whose cooked data was read ahead whole.
  final _cookedDone = <String>{};

  /// The check of free memory for the second slot and the horizon, and its
  /// last readings.
  late final _room = MemoryRoom(read: () => _memory = readMemory());
  MemoryReadings? _memory;

  /// Since the memory readings first found room, and how long they must
  /// before a second slot opens.
  final _roomFor = Stopwatch();
  static const _roomSettledMs = 10000;

  /// Scenes whose listing ahead of their open began (a [Prediction] taken)
  /// and was not given back: the build isolate's warm-up at the switch
  /// goes on past what it listed (lower-case).
  final _predictedOnce = <String>{};

  /// A source-less prediction made ready and not opened within this long
  /// lapses (the game's own preload of a scene it then did not open); one
  /// whose source closed (or hid) lapses after [_sourceGoneS] of game time
  /// (a switch closes the pause menu a frame before the menu opens; the
  /// end of an episode closes its last scene a frame before the key art
  /// opens, which on a loaded machine took seconds of wall time, while the
  /// game held, and gave the key art's listing back at its open). A scene
  /// scheduled beyond the horizon and not opened [_unusedS] of game time
  /// after its need time is dropped.
  static const _forgetMs = 120000;
  static const _sourceGoneS = 1.5, _unusedS = 30.0;

  /// The 3D scenes the game has open (lower-case), as the last [dropAhead]
  /// gave them.
  var _open = const <String>{};

  /// A scene no longer added: its background warm-up stops (not a
  /// [predict]ed one the game has yet to open); the held predictions kept
  /// once their scene opened, given back once their reason went.
  void dropAhead(Set<String> active) {
    if (_free) {
      for (final s in _open) {
        if (active.contains(s)) continue;
        final e = runner.closed();
        _releaseSince ??= e;
        _closedAt
          ..reset()
          ..start();
        break;
      }
    }
    // The shown scene asks for what its frames load (a scene open beside
    // it the whole time, as the recap's holder, would own everything).
    if (_free) {
      final shown = view.bottomScene;
      if (shown != _shownOwner) {
        _shownOwner = shown;
        runner
          ..owners = shown == null ? 0 : _bit(shown.toLowerCase())
          ..shownScene = shown;
      }
    }
    _open = active;
    _dropPredictions(active);
    bool gone(String s) => !active.contains(s) && _heldOf(s) == null;
    _aheadWaiting.removeWhere(gone);
    if (_ahead case final a? when gone(a.toLowerCase())) {
      _endAhead(a, 'dropped');
    }
  }

  void _endAhead(String scene, String how) {
    final key = scene.toLowerCase();
    // A predicted scene listed whole before its open: its switch holds no
    // warm-up, and its own warm-up runs after it ([warm]).
    if (_heldOf(key) case final p? when !_open.contains(key)) {
      if (how == 'ready') {
        _predictReady.add(key);
        p.readyAt = Stopwatch()..start();
        // Nothing to draw (the recap's own scene): it holds nothing, so
        // the next one waiting takes the slot.
        if (_aheadCount == 0) _held.remove(p);
      }
    } else {
      _aheadDone.add(key);
    }
    _ahead = null;
    _aheadListing = _aheadPreparing = false;
    _aheadDraws.clear();
    _aheadReadWait
      ..stop()
      ..reset();
    assets.forgetAhead();
    _log(
      'ahead $scene $how: $_aheadCount draws in '
      '${_aheadClock.elapsedMilliseconds} ms; pipeline states so far '
      '${runner.statesLine}',
    );
    if (_aheadWaiting.isNotEmpty) _queue(_aheadWaiting.removeAt(0));
  }

  /// Starts the quiet after a switch, in which no background warm-up lists
  /// or makes ready ([RenderHost._quietMs]). Call it when the game's frame
  /// with the switch is applied, before the hold awaits anything.
  void switchAsked() => _switchedAt
    ..reset()
    ..start();

  /// Makes ready what every agent of [scene] could draw, shown or hidden
  /// (EffectPasses.sceneDraws), when the scene comes on screen (still
  /// hidden, maybe, behind its opening black-out):
  /// the switch's hold takes the shaders, meshes and textures the exe reads
  /// in its blocking scene open, so the scene's later frames (the first
  /// after a RenderDelay, a cut to new agents) don't stall play while the
  /// game's clamped dt loses the wall time (formats/s2/exe.md "The recap
  /// at the wall clock"). Timed as `load.warm`.
  Future<void> warm(String scene) async {
    switchAsked();
    await _warm(scene);
    // The quiet after a switch counts from the end of its hold.
    _switchedAt
      ..reset()
      ..start();
  }

  /// Waits for the frames on the GPU (a capture steps only after them, so
  /// it never skips one).
  Future<void> settle() async {
    while (_inFlight > 0) {
      await _pending;
    }
  }

  /// A capture's picture of the replica's current frame: the frame on the
  /// GPU awaited, this frame built and run if it was skipped meanwhile.
  Future<ui.Image?> finish(double dt) async {
    await _pending;
    if (_built != view.frame) {
      // A skipped frame's step is carried already.
      frame(_skippedFrame == view.frame ? 0 : dt);
      await _pending;
    }
    return runner.presented?.asImage();
  }

  /// The last finished frame, built for none since (a frame RenderDelay
  /// holds shows it).
  Future<ui.Image?> lastDrawn() async {
    await _pending;
    return runner.presented?.asImage();
  }

  void _once(String m) {
    if (_warned.add(m)) _log(m);
  }

  /// Draws the last finished frame into [viewport]: true when it is a new
  /// one, false when it repeats the last painted, null before the first
  /// (the review's history keeps each frame once).
  bool? paint(ui.Canvas canvas, ui.Rect viewport) {
    // The next frames' back buffer takes the window's shape, as the exe's
    // does, so FinalResolve letterboxes and nothing stretches. A replaying
    // route's frames take the recorded window's screen instead, so the
    // renderer goes through the recorded run's size changes (the F1
    // panel's docking) whatever this window is; the picture is scaled
    // into the viewport.
    final routeW = view.routeScreenWidth, routeH = view.routeScreenHeight;
    if (!_captured && routeW > 0 && routeH > 0) {
      _aspect = routeW / routeH;
      _setWindow(routeW, routeH);
    } else if (viewport.height > 0) {
      _aspect = viewport.width / viewport.height;
      if (!_captured) {
        final r = ui.PlatformDispatcher.instance.views.first.devicePixelRatio;
        _setWindow((viewport.width * r).round(), (viewport.height * r).round());
      }
    }
    if (!_latching) _takeNewest();
    final img = _image;
    if (img == null) return null;
    final fresh = _taken;
    _taken = false;
    canvas.drawImageRect(
      img,
      ui.Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      viewport,
      ui.Paint()..filterQuality = _drawQuality,
    );
    return fresh;
  }

  void dispose() {
    _image?.dispose();
    _image = null;
  }

  /// Stops the frames and ends the build isolate, if any (the session
  /// closes). Completes once that isolate has freed its plan blocks.
  Future<void> close() async {
    _closed = true;
    FrameEnds.remove(_frameEnds);
    ProgramLog.shared?.write();
    _output.close();
    await _remote?.close();
  }
}
