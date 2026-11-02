import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_gpu/gpu.dart' show GpuMemory;
import 'package:flutter_scene/scene.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/render/pipeline_stalls.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/render/frame_transients.dart'
    show GpuWriteHazards;
import 'package:mcsm_game/mcsm_game.dart'
    show FocusOp, HostCursorOp, InputReplay, KeyOp, PadOp, PostOp, WindowOp;
import 'package:mcsm_look_scene/mcsm_look_scene.dart'
    show TtMeshInstancer, sceneHoldsFrame;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart' show renderOffscreen;
import 'package:vector_math/vector_math.dart' show Vector3;

import 'debug/debug_panel.dart';
import 'debug/debug_state.dart';
import 'debug/fast_forward.dart';
import 'debug/frame_history.dart';
import 'debug/glitch_catcher.dart';
import 'debug/gpu_stress.dart';
import 'debug/window_surface.dart';
import 'debug/frame_recorder.dart';
import 'debug/game_info.dart';
import 'debug/issue.dart';
import 'debug/profiler.dart' show UiWork;
import 'debug/review_view.dart';
import 'debug/saves.dart' show DebugSave, debugSaves;
import 'input_map.dart';
import 'package:mcsm_pad/mcsm_pad.dart' show HostPads, PadDevice;

import 'args.dart' show InputDevice;
import 'gc_pacing.dart';
import 'metal_frames.dart';

import 'os_cursor.dart';
import 'run_trace.dart';
import 'session.dart';
import 'viewport.dart';

/// Real-time mode: the game session at wall-clock time in a window, with
/// player input, the overlay and the latest events as a debug strip.
class PlayerApp extends StatefulWidget {
  const PlayerApp(
    this.session, {
    super.key,
    this.until,
    this.log,
    required this.debug,
    this.onRestart,
    this.onLauncher,
    this.golden,
    this.keepTicking = false,
    this.recordFrames = const [],
    this.panel = false,
    this.historySeconds = 3,
    this.catchGlitches = false,
    this.reviewAt,
    this.pads,
    this.inputDevice = InputDevice.auto,
    this.gcPaced = false,
  });
  final Session session;

  /// `--gc=paced`: no idle-time collections ([GcPacing]).
  final bool gcPaced;

  /// The host's game pads (`--pad=on`), read once a frame.
  final HostPads? pads;

  /// The launcher's Input choice: a chosen controller is the only one read.
  final InputDevice inputDevice;

  /// `--panel=on`: the F1 panel starts open.
  final bool panel;

  /// `--record-frames`: the frame recorder starts by itself at this runtime.
  final List<({double at, double seconds})> recordFrames;

  /// `--history=<s>`: how many seconds of shown frames the review (F7) can
  /// go back over (0: none kept).
  final double historySeconds;

  /// `--catch=on`: every history frame is read back and checked for a
  /// one-frame bright artefact ([GlitchCatcher]).
  final bool catchGlitches;

  /// `--review-at=<t>[:save]`: the review opens by itself at this runtime
  /// (with save: a test mark, then saved; an unattended check).
  final ({double at, bool save})? reviewAt;

  /// An unattended run (`--background=on`): when the OS stops sending frames
  /// (an occluded or off-Space window), frames are forced so the run goes on.
  final bool keepTicking;
  final double? until;
  final void Function(String)? log;

  /// The F1 panel's state (shared across restarts).
  final DebugState debug;

  /// "Restart at": a new session along a route to [target] (PlayerHost);
  /// with a `start`, a new session that starts so (the panel's Continue,
  /// save/load spec R5) and no target.
  final void Function(
    String? target,
    ({
      InputReplay? replay,
      String? script,
      Map<String, Object?>? start,
      Map<String, Object?>? fallback,
    })
    route,
  )?
  onRestart;

  /// The slice's golden route (an input script), when it exists.
  final String? golden;

  /// Back to the launcher (closes this session).
  final VoidCallback? onLauncher;

  @override
  State<PlayerApp> createState() => _PlayerAppState();
}

/// The runners' pointer warp (macOS MainFlutterWindow.swift, Linux
/// my_application.cc, Windows flutter_window.cpp), and on macOS the OS
/// cursor's hiding over the game area ([OsCursorHider]).
const _cursorChannel = MethodChannel('mcsm/cursor');

/// Event kinds the F3 strip doesn't show (they flood it; events.jsonl has them).
const _stripHidden = {'sound', 'visible', 'held', 'footstep', 'hitch'};

class _PlayerAppState extends State<PlayerApp>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final Ticker _ticker;

  /// The VM's collections at its normal thresholds only (perf4).
  late final _gc = GcPacing(
    enabled: widget.gcPaced,
    pressure: () => GpuMemory.totalBytes,
  );

  /// The frame dt is real elapsed time (the exe's QPC), not the Ticker's
  /// frame timestamps, which fall behind real time when frames are slow.
  final _clock = Stopwatch()..start();
  int? _lastUs;
  Camera? _camera;
  bool _busy = false;
  bool _reported = false;

  /// The run's diagnosis record (trace.jsonl + events.jsonl).
  late final RunTrace? _trace = RunTrace.open(log: widget.log);

  /// The debug event list (F3).
  bool _showLog = false;

  // --- The F1 debug panel (debug tools spec) ---------------------------------
  late bool _panel = widget.panel;

  /// The panel's width; its left edge drags.
  double _panelWidth = 380;

  /// The panel's game state, rebuilt at most every 250 ms (every frame
  /// while paused, so a step shows at once).
  List<InfoSection> _info = const [];
  int _infoFrame = -1;
  final _infoClock = Stopwatch()..start();

  List<InfoSection> _gameInfo() {
    final v = widget.session.view;
    if (v.frame != _infoFrame &&
        !_infoAsked &&
        (widget.debug.paused || _infoClock.elapsedMilliseconds >= 250)) {
      _infoFrame = v.frame;
      _infoClock.reset();
      // The sim builds the sections (its own state); the panel shows them
      // when they arrive.
      _infoAsked = true;
      widget.session.sim
          .info()
          .then((info) {
            _info = info;
            if (mounted && _panel) _panelSet(() {});
          })
          .catchError((Object _) {})
          .whenComplete(() => _infoAsked = false);
    }
    return _info;
  }

  bool _infoAsked = false;

  /// The sim's crash (the game stops; the panel stays live).
  String? _simError;

  String? _lastDump, _busyStatus;
  int _logSeen = 0;
  double _raster = 0;

  /// Pipeline build and stall time seen so far (flutter_scene P5's process
  /// totals): the frame graph takes each paint pass's share out of it.
  int _pipeUs = PipelineStalls.buildMicros + PipelineStalls.slowDrawStallMicros;

  /// The camera and scene fog the 3D frame was drawn with, for the review's
  /// history (HistoryMeta.render).
  Map<String, Object?> _renderFacts(Session s) {
    List<double> v(Vector3 x) => [
      for (final c in [x.x, x.y, x.z]) (c * 1000).roundToDouble() / 1000,
    ];
    final cam = _camera;
    final fog = s.look?.sceneFog;
    return {
      if (cam is PerspectiveCamera) ...{
        'eye': v(cam.position),
        'target': v(cam.target),
        'fovY': cam.fovRadiansY,
        'near': cam.fovNear,
        'far': cam.fovFar,
      },
      if (fog != null) ...{
        'fogOn': fog.enabled,
        'fogNear': fog.near,
        'fogFar': fog.far,
      },
    };
  }

  /// A timed section into the profiler and the frame graph's open frame
  /// (the tick's and then its paint's).
  void _section(String section, double ms) {
    if (section.startsWith('paint.')) UiWork.add(ms, paint: true);
    widget.debug.profiler?.add(section, ms);
    final f = widget.debug.openFrame;
    if (f == null) return;
    if (section.startsWith('paint.') || section == 'load.prewarm') {
      final us =
          PipelineStalls.buildMicros + PipelineStalls.slowDrawStallMicros;
      if (us != _pipeUs) {
        f.add('load.pipe', (us - _pipeUs) / 1000);
        _pipeUs = us;
      }
    }
    f.add(section, ms);
  }

  late final List<String> _chores = () {
    final d = Directory('${widget.session.view.slice.root}/json/chore');
    if (!d.existsSync()) return <String>[];
    return [
      for (final f in d.listSync())
        if (f.path.endsWith('.chore.json'))
          f.uri.pathSegments.last.replaceAll('.chore.json', ''),
    ]..sort();
  }();
  final _gameFocus = FocusNode();

  /// The 3D view's layer (the dump's screenshot of a held frame).
  final _sceneKey = GlobalKey();

  void _timings(List<FrameTiming> ts) {
    if (ts.isNotEmpty) _raster = ts.last.rasterDuration.inMicroseconds / 1000;
    widget.debug.profiler?.timings(ts);
  }

  void _setPaused(bool paused) {
    widget.debug.paused = paused;
    widget.session.output?.setPaused(paused);
    _panelSet(() {});
  }

  Future<void> _dump() async {
    final s = widget.session;
    final cam = _camera;
    final dir = _trace?.dir;
    if (dir == null) return;
    List<int>? png;
    if (!s.presenting) {
      // A held frame (RenderDelay) shows the last presented image; the scene
      // already holds the next shot's poses, which the old camera would show
      // from the wrong side. The screenshot is what the window shows.
      final boundary =
          _sceneKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      final image = await boundary?.toImage();
      final bytes = await image?.toByteData(format: ui.ImageByteFormat.png);
      png = bytes?.buffer.asUint8List();
    } else if (cam != null) {
      // 1280 wide in the window's shape, the game's screen inside it.
      final h = _size.isEmpty
          ? 720
          : (1280 * _size.height / _size.width).round();
      final vp = screenRect(
        Size(1280, h.toDouble()),
        1,
        aspect: s.view.aspect,
        force: s.view.forceAspect,
      );
      final image = await renderOffscreen(
        s.shownScene,
        cam,
        1280,
        h,
        2,
        beforeRender: () => s.beforeRender(camera: cam, viewport: vp.size),
        afterRender: s.drawOverlay,
        viewport: vp,
      );
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      png = bytes?.buffer.asUint8List();
    }
    final String out;
    try {
      out = await s.sim.dump(
        dir.path,
        screenshot: png,
        notes: [
          if (widget.debug.speed != 1)
            'debug speed ${widget.debug.speed}× (audio plays at 1×)',
          if (widget.debug.paused) 'debug-paused',
        ],
      );
    } catch (e) {
      widget.log?.call('dump failed: $e');
      return;
    }
    // The frames the window was given (the history ring), beside the
    // re-rendered screenshot: a GPU-side glitch shows only in these.
    if (_history.enabled && _history.length > 0) {
      try {
        await writeShownFrames(_history, out);
      } catch (e) {
        widget.log?.call('dump: shown frames not written: $e');
      }
    }
    widget.log?.call('dump: $out');
    if (mounted) _panelSet(() => _lastDump = out);
  }

  Future<void> _skip(String target) async {
    final FastForwardTarget t;
    try {
      t = FastForwardTarget.parse(target);
    } on FormatException catch (e) {
      widget.log?.call('skip: ${e.message}');
      return;
    }
    _busy = true;
    _panelSet(() => _busyStatus = 'fast-forwarding to $t…');
    final sw = Stopwatch()..start();
    final r = await widget.session.fastForward(
      t,
      onProgress: (time) {
        if (mounted) {
          _panelSet(
            () => _busyStatus =
                'fast-forwarding to $t… ${time.toStringAsFixed(1)} s',
          );
        }
      },
    );
    widget.log?.call(
      'skip to $t: ${r.reached
          ? 'reached'
          : r.why == 'stalled'
          ? 'stalled — the game is waiting for input (a free walk or a QTE): use Restart at with the golden route'
          : 'stopped (${r.why})'} at '
      '${widget.session.runtime.time.toStringAsFixed(2)} s in '
      '${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)} s',
    );
    _lastUs = null;
    _busy = false;
    if (mounted) _panelSet(() => _busyStatus = null);
  }

  /// [route]: `golden`, `this run` or `none`.
  Future<void> _restart(String target, String route) async {
    String? rec;
    try {
      rec = await widget.session.sim.routeLines();
    } catch (_) {
      // A dead sim: the run's route is gone with it.
    }
    final cb = widget.onRestart;
    if (cb == null || !mounted) return;
    _panelSet(() => _busyStatus = 'restarting…');
    cb(target, switch (route) {
      'golden' => (
        replay: null,
        script: widget.golden,
        start: null,
        fallback: null,
      ),
      'this run' when rec != null => (
        replay: InputReplay.parse(rec),
        script: null,
        start: null,
        fallback: null,
      ),
      _ => (replay: null, script: null, start: null, fallback: null),
    });
  }

  // --- Saves (save/load spec R4–R5) ------------------------------------------
  String? _lastSave;

  /// F5 / "Save here": this run's route to now, under the run.
  Future<void> _saveHere() async {
    final dir = _trace?.dir;
    if (dir == null) return;
    // The route to now and the game save of this moment beside it (the
    // load's fallback when the route no longer replays).
    final String? out;
    try {
      out = await widget.session.sim.saveHere(dir.path);
    } catch (e) {
      widget.log?.call('debug save failed: $e');
      return;
    }
    if (out == null) return;
    widget.log?.call('debug save: $out');
    _savesAt = null;
    if (mounted) _panelSet(() => _lastSave = out);
  }

  /// Opens a debug save: its run's start, replayed to its time.
  void _loadDebug(DebugSave d) {
    final cb = widget.onRestart;
    if (cb == null) return;
    _panelSet(() => _busyStatus = 'loading ${d.label}…');
    cb('t:${d.t}', (
      replay: InputReplay.file(d.route),
      script: null,
      start: null,
      fallback: d.fallback,
    ));
  }

  /// Continue from the store's latest checkpoint, or its [save].
  void _continue(String? save) {
    final cb = widget.onRestart;
    if (cb == null) return;
    _panelSet(() => _busyStatus = 'continuing…');
    cb(null, (
      replay: null,
      script: null,
      start: {'kind': 'continue', 'save': ?save},
      fallback: null,
    ));
  }

  /// The panel's save lists, rescanned at most every 2 s.
  List<DebugSave> _debugSaves = const [];
  Stopwatch? _savesAt;
  List<DebugSave> _recentSaves() {
    if (_savesAt == null || _savesAt!.elapsedMilliseconds > 2000) {
      _debugSaves = debugSaves(mcsmPath('runs'));
      _savesAt = Stopwatch()..start();
    }
    return _debugSaves;
  }

  /// The store's game saves: bundle → its script and checkpoint node.
  List<(String, String)> _gameSaves() {
    if (_gameSavesAt == null || _gameSavesAt!.elapsedMilliseconds > 2000) {
      _gameSavesAt = Stopwatch()..start();
      widget.session.sim
          .gameSaves()
          .then((rows) {
            _gameSaveRows = rows;
            if (mounted && _panel) _panelSet(() {});
          })
          .catchError((Object _) {});
    }
    return _gameSaveRows;
  }

  List<(String, String)> _gameSaveRows = const [];
  Stopwatch? _gameSavesAt;

  /// F1 (panel), F5 (debug save), F6 (frame recorder) and F12 (dump)
  /// belong to the player (debug tools spec R10).
  bool _debugKey(KeyEvent e) {
    final k = debugKeyOf(e.logicalKey);
    if (k == null) return false;
    if (e is! KeyDownEvent) return true;
    switch (k) {
      case DebugKey.panel:
        _panelSet(() => _panel = !_panel);
        widget.debug.measureLag(_panel);
      case DebugKey.dump:
        _dump();
      case DebugKey.save:
        _saveHere();
      case DebugKey.recordFrames:
        _recordFrames();
      case DebugKey.review:
        _reviewing ? _closeReview() : _openReview();
    }
    return true;
  }

  // --- The frame recorder (F6) ----------------------------------------------
  // Its status shows in the panel only: a rebuild repaints the scene, which
  // during a RenderDelay hold would show the held frame.
  late final _frames = FrameRecorder(
    log: (m) {
      widget.log?.call(m);
      if (mounted && _panel) _panelSet(() {});
    },
  );

  /// The next ~2 s of frames (half-size PNGs) and their look inputs under
  /// `runs/<stamp>/frames/<n>/`.
  void _recordFrames({double? seconds}) {
    final dir = _trace?.dir;
    if (dir == null) return;
    _frames.start(dir, seconds: seconds);
    if (_panel) _panelSet(() {});
  }

  /// The `--record-frames` windows started so far.
  int _autoRecorded = 0;

  // --- The frame history and the review (F7) --------------------------------
  /// macOS: each frame waits until the GPU is at most two frames behind
  /// (metal_frames.dart); null elsewhere or with MCSM_GPU_FRAME_GATE=off.
  MetalFrameLimiter? _limiter;

  // MCSM_GPU_RING_GATE=off: the vertex rings rewrite buffers in flight, as
  // before flutter_scene P45 (to show the race; glitch_catcher.dart).
  static final _ringGate = () {
    if (Platform.environment['MCSM_GPU_RING_GATE'] == 'off') {
      GpuWriteHazards.gateRings = false;
    }
    // MCSM_STALE_HOLD=allow: GPU pacing may re-present a scene's image from
    // before its last display frame, as before flutter_scene P46.
    if (Platform.environment['MCSM_STALE_HOLD'] == 'allow') {
      Surface.allowStaleImages = true;
    }
    return GpuWriteHazards.gateRings;
  }();

  late final _history = FrameHistory(
    // The catcher reads the ring: it needs one even with --history=0.
    seconds: widget.catchGlitches && widget.historySeconds <= 0
        ? 1
        : widget.historySeconds,
  )..onFrameDone = _catcher?.frameDone;

  /// `--catch=on`: what the macOS window shows, read each frame.
  WindowSurfaceReader? _windowReader;

  /// `--catch=on`: checks every shown frame for a one-frame bright artefact.
  late final GlitchCatcher? _catcher = switch ((
    widget.catchGlitches,
    _trace?.dir,
  )) {
    (true, final d?) => GlitchCatcher('${d.path}/caught', log: widget.log),
    _ => null,
  };
  bool _reviewing = false;
  bool _reviewSaves = false;
  bool _reviewWasPaused = false;
  double _reviewOpenedAt = 0;

  /// `--review-at` fired already.
  bool _autoReviewed = false;

  /// Pauses the game and opens the review over the kept frames.
  void _openReview({bool autoSave = false}) {
    if (_reviewing) return;
    if (!_history.enabled || _history.length == 0) {
      widget.log?.call('review: no frames kept (--history=0?)');
      return;
    }
    _reviewWasPaused = widget.debug.paused;
    _setPaused(true);
    _history.frozen = true;
    _osCursor.reviewing = true;
    setState(() {
      _reviewing = true;
      _reviewSaves = autoSave;
      _reviewOpenedAt = widget.session.runtime.time;
    });
  }

  void _closeReview() {
    if (!_reviewing) return;
    _history.frozen = false;
    _osCursor.reviewing = false;
    setState(() => _reviewing = false);
    if (!_reviewWasPaused) _setPaused(false);
    _gameFocus.requestFocus();
  }

  /// Writes the issue: the F12 dump (state, route, the first marked frame
  /// as its screenshot), then its frames, `issue.json` and the README's
  /// replay lines (spec R3).
  Future<String?> _saveIssue(
    Issue issue,
    Map<String, Uint8List> files,
    Uint8List? screenshot,
  ) async {
    final dir = _trace?.dir;
    if (dir == null) {
      widget.log?.call('issue: no run folder');
      return null;
    }
    final out = await widget.session.sim.dump(
      dir.path,
      screenshot: screenshot,
      notes: [
        'issue (review): ${issue.note.isEmpty ? '(no note)' : issue.note}',
        'debug-paused',
      ],
    );
    for (final MapEntry(:key, :value) in files.entries) {
      File('$out/$key').writeAsBytesSync(value);
    }
    File('$out/issue.json').writeAsStringSync(
      const JsonEncoder.withIndent(' ').convert(issue.toJson()),
    );
    File('$out/README').writeAsStringSync(
      '${issue.readme(out).join('\n')}\n',
      mode: FileMode.append,
    );
    widget.log?.call('issue: $out');
    if (mounted) _panelSet(() => _lastDump = out);
    return out;
  }

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
    if (_catcher case final c?) {
      WindowSurfaceReader.start(c.windowFrame).then((r) {
        if (!mounted) {
          r?.close();
          return;
        }
        _windowReader = r;
        widget.log?.call(
          r == null
              ? 'catch: the window\'s surface can\'t be read here'
              : 'catch: reading the window\'s surface',
        );
      });
    }
    if (!_ringGate) {
      widget.log?.call('gpu ring gate off (MCSM_GPU_RING_GATE=off)');
    }
    if (Surface.allowStaleImages) {
      widget.log?.call('stale held images allowed (MCSM_STALE_HOLD=allow)');
      // MCSM_STALE_DUMP=<dir>: each stale image a held frame re-presents
      // (at least 3 frames old; up to 60) as a PNG named by its scene.
      if (Platform.environment['MCSM_STALE_DUMP'] case final dir?) {
        Directory(dir).createSync(recursive: true);
        var n = 0;
        Surface.debugOnStaleImage = (surface, image, missed) {
          if (missed < 3 || n >= 60) return;
          final k = n++;
          final t = widget.session.runtime.time;
          final path =
              '$dir/${k.toString().padLeft(3, '0')}_t${t.toStringAsFixed(2)}_'
              '${surface.debugLabel ?? 'scene'}_${missed}frames.png';
          final img = image.asImage();
          // Premultiplied RGBA written as RGB: the layer over black.
          img.toByteData(format: ui.ImageByteFormat.rawRgba).then((b) {
            final (w, h) = (img.width, img.height);
            img.dispose();
            if (b == null) return;
            File(
              path,
            ).writeAsBytesSync(encodePng(b.buffer.asUint8List(), w, h));
          });
        };
      }
    }
    widget.session.onUiRendered = (scene, i) {
      _frames.paintedLayer(scene, 'ui$i');
      _history.paintedLayer(scene);
      // --profile: the UI and other scenes drawn over the 3D frame, and
      // their draw calls.
      final p = widget.debug.profiler;
      if (p == null) return;
      p.add('count.ui', 1);
      num draws = 0;
      for (final v in scene.renderStats.latest?.views ?? const []) {
        for (final pass in v.passes) {
          draws += pass.counters.draws;
        }
      }
      p.add('draws.ui', draws.toDouble());
    };
    _limiter = MetalFrameLimiter.create();
    if (widget.keepTicking) {
      _watchdog = Timer.periodic(const Duration(milliseconds: 16), (_) {
        final last = _lastUs;
        if (last != null && _clock.elapsedMicroseconds - last > 50000) {
          SchedulerBinding.instance.scheduleForcedFrame();
        }
      });
    }
    WidgetsBinding.instance.addObserver(this);
    SchedulerBinding.instance.addTimingsCallback(_timings);
    final s = widget.session;
    // The frame graph's game phases (timed on the sim), and the run's own
    // recording.
    s.onPhases = (phases) {
      for (final (p, ms) in phases) {
        widget.debug.openFrame?.add('game:$p', ms);
        widget.debug.profiler?.add('g.$p', ms);
      }
    };
    s.traceDraw = _trace != null;
    widget.session.onTiming = _section;
    widget.debug.simInline = s.sim.inline;
    widget.debug.measureLag(_panel);
    if (_trace case final t?) {
      s.sim.recordTo('${t.dir.path}/route.jsonl');
    }
    widget.session.output?.setPaused(widget.debug.paused);
    widget.session.showCursor = true;
    final state = WidgetsBinding.instance.lifecycleState;
    _windowFocused = state == null || state == AppLifecycleState.resumed;
    // A scripted run plays as a focused window whatever the desktop's focus
    // (as capture runs do): the input gate would drop its events.
    s.sim.post(FocusOp(_windowFocused || s.sim.scripted));
  }

  /// Lua moved the cursor (CursorSetPos, the reticle's re-centring every
  /// frame): as the exe's SetCursorPos, the OS pointer is warped there while
  /// the game holds it, so it never pins at the window edge. Unfocused or
  /// with the F1 panel open, the drawn cursor jumps and follows the pointer
  /// from there. (The sim reports each move with its frame.)
  void _cursorSet(double x, double y) {
    if (warpsPointer(windowFocused: _windowFocused, panelOpen: _panel) &&
        _size != Size.zero) {
      final at = viewPoint(x, y, _screen(_size));
      _cursorChannel.invokeMethod('warp', [at.dx, at.dy]);
      _trace?.note({
        'warp': [x, y],
        'view': [at.dx, at.dy],
      });
      _point = (x, y);
      _offset = (0, 0);
      return;
    }
    final p = _point;
    if (p != null) _offset = (x - p.$1, y - p.$2);
  }

  /// The input gate follows the window's focus (REPORT-input headline 8).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _windowFocused = state == AppLifecycleState.resumed;
    widget.session.sim.post(
      FocusOp(_windowFocused || widget.session.sim.scripted),
    );
  }

  /// The window has focus (the pointer warp needs it; scripted runs pass
  /// the input gate regardless).
  bool _windowFocused = true;

  // --- Input: Flutter events → the exe's engine events (REPORT-input Q2) ---
  Size _size = Size.zero;

  /// The game's screen in the window (screenRect): the menus fill it, the
  /// episodes keep 16:9 inside it.
  Rect _screen(Size size) {
    final v = widget.session.view;
    return screenRect(
      size,
      _pixelRatio,
      aspect: v.aspect,
      force: v.forceAspect,
    );
  }

  double get _pixelRatio =>
      WidgetsBinding.instance.platformDispatcher.views.first.devicePixelRatio;

  /// The device size the game was last told (WindowOp).
  (int, int)? _device;

  /// The window in device pixels is the game's device: a change goes to the
  /// game (its prefs' window sizes; the menus' aspect follows them).
  void _windowSize(Size size) {
    if (size.isEmpty) return;
    final d = devicePixels(size, _pixelRatio);
    if (d == _device) return;
    _device = d;
    widget.session.sim.post(WindowOp(d.$1, d.$2));
  }

  final _buttons = ButtonTracker();
  final _trackpad = TrackpadWheel();

  /// The pointer in the render area, and the virtual cursor's offset from it.
  (double, double)? _point;
  (double, double) _offset = (0, 0);

  /// The pointer left the render area since its last event there.
  bool _outside = true;

  /// The OS cursor is hidden while the pointer is over the game area (macOS:
  /// the runner's NSCursor hide, so "shake to locate" has nothing to
  /// enlarge); the panel and the review show it.
  final _osCursor = OsCursorHider((hidden) {
    if (!Platform.isMacOS) return;
    _cursorChannel.invokeMethod('setHidden', hidden).catchError((_) => null);
  });

  (double, double)? _cursorAt(Offset p) {
    final q = renderAreaPoint(p, _screen(_size));
    if (q == null) {
      _outside = true;
      return null;
    }
    if (_outside) {
      // Back in the render area: no jump, no look input.
      final g = widget.session.view;
      _offset = reentryOffset(
        gameCursor: (g.cursor.x, g.cursor.y),
        entry: q,
        cursorHidden: g.cursorHidden,
      );
      _outside = false;
    }
    _point = q;
    _offset = cursorOffset(
      _offset,
      warping: warpsPointer(windowFocused: _windowFocused, panelOpen: _panel),
      cursorHidden: widget.session.view.cursorHidden,
    );
    final x = (q.$1 + _offset.$1).clamp(0.0, 1.0);
    final y = (q.$2 + _offset.$2).clamp(0.0, 1.0);
    widget.session.sim.post(HostCursorOp(x, y));
    return (x, y);
  }

  void _pointer(PointerEvent e) {
    final sim = widget.session.sim;
    final at = _cursorAt(e.localPosition);
    // Button state follows every event (held VKs too); events are posted
    // only inside the render area.
    final changes = e is PointerDownEvent || e is PointerUpEvent
        ? _buttons.update(e.buttons)
        : const <({int code, int type})>[];
    for (final c in changes) {
      sim.post(KeyOp(vkOfButton(c.code), c.type == 0));
    }
    if (at == null) return;
    final (x, y) = at;
    if (e is PointerMoveEvent || e is PointerHoverEvent) {
      sim.post(PostOp(0x310, 0, x: x, y: y));
    }
    if (e is PointerScrollEvent) {
      final code = wheelCode(e.scrollDelta.dy);
      if (code != null) {
        // The agent is the pick under the cursor as the game stands when
        // the event reaches it.
        sim.post(PostOp(code, 1, x: x, y: y, pick: true));
      }
    }
    if (e is PointerPanZoomStartEvent || e is PointerPanZoomEndEvent) {
      _trackpad.reset();
    }
    if (e is PointerPanZoomUpdateEvent) {
      for (final code in _trackpad.update(e.localPanDelta.dy)) {
        sim.post(PostOp(code, 1, x: x, y: y, pick: true));
      }
    }
    for (final c in changes) {
      sim.post(PostOp(c.code, c.type, x: x, y: y, pick: true));
    }
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (_debugKey(e)) return KeyEventResult.handled;
    // The review has the keyboard; nothing reaches the game meanwhile.
    if (_reviewing) return KeyEventResult.handled;
    final sim = widget.session.sim;
    if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.f3) {
      setState(() => _showLog = !_showLog);
      return KeyEventResult.handled;
    }
    // P, [ and 1–8 belong to the player (no S1 input map binds them); the
    // speed keys only while the panel is open. Bare digits had set the game
    // to 2–5× in play: a finger slipping from W/A/S/D onto 3 or 4 sped
    // scenes up three- and fourfold until 1 was pressed (run
    // 20261027-213511: route dt 3× the frame's from 4660.6 to 4669 s, 5×
    // from 1935 s, 3–4× from 5851 s; the user's "incredibly sped up" scenes).
    if (playerKeyOf(e.logicalKey, panelOpen: _panel) case final k?) {
      if (e is KeyDownEvent || (k.step && e is KeyRepeatEvent)) {
        if (k.speed case final v?) {
          _panelSet(() => widget.debug.speed = v);
        } else if (k.step) {
          if (widget.debug.paused) _panelSet(widget.debug.step);
        } else {
          _setPaused(!widget.debug.paused);
        }
      }
      return KeyEventResult.handled;
    }
    final vk = vkOf(e.logicalKey);
    _trace?.note({
      'key': e.logicalKey.keyLabel,
      'vk': vk,
      'kind': e.runtimeType.toString(),
    });
    if (vk == null) return KeyEventResult.ignored;
    // Auto-repeat is dropped (0x9f1b72).
    if (e is KeyDownEvent) {
      sim
        ..post(KeyOp(vk, true))
        ..post(PostOp(vk, 0));
    } else if (e is KeyUpEvent) {
      sim
        ..post(KeyOp(vk, false))
        ..post(PostOp(vk, 1));
    }
    return KeyEventResult.handled;
  }

  final _padFeed = PadFeed();
  String? _padName;
  int _padChoiceAge = 0;

  /// A chosen controller that isn't connected: no pad matches it.
  static const _noPad = PadDevice(uuid: '', nth: -1, name: '');

  /// Wall-clock gaps between ticks (ms): the UI isolate's frame times.
  final _gaps = <double>[];

  Future<void> _tick(Duration now) async {
    // Should the OS call an unattended app hidden (its window covered, off
    // its Space), Flutter stops scheduling frames: each frame then asks for
    // the next one itself (a forced frame is drawn whatever the lifecycle).
    if (widget.keepTicking && !SchedulerBinding.instance.framesEnabled) {
      SchedulerBinding.instance.scheduleForcedFrame();
    }
    // Before the frame builds anything: the GPU at most two frames behind.
    _limiter?.beginFrame();
    // --catch: the picture the window shows now (before _busy: it counts
    // the window's frames, not the game's).
    _windowReader?.take();
    if (_busy) return;
    final s = widget.session;
    final us = _clock.elapsedMicroseconds;
    final last = _lastUs;
    _lastUs = us;
    if (last != null) _gaps.add((us - last) / 1000);
    final wall = frameDt(last == null ? 0 : (us - last) / 1e6);
    // The exe's frame dt from the wall clock (0x5ab110); the audio follows
    // the game, never the other way round (REPORT-engine).
    final audible = s.audioTime;
    final dt = wall;
    final until = widget.until;
    if (s.finished || (until != null && s.runtime.time >= until)) {
      if (!_reported) {
        _reported = true;
        widget.log?.call(
          'stopped at ${s.runtime.time.toStringAsFixed(2)} s runtime; '
          'audio consumed ${s.output?.consumed().toStringAsFixed(2) ?? '-'} s; '
          '${s.runtime.log.lines.where((l) => l['type'] == 'warning').length} warnings',
        );
        if (_gaps.isNotEmpty) {
          final g = [..._gaps]..sort();
          String pct(double p) =>
              g[((g.length - 1) * p).round()].toStringAsFixed(1);
          widget.log?.call(
            'frame gaps: ${g.length} frames, median ${pct(0.5)} ms, p95 ${pct(0.95)} ms, '
            'max ${g.last.toStringAsFixed(1)} ms, >40 ms: ${g.where((x) => x > 40).length}',
          );
        }
        if (s.look?.shadows case final sh? when sh.timedFrames > 0) {
          widget.log?.call(
            'shadow pass CPU per frame: '
            '${(sh.timedUs / sh.timedFrames / 1000).toStringAsFixed(2)} ms '
            '(${sh.casters} casters)',
          );
          widget.log?.call(
            'shadow atlas layouts: ${sh.layouts.join(' → ')} (largest '
            '${sh.largestTiles} tiles, ${sh.largestTiles * 4} MB)',
          );
          widget.log?.call(
            'occlusion pass with the depth prepass: ${sh.mergedFrames} '
            'frames; apart: ${sh.mergeMisses}',
          );
          if (sh.retainedRecorded > 0) {
            widget.log?.call(
              'occlusion draws retained: ${sh.retainedRecorded} recorded, '
              '${sh.retainedReplayed} replayed',
            );
          }
          if (sh.mapsInstancedDraws + sh.gbufferInstancedDraws > 0) {
            widget.log?.call(
              'instanced: shadow maps ${sh.mapsInstancedDraws} draws of '
              '${sh.mapsInstances} instances, G-buffer '
              '${sh.gbufferInstancedDraws} draws of ${sh.gbufferInstances}',
            );
          }
        }
        widget.log?.call(
          'instanced colour pass: ${TtMeshInstancer.note}, '
          '${TtMeshInstancer.instance?.draws ?? 0} draws of '
          '${TtMeshInstancer.instance?.instances ?? 0} TtMesh instances; '
          'single: ${TtMeshInstancer.instance?.rejected}',
        );
        if (JointPool.enabled) {
          final p = JointPool.instance;
          widget.log?.call(
            'joint pool: ${p.claims} claims, ${p.directWrites} direct writes, '
            '${p.rowUploads} row uploads, ${p.overflows} overflows, '
            '${p.stale} stale, edge ${p.edge}',
          );
        }
        if (s.look?.glow case final g?
            when g.overPrepassFrames + g.ownDepthFrames > 0) {
          widget.log?.call(
            'glow mask over the depth prepass: ${g.overPrepassFrames} '
            'frames; with its own depth: ${g.ownDepthFrames}',
          );
        }
        // The render targets held now (flutter_scene P18), largest first.
        final rt = Surface.debugMemoryReport().entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        final total = rt.fold(0, (t, e) => t + e.value);
        widget.log?.call(
          'render targets: ${(total / 1048576).toStringAsFixed(0)} MB: '
          '${[for (final e in rt.take(24)) '${e.key} ${(e.value / 1048576).toStringAsFixed(1)}'].join('; ')}',
        );
        if (_gc.enabled) {
          widget.log?.call('gc pacing: ${_gc.reliefs} reliefs');
        }
        if (_catcher case final c?) widget.log?.call(c.summary);
        widget.log?.call(
          _limiter?.summary ??
              'frames waited for the GPU: no limiter (not macOS, or '
                  'MCSM_GPU_FRAME_GATE=off)',
        );
        widget.log?.call(
          'paced frames (the last image re-presented): '
          '${s.shownScene.pacedFrameCount} of the shown scene',
        );
        if (_windowReader case final r?) {
          widget.log?.call(
            'catch: window surfaces taken ${r.taken}, missed ${r.missed}'
            '${r.note == null ? '' : ' (${r.note})'}',
          );
        }
        widget.log?.call(
          'held frames with a stale image: ${Surface.staleImages} '
          '(${Surface.allowStaleImages ? 'shown' : 'not shown'}): '
          '${[for (final MapEntry(:key, :value) in Surface.staleBySurface.entries) '$key ${value.$1}× (up to ${value.$2} frames old)'].join('; ')}',
        );
        widget.log?.call(
          'gpu write hazards (ring gate ${_ringGate ? 'on' : 'off'}): '
          '${GpuWriteHazards.total}'
          '${GpuWriteHazards.counts.isEmpty ? '' : ' ${GpuWriteHazards.counts}'}',
        );
        if (s.look case final l? when l.timedFrames > 0) {
          widget.log?.call(
            'look update per frame (refresh, lights, solve, apply): '
            '${[for (final t in l.timing) (t / l.timedFrames / 1000).toStringAsFixed(2)].join(' / ')} ms',
          );
        }
        // A bounded run (--until) closes its window when done.
        if (until != null) {
          _trace?.close(s.runtime.log.toJsonLines());
          final p = widget.debug.profiler;
          Future.wait([
            s.close(),
            if (p != null) p.close(),
            _frames.stop(),
          ]).whenComplete(() => exit(0));
        }
      }
      return;
    }
    _busy = true;
    // The frame runs balanced, the time after it latency (no idle-time
    // collections; GcPacing).
    _gc.beginFrame();
    SchedulerBinding.instance.addPostFrameCallback((_) => _gc.endFrame());
    final prof = widget.debug.profiler;
    final tickStart = _clock.elapsedMicroseconds;
    prof?.beginFrame(t: s.runtime.time, dt: wall);
    // The raw wall gap since the last tick (dt is clamped at 0.1 s).
    if (last != null) prof?.set('gap', (us - last) / 1000);
    final sample = widget.debug.beginFrame()..dt = wall;
    final gameDt = widget.debug.dt(dt);
    // The pad as it is now; the engine's own poll reads it at the frame's
    // input step (docs/formats/engine-api.md "Game pads").
    if (widget.pads case final pads?) {
      // A chosen controller found again each second (by its GUID, else its
      // name): it may connect after the start, or come back.
      if (_padChoiceAge-- <= 0) {
        _padChoiceAge = 60;
        final d = widget.inputDevice;
        pads.chosen = d.specific ? d.resolve(pads.devices()) ?? _noPad : null;
      }
      final r = pads.read();
      if (_padFeed.update(r) case final p?) {
        if (r.connected && _padName != _padFeed.name) {
          _padName = _padFeed.name;
          widget.log?.call('game pad: $_padName');
        } else if (!r.connected && _padName != null) {
          widget.log?.call('game pad: $_padName went away');
          _padName = null;
        }
        s.sim.post(PadOp(p));
      }
    }
    // A debug pause skips the frame (nothing recorded); the picture stays.
    if (gameDt > 0 && _simError == null) {
      try {
        await s.step(gameDt);
      } catch (e) {
        if (!mounted) return;
        // The sim died (perf spec R5 C-f): its error shows, the panel stays
        // live (restart from it).
        _simError = s.simError ?? '$e';
        widget.log?.call('sim stopped: $_simError');
        _busy = false;
        if (mounted) _panelSet(() {});
        return;
      }
      // The view went away while the sim stepped (back to the launcher, a
      // restart): its session and trace are closed.
      if (!mounted) return;
      for (final (x, y) in s.view.cursorSets) {
        _cursorSet(x, y);
      }
    }
    final traceSw = Stopwatch()..start();
    if (_trace case final t?) {
      final fields = s.trace;
      if (fields != null) {
        t.tick(
          t: s.runtime.time,
          game: fields,
          wall: wall,
          dt: dt,
          audible: audible,
          windowFocused: _windowFocused,
          window: (_size.width, _size.height),
        );
      }
      t.maybeWriteEvents(s.runtime.time, s.runtime.log.lines);
    }
    prof?.add('trace', traceSw.elapsedMicroseconds / 1000);
    final camera = s.apply();
    if (_autoRecorded < widget.recordFrames.length &&
        !_frames.recording &&
        s.runtime.time >= widget.recordFrames[_autoRecorded].at) {
      _recordFrames(seconds: widget.recordFrames[_autoRecorded++].seconds);
    }
    if (widget.reviewAt case final r?
        when !_autoReviewed && s.runtime.time >= r.at) {
      _autoReviewed = true;
      // After this frame paints (so the ring holds it).
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _openReview(autoSave: r.save),
      );
    }
    if (_frames.recording) {
      _frames.tick(
        () => lookFrameRecord(
          t: s.runtime.time,
          frame: s.view.frame,
          dt: gameDt,
          wall: wall,
          presented: s.presenting,
          cameraAgent: s.runtime.camera.current?.agent,
          camera: camera,
          viewProjection: camera?.getViewTransform(_screen(_size).size),
          look: s.look,
        ),
        checks: () => lookChecks(s.look),
      );
    }
    final tickMs = (_clock.elapsedMicroseconds - tickStart) / 1000;
    // The tick's own work: its wall time less the wait for the sim's frame
    // (a paint that ran meanwhile counted itself).
    UiWork.add(tickMs - s.awaitedMs);
    prof?.add('tick.total', tickMs);
    sample.tick = tickMs;
    // Open until the next tick: the paint's sections land in it too.
    widget.debug.endFrame(sample, raster: _raster, keepOpen: true);
    final lines = s.runtime.log.lines;
    for (var i = _logSeen; i < lines.length; i++) {
      final l = lines[i];
      final kind = '${l['type']}';
      if (kind == 'sound') continue;
      widget.debug.trace(
        (l['t'] as num?)?.toDouble() ?? 0,
        kind,
        '${l['text'] ?? l['file'] ?? l['name'] ?? l['what'] ?? ''}',
      );
    }
    _logSeen = lines.length;
    _busy = false;
    // A held frame (RenderDelay) is not presented: no repaint, so the
    // previous frame stays on screen as in the exe.
    if (!s.presenting) return;
    _camera = camera;
    if (mounted) setState(() {});
  }

  Timer? _watchdog;

  @override
  void dispose() {
    _osCursor.dispose();
    _watchdog?.cancel();
    _trace?.close(widget.session.runtime.log.toJsonLines());
    widget.debug.profiler?.close();
    widget.debug.measureLag(false);
    SchedulerBinding.instance.removeTimingsCallback(_timings);
    widget.session.onPhases = null;
    widget.session.onTiming = null;
    _gameFocus.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _gc.stop();
    _windowReader?.close();
    _catcher?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    // The F3 strip leaves out the high-volume kinds (sounds, visibility
    // toggles, held frames, footsteps, hitches); events.jsonl keeps them all.
    final recent = s.runtime.log.lines.reversed
        .where((l) => !_stripHidden.contains(l['type']))
        .take(8)
        .map(
          (l) =>
              '${(l['t'] as double).toStringAsFixed(2)} ${l['type']} '
              '${l['text'] ?? l['name'] ?? l['file'] ?? ''}',
        )
        .toList();
    final scene = Directionality(
      textDirection: TextDirection.ltr,
      // The debug texts (the F3 event strip, the hints) sit under no Material:
      // without a default style Flutter draws them with its fallback style,
      // the yellow double underline.
      child: DefaultTextStyle(
        style: const TextStyle(
          color: Color(0xFFFFFFFF),
          fontSize: 12,
          decoration: TextDecoration.none,
        ),
        child: Stack(
          children: [
            Positioned.fill(
              // The scene repaints every frame; its own layer keeps the rest
              // (the F1 panel) from repainting with it.
              child: RepaintBoundary(
                key: _sceneKey,
                child: CustomPaint(
                  painter: _ScenePainter(
                    s.shownScene,
                    _camera,
                    held: !s.presenting,
                    beforeRender: s.beforeRender,
                    onSize: s.setScreen,
                    afterRender: s.drawOverlay,
                    viewportOf: _screen,
                    onTiming: _section,
                    onRendered: (scene, paced) {
                      if (_frames.recording) {
                        _frames.painted(
                          scene,
                          paced: paced,
                          shadow: () => shadowRecord(s.look),
                        );
                      }
                      // A new frame for the review's history: not a repeat
                      // (paced, held), nor while paused or reviewing.
                      final keep =
                          !paced &&
                          s.presenting &&
                          !widget.debug.paused &&
                          !_reviewing;
                      _history.painted(
                        scene,
                        keep
                            ? HistoryMeta(
                                frame: s.view.frame,
                                time: s.runtime.time,
                                wall: _clock.elapsedMicroseconds / 1e6,
                                scene: s.view.bottomScene,
                                render: _renderFacts(s),
                              )
                            : null,
                      );
                    },
                  ),
                ),
              ),
            ),
            if (_simError case final e?)
              Positioned.fill(
                child: Center(
                  child: Text(
                    'The game stopped:\n$e',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFFF8080),
                      fontSize: 16,
                    ),
                  ),
                ),
              ),
            if (s.view.sliceEnded case final scene?)
              Positioned.fill(
                child: Center(
                  child: Text(
                    'End of slice\nThe game opens $scene next, '
                    'which isn\'t in this slice.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFFFFFFF),
                      fontSize: 22,
                    ),
                  ),
                ),
              ),
            if (_showLog)
              Positioned(
                left: 8,
                bottom: 8,
                child: Text(
                  recent.join('\n'),
                  style: const TextStyle(
                    color: Color(0xFFFFFFFF),
                    fontSize: 12,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    final game = Focus(
      focusNode: _gameFocus,
      autofocus: true,
      onKeyEvent: _key,
      child: MouseRegion(
        cursor: SystemMouseCursors.none,
        onExit: (_) {
          _outside = true;
          _osCursor.over = false;
          s.sim.post(const PostOp(0x310, 1));
        },
        // Out of the game area: the next in-area event re-bases the drawn
        // cursor (reentryOffset).
        onEnter: (_) {
          _outside = true;
          _osCursor.over = true;
        },
        child: Listener(
          onPointerDown: (e) {
            // A click on the game takes the keyboard back from the panel.
            if (!_gameFocus.hasFocus) _gameFocus.requestFocus();
            _pointer(e);
          },
          onPointerUp: _pointer,
          onPointerMove: _pointer,
          onPointerHover: _pointer,
          onPointerSignal: _pointer,
          onPointerPanZoomStart: _pointer,
          onPointerPanZoomUpdate: _pointer,
          onPointerPanZoomEnd: _pointer,
          child: LayoutBuilder(
            builder: (context, c) {
              _size = c.biggest;
              _windowSize(_size);
              return scene;
            },
          ),
        ),
      ),
    );
    final s2 = widget.session;
    return Focus(
      // F1/F12 also while a panel field has the keyboard.
      onKeyEvent: (_, e) =>
          _debugKey(e) ? KeyEventResult.handled : KeyEventResult.ignored,
      child: Row(
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(child: game),
                // A speed other than 1× never goes unnoticed.
                if (widget.debug.speed != 1)
                  Positioned(
                    left: 8,
                    top: 8,
                    child: IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        color: const Color(0xAA000000),
                        child: Text(
                          'speed ${widget.debug.speed.toStringAsFixed(widget.debug.speed == widget.debug.speed.roundToDouble() ? 0 : 1)}×',
                          style: const TextStyle(
                            color: Color(0xFFFFD54F),
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (_reviewing)
                  Positioned.fill(
                    child: ReviewView(
                      history: _history,
                      openedAt: _reviewOpenedAt,
                      onSave: _saveIssue,
                      onClose: _closeReview,
                      autoSave: _reviewSaves,
                    ),
                  ),
              ],
            ),
          ),
          if (_panel)
            MouseRegion(
              cursor: SystemMouseCursors.resizeLeftRight,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragUpdate: (d) => setState(() {
                  final most = MediaQuery.sizeOf(context).width - 240;
                  _panelWidth = (_panelWidth - d.delta.dx)
                      .clamp(260.0, most < 260 ? 260.0 : most)
                      .toDouble();
                }),
                child: Container(width: 6, color: const Color(0xFF2A2D33)),
              ),
            ),
          if (_panel) SizedBox(width: _panelWidth, child: _panelView(s2)),
        ],
      ),
    );
  }

  /// The panel's widget, rebuilt at most every [_panelPeriodMs] while the
  /// game runs (each frame while paused, and at once after a panel action):
  /// the same instance otherwise, so Flutter skips its build, layout and
  /// (behind its RepaintBoundary) its paint. A full rebuild every frame
  /// halved the frame rate.
  Widget _panelView(Session s2) {
    final cached = _panelCache;
    if (cached != null &&
        !_panelDirty &&
        !widget.debug.paused &&
        _panelClock.elapsedMilliseconds < _panelPeriodMs) {
      return cached;
    }
    _panelDirty = false;
    _panelClock.reset();
    return _panelCache = RepaintBoundary(
      child: DebugPanel(
        state: widget.debug,
        status: DebugStatus(
          time: s2.runtime.time,
          frame: s2.view.frame,
          camera: s2.runtime.camera.current?.agent,
          bottomScene: s2.view.bottomScene,
          busy: _busyStatus,
          lastDump: _lastDump,
        ),
        chores: _chores,
        onPause: _setPaused,
        onStep: () => _panelSet(widget.debug.step),
        onSpeed: (v) => _panelSet(() => widget.debug.speed = v),
        onDump: _dump,
        onRecordFrames: _recordFrames,
        onReview: _openReview,
        frames: _frames.recording
            ? 'recording frames…'
            : _frames.writing
            ? 'writing ${_frames.frames} frames…'
            : _frames.lastDir == null
            ? null
            : 'frames: ${_frames.frames} in ${_frames.lastDir}',
        onSkip: _skip,
        routes: [if (widget.golden != null) 'golden', 'this run', 'none'],
        autopilot: s2.autopilotLive,
        onAutopilot: (on) => _panelSet(() => s2.autopilotLive = on),
        godMode: s2.godMode,
        onGodMode: (on) => _panelSet(() {
          s2.godMode = on;
          // A failed QTE kills too: the autopilot takes them.
          if (on) s2.autopilotLive = true;
        }),
        renderQuality: s2.renderQuality,
        onRenderQuality: (v) => _panelSet(() => s2.renderQualityPref = v),
        onRestart: _restart,
        onLauncher: widget.onLauncher,
        info: _gameInfo(),
        debugSaves: _recentSaves(),
        gameSaves: _gameSaves(),
        lastSave: _lastSave,
        onSaveHere: _saveHere,
        onLoadDebug: _loadDebug,
        onContinue: _continue,
      ),
    );
  }

  static const _panelPeriodMs = 250;
  Widget? _panelCache;
  bool _panelDirty = true;
  final _panelClock = Stopwatch()..start();

  /// A panel action's state change: the panel shows it at once.
  void _panelSet(VoidCallback f) {
    _panelDirty = true;
    setState(f);
  }
}

class _ScenePainter extends CustomPainter {
  _ScenePainter(
    this.scene,
    this.camera, {
    this.held = false,
    this.beforeRender,
    this.onSize,
    this.afterRender,
    this.onTiming,
    this.onRendered,
    required this.viewportOf,
  });
  final Scene scene;

  /// The game's screen in a window of the given size (screenRect).
  final Rect Function(Size size) viewportOf;

  /// Whether the game holds this frame (RenderDelay, a popped "Chore" camera
  /// layer): the exe draws nothing, so the previous image stays. The scene
  /// graph already has the held frame's state (the next shot's poses and
  /// blocking), so a rebuild meanwhile (a pause, a panel action, a dump)
  /// keeps the last painted layer instead of drawing that state through the
  /// last presented camera.
  final bool held;

  /// The frame recorder's hook after the scene rendered (null when it isn't
  /// recording): [paced] when flutter_scene re-presented the last image.
  final void Function(Scene scene, bool paced)? onRendered;

  /// `--profile`'s paint sections.
  final void Function(String section, double ms)? onTiming;
  final Camera? camera;

  /// Runs after this frame's scene tick and before its render (the look's
  /// per-caster shadow maps).
  final void Function({Camera? camera, Size? viewport})? beforeRender;

  /// The paint size in pixels, each frame (the receivers' sRandomLookup scale).
  final void Function(double width, double height)? onSize;

  /// Draws over the rendered scene in its viewport (the UI overlay).
  final void Function(Canvas canvas, Rect viewport)? afterRender;

  @override
  void paint(Canvas canvas, Size size) {
    final c = camera;
    if (c == null) return;
    final sw = Stopwatch()..start();
    void lap(String section) {
      onTiming?.call(section, sw.elapsedMicroseconds / 1000);
      sw.reset();
    }

    // Tick first so the shadow maps see this frame's transforms and joints;
    // render then skips its own tick.
    scene.update(1 / 60);
    lap('paint.sceneUpdate');
    final ratio =
        WidgetsBinding.instance.platformDispatcher.views.first.devicePixelRatio;
    // The game's screen (0x489720), with black bars around it.
    final vp = viewportOf(size);
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF000000),
    );
    onSize?.call(vp.width * ratio, vp.height * ratio);
    sw.reset();
    // GPU pacing (flutter_scene re-presents the previous image while a frame
    // is still in flight): logged per frame, a held 3D frame repeats. A held
    // frame draws nothing, so it runs no shadow maps either: they would be
    // wasted, and would upload joints and shadow rows under frames still in
    // flight.
    final held = sceneHoldsFrame(scene, vp);
    if (!held) beforeRender?.call(camera: c, viewport: vp.size);
    lap('paint.shadows');
    final paced = scene.pacedFrameCount;
    scene.render(c, canvas, viewport: vp);
    lap('paint.sceneRender');
    // The render graph's passes (CPU encode time and draw calls).
    if (onTiming case final f? when scene.pacedFrameCount == paced) {
      for (final v in scene.renderStats.latest?.views ?? const []) {
        for (final p in v.passes) {
          f('r.${p.name}', p.cpuMicros / 1000);
          f('draws.r.${p.name}', p.counters.draws.toDouble());
        }
      }
      sw.reset();
    }
    if (scene.pacedFrameCount != paced) onTiming?.call('paced.3d', 1);
    if (held != (scene.pacedFrameCount != paced)) {
      onTiming?.call('paced.mispredicted', 1);
    }
    onRendered?.call(scene, scene.pacedFrameCount != paced);
    if (GpuStress.instance case final g? when scene.pacedFrameCount == paced) {
      if (scene.surface.lastSwapchainColorTexture(0) case final t?) g.after(t);
    }
    afterRender?.call(canvas, vp);
    lap('paint.overlay');
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => !held;
}
