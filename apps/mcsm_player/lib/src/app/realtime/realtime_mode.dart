import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderBox, RenderRepaintBoundary;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_gpu/gpu.dart'
    show
        GpuMemory,
        prismarineGcIdle,
        prismarineGcIdleSupported,
        prismarineHeap,
        prismarineEvacuate,
        prismarineEvacuateSupported,
        prismarineOldSpace,
        prismarineOldSpaceSupported;
import 'package:mcsm_chore/mcsm_chore.dart' show SliceIndex;
import 'package:mcsm_game/mcsm_game.dart'
    show
        CameraShift,
        DebugMenuEntry,
        ExtensionOp,
        FocusOp,
        HostCursorOp,
        InputReplay,
        KeyOp,
        PadOp,
        PadState,
        PostOp,
        WindowOp;
import 'package:mcsm_look/mcsm_look.dart' show CameraCut;
import 'package:mcsm_look_scene/mcsm_look_scene.dart' show FrameOutputs;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show EventLog;
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_debug/prismarine_debug.dart';
import 'package:prismarine_loop/prismarine_loop.dart';
import 'package:prismarine_pad/prismarine_pad.dart'
    show HostPads, PadButton, PadDevice, PadReading;
import 'package:prismarine_ui/prismarine_ui.dart'
    show UiEvent, UiReplica, UiScreen;
import 'package:vector_math/vector_math.dart' show Vector3;

import '../../binding/camera.dart' show ViewCamera, worldCamera;
import '../brightness.dart' show UiBrightness, brightnessOf;
import '../capture_ui.dart' show sceneTextStyle;
import '../debug/debug_panel.dart';
import '../debug/debug_state.dart';
import '../debug/fast_forward.dart';
import '../debug/frame_recorder.dart';
import '../debug/free_cam.dart';
import '../debug/game_info.dart';
import '../debug/issue_replay.dart';
import '../debug/play_pad.dart';
import '../debug/play_press_script.dart';
import '../debug/profiling.dart' show closeProfiler;
import '../debug/review_shots.dart';
import '../debug/saves.dart' show DebugSave, debugSaves;
import '../debug/scene_copy.dart';
import '../debug/ui_key_script.dart';
import '../launch/args.dart' show InputDevice;
import '../launch/graphics_options.dart' show graphicsOptions;
import '../menu/game_catalog.dart' show CatalogEntry;
import '../menu/game_menu.dart' show PlayerOptions;
import '../mods/mod_notice.dart';
import '../mods/play_mods.dart' show modsScreen;
import '../mods/scripts/play_session.dart';
import '../mods/scripts/player_scripts.dart' show PlayerScripts, ScriptControls;
import '../mods/scripts/script_screens.dart';
import '../platform/active_input.dart';
import '../platform/bindings.dart' show InputBindings;
import '../platform/fight_bindings.dart' show fightScreen;
import '../platform/frame_delivery.dart';
import '../platform/frame_rate_limit.dart';
import '../platform/input_map.dart';
import '../platform/mod_actions.dart';
import '../platform/mouse_sensitivity.dart';
import '../platform/pointer_travel.dart';
import '../platform/quit.dart';
import '../platform/viewport.dart';
import '../platform/window_mode.dart' show WindowModes;
import '../run_trace.dart';
import '../session/render_host.dart' show RenderHostHidden;
import '../session/save_preview.dart' show SavePreviewShots;
import '../session/session.dart';
import 'frame_log.dart';
import 'gap_stats.dart';
import 'look_jumps.dart';
import 'play_settings.dart';
import 'skip_rows.dart';

part 'free_look.dart';
part 'log_overlay.dart';
part 'panel_dock.dart';
part 'play_presses.dart';
part 'player_stack.dart';
part 'realtime_debug.dart';
part 'realtime_gc.dart';
part 'realtime_input.dart';
part 'realtime_tick.dart';
part 'scene_painter.dart';
part 'script_input.dart';
part 'developer_page.dart';
part 'menu_keys.dart';
part 'pause_page.dart';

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
    this.onFinished,
    this.golden,
    this.keepTicking = false,
    this.recordFrames = const [],
    this.panel = false,
    this.historySeconds = 3,
    this.catchGlitches = false,
    this.reviewAt,
    this.shotAt = const [],
    this.shotScale = 1,
    this.pads,
    this.inputDevice = InputDevice.auto,
    this.bindings,
    this.gcPaced = false,
    this.gcIdle,
    this.gcCompact,
    this.gcRounds,
    this.pace,
    this.backdrop = false,
    this.onFirstPicture,
    this.menuSettings,
    this.playthrough,
  });
  final Session session;

  /// The slot of the playthrough, for the player scripts.
  final String? playthrough;

  /// The player's options and the game folder's episodes for Settings in
  /// the pause menu, or null for a run without Settings in play.
  final ({PlayerOptions options, Map<int, List<CatalogEntry>> catalog})
  Function()?
  menuSettings;

  /// `--gc=paced`: no idle-time collections ([GcPacing]).
  final bool gcPaced;

  /// `--gc-idle`: the idle point's young collection, from and at most this
  /// much new space in use (MB); null: none.
  final (int, int)? gcIdle;

  /// `--gc-compact`: a switch's hold compacts the old space once its
  /// capacity grew this much (MB) past what the last compaction left;
  /// null: never.
  final int? gcCompact;

  /// `--gc-rounds`: the most MB a round of compaction moves and the fullest
  /// page it takes, in percent; null: the hold compacts.
  final (int, int)? gcRounds;

  /// `--pace`: null picks the rate (FramePace), 1 steps every display
  /// frame, 2 to 4 every n-th.
  final int? pace;

  /// The session draws a backdrop under other widgets, such as the main
  /// menu's key art. It takes no input, draws neither the game's UI nor its
  /// cursor, moves no pointer and records no run.
  final bool backdrop;

  /// Called once, when the first picture of the session is painted.
  final VoidCallback? onFirstPicture;

  /// The host's game pads (`--pad=on`), read once a frame.
  final HostPads? pads;

  /// The launcher's Input choice: a chosen controller is the only one read.
  final InputDevice inputDevice;

  /// The player's remapping, applied before the game receives an input.
  /// Null keeps the game's own inputs, as scripted and unattended runs do.
  final InputBindings? bindings;

  /// The developer keys of a run without the player's bindings.
  static final _defaultBindings = InputBindings.defaults();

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

  /// `--shot-at`: an F12 dump at the frame that reaches the first time, a
  /// screenshot at the frame that reaches each.
  final List<double> shotAt;

  /// The shots' pixels per logical pixel, the window's own when null and
  /// the replayed route's window across the 3D view when 0.
  final double? shotScale;

  /// An unattended run (`--background=on`): when the OS stops sending frames
  /// (an occluded or off-Space window), frames are forced so the run goes on.
  final bool keepTicking;
  final double? until;
  final void Function(String)? log;

  /// The F1 panel's state (shared across restarts).
  final DebugState debug;

  /// "Restart at": a new session along a route to [target] (PlayerHost);
  /// with a `start`, a new session that starts so (the panel's Continue)
  /// and no target.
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

  /// Called once with what the game opens next when the slice ended
  /// ([Session.finished]) in a run without `--until`.
  final void Function(String next)? onFinished;

  @override
  State<PlayerApp> createState() => _PlayerAppState();
}

/// Event kinds the F3 strip doesn't show (they flood it; events.jsonl has them).
const _stripHidden = {'sound', 'visible', 'held', 'footstep', 'hitch'};

class _PlayerAppState extends State<PlayerApp>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final Ticker _ticker;

  /// The VM's collections at their thresholds and at the idle points.
  late final GcPacing _gc = _newGc();

  /// The game's steps against the display's frames. A route's replay
  /// steps its recorded frames, one a tick, so only a given number paces
  /// it ([_paced]).
  late final _pace = FramePace(enabled: widget.pace != 1, fixed: widget.pace);

  /// The interval of the engine's frames, which paces the steps.
  final _vsync = VsyncInterval();
  int _paceTicks = 0;
  double _simMs = 0;

  /// The display's frame interval (60 Hz where it isn't known).
  static int _frameMicros() {
    final views = ui.PlatformDispatcher.instance.views;
    final hz = views.isEmpty ? 0.0 : _refreshRate(views.first);
    return hz >= 24 ? (1e6 / hz).round() : 16667;
  }

  /// [view]'s display's refresh rate, 0 when the embedder names no display
  /// for it (Linux's GTK embedder under a headless Wayland compositor:
  /// `FlutterView.display` then fails its null check).
  static double _refreshRate(ui.FlutterView view) {
    try {
      return view.display.refreshRate;
    } on TypeError {
      return 0;
    }
  }

  /// The display's frame interval in seconds, unrounded, 0 where it isn't
  /// known.
  static double _displaySeconds() {
    final views = ui.PlatformDispatcher.instance.views;
    final hz = views.isEmpty ? 0.0 : _refreshRate(views.first);
    return hz >= 24 ? 1 / hz : 0;
  }

  /// The frame dt is real elapsed time (the exe's QPC), not the Ticker's
  /// frame timestamps, which fall behind real time when frames are slow.
  final _clock = Stopwatch()..start();
  int? _lastUs;
  ViewCamera? _camera;
  bool _busy = false;
  bool _reported = false;

  /// The first picture was painted ([PlayerApp.onFirstPicture]).
  bool _pictured = false;

  /// The session keeps its record for diagnosis: the run folder, the
  /// review's frame history and the frame gaps. A backdrop keeps none.
  late final bool _keeps = !widget.backdrop && widget.session.diagnostics;

  /// The run's diagnosis record (trace.jsonl + events.jsonl).
  late final RunTrace? _trace = openRunRecord(keep: _keeps, log: widget.log);

  /// Heap snapshots at chosen game times (MCSM_HEAP_SNAPSHOT).
  final HeapSnapshots? _heapSnapshots = HeapSnapshots.fromEnvironment();

  /// The debug event list (F3).
  bool _showLog = false;

  // --- The F1 debug panel (debug tools spec) ---------------------------------
  late bool _panel = widget.panel;
  late final _tool = _LookTool(this);
  late final _free = _FreeLook(this);

  /// The panel's width; its left edge drags.
  double _panelWidth = 380;

  /// The panel's game state, rebuilt at most every 250 ms (every frame
  /// while paused, so a step shows at once).
  List<InfoSection> _info = const [];
  int _infoFrame = -1;
  final _infoClock = Stopwatch()..start();

  bool _infoAsked = false;

  /// The sim's crash (the game stops; the panel stays live).
  String? _simError;

  String? _lastDump, _busyStatus;
  int _logSeen = 0;
  double _raster = 0;

  final _gameNames = <String, String>{}, _profNames = <String, String>{};

  /// A timed section into the profiler and the frame graph's open frame
  /// (the tick's and then its paint's).
  void _section(String section, double ms) {
    widget.session.switches.section(section, ms);
    if (section.startsWith('paint.')) UiWork.add(ms, paint: true);
    widget.debug.profiler?.add(section, ms);
    widget.debug.openFrame?.add(section, ms);
  }

  // alloc-cold: once per scene's last cut.
  /// Starts the old space's mark for the coming switch's compaction. The cut
  /// that ends the shown scene ends in [left] seconds.
  void _sceneEnding(double left) {
    final before = _gc.premarks;
    _gc.premark();
    widget.log?.call(
      'early mark: the cut that ends the shown scene ends in '
      '${left.toStringAsFixed(2)} s; '
      '${_gc.premarks > before ? 'old-space mark started' : 'no mark started (no compaction due, or one started in the last 10 s)'}',
    );
  }

  late final List<String> _chores = () {
    return [
      for (final f in sliceFiles(widget.session.view.slice.root, 'json/chore'))
        if (f.baseName.endsWith('.chore.json'))
          f.baseName.replaceAll('.chore.json', ''),
    ]..sort();
  }();
  final _gameFocus = FocusNode();

  /// The 3D view's layer (the dump's screenshot of a held frame).
  final _sceneKey = GlobalKey();

  void _timings(List<FrameTiming> ts) {
    // A backdrop's host logs the frames' timings itself.
    if (!widget.backdrop) _frameLog?.timings(ts);
    if (ts.isNotEmpty) _raster = ts.last.rasterDuration.inMicroseconds / 1000;
    widget.debug.profiler?.timings(ts);
  }

  void _setPaused(bool paused) {
    // A paused game re-centres nothing: the pointer goes free.
    if (paused) _letGo();
    widget.debug.paused = _tool.held.value = paused;
    widget.session.output?.setPaused(widget.debug.halted);
    _panelSet(() {});
  }

  // --- Saves ----------------------------------------------------------------
  String? _lastSave;

  /// The panel's save lists, rescanned at most every 2 s.
  List<DebugSave> _debugSaves = const [];
  Stopwatch? _savesAt;

  List<(String, String)> _gameSaveRows = const [];
  Stopwatch? _gameSavesAt;

  // --- The frame recorder (F6) ----------------------------------------------
  // Its status shows in the panel only: a rebuild repaints the scene, which
  // during a RenderDelay hold would show the held frame.
  late final _frames = FrameRecorder(
    log: (m) {
      widget.log?.call(m);
      if (mounted && _panel) _panelSet(() {});
    },
  );

  /// The `--record-frames` windows started so far.
  int _autoRecorded = 0;

  // --- The frame history and the review (F7) --------------------------------
  /// macOS: each frame waits until the GPU is at most two frames behind
  /// (metal_frames.dart); null elsewhere or with MCSM_GPU_FRAME_GATE=off.
  MetalFrameLimiter? _limiter;

  late final _history = reviewHistory(
    keep: _keeps,
    seconds: widget.historySeconds,
    catchGlitches: widget.catchGlitches,
    copy: SceneCopy(),
  )..onFrameDone = _catcher?.frameDone;

  /// The ring's frames as the window shows them, with the UI's screens.
  late final _reviewShots = ReviewShots(
    _history,
    boundary: () => _sceneKey.currentContext?.findRenderObject(),
    screen: _screen,
    log: widget.log,
  );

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
  bool _reviewing = false, _reviewOpening = false;
  final _dev = _DeveloperMenu();
  final _pause = _PauseMenu();
  bool _reviewSaves = false;
  bool _reviewWasPaused = false;
  double _reviewOpenedAt = 0;

  /// `--review-at` fired already.
  bool _autoReviewed = false;

  /// The shots of [PlayerApp.shotAt] taken.
  int _shots = 0;

  /// The last shot's encoding and writing, which the next shot waits for.
  Future<void> _shotWritten = Future.value();

  late final _savePreviews = SavePreviewShots(log: widget.log);

  @override
  void initState() {
    super.initState();
    // The run's events.jsonl has every line of the log (RunTrace).
    widget.session.runtime.log.window = EventLog.realTimeWindow;
    // The prompts show the inputs that the run applies.
    if (widget.bindings case final b?) {
      UiActiveInput.fight = b.shownInFight;
      UiActiveInput.bound.value = b.shown;
    }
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
    // The frame graph's game phases, timed on the sim, and the recording.
    s.onPhases = (phases) {
      // The sections' names made once per phase (perf: two strings per
      // phase a frame).
      _simMs = 0;
      for (var i = 0; i < phases.length; i++) {
        final (p, ms) = phases[i];
        _simMs += ms;
        widget.debug.openFrame?.add(_gameNames[p] ??= 'game:$p', ms);
        widget.debug.profiler?.add(_profNames[p] ??= 'g.$p', ms);
      }
    };
    s.traceDraw = _trace != null;
    widget.session.onTiming = _section;
    // S2's plans recorded at most one a frame, the newest
    // (MCSM_RENDER_PACE=off: every plan as it lands, as a capture does).
    if (Platform.environment['MCSM_RENDER_PACE'] != 'off') {
      s.renderer?.paceToFrames();
    }
    _wireGc(s);
    s
      ..onSwitchHold = _gc.switchHold
      ..onSceneComing = _gc.premark
      ..onSceneEnding = _sceneEnding;
    widget.debug.simInline = s.sim.inline;
    widget.debug.measureLag(_panel);
    if (_trace case final t?) {
      s.sim.recordTo('${t.dir.path}/route.jsonl');
    }
    widget.session.output?.setPaused(widget.debug.halted);
    widget.session.showCursor = !widget.backdrop;
    _focus.lifecycle(WidgetsBinding.instance.lifecycleState);
    // A backdrop leaves the key window's channel to the game's session.
    if (widget.backdrop) return;
    final play = _ScriptPlay(this);
    _scripts = PlaySession.of(
      s,
      playthrough: widget.playthrough,
      paused: () => _pause.shown,
      controls: play,
    );
    if (_scripts != null) _scriptPlay = play;
    if (_scripts case final p?) PlayerScripts.shared!.opened(p);
    WindowModes.shared.watchGame(() => widget.session.windowedPref);
    _windowChannel.setMethodCallHandler((call) async {
      if (call.method == 'key' && call.arguments is bool) {
        _keyWindow(call.arguments as bool);
      }
      return null;
    });
    _askWaylandTarget();
    // The runner's answer is null where it reports no key window (other
    // platforms, unattended runs, which never become key).
    _windowChannel
        .invokeMethod<bool>('isKey')
        .then((k) {
          if (k != null && mounted) _keyWindow(k);
        })
        .catchError((_) {});
    // A scripted run plays as a focused window whatever the desktop's focus
    // (as capture runs do): the input gate would drop its events.
    s.sim.post(FocusOp(_windowFocused || s.sim.scripted));
  }

  /// The input gate follows the window's focus. A window off screen owes
  /// no pictures and holds no switch.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_focus.lifecycle(state)) _focusChanged();
    _offScreen =
        state == AppLifecycleState.hidden || state == AppLifecycleState.paused;
    widget.session.switches.away(_offScreen);
  }

  bool _offScreen = false;

  /// Windows' engine reports its view's focus (the key window on macOS is
  /// the runner's "mcsm/window").
  @override
  void didChangeViewFocus(ui.ViewFocusEvent event) {
    _keyWindow(event.state == ui.ViewFocusState.focused);
  }

  void _keyWindow(bool key) {
    if (_focus.keyWindow(key)) _focusChanged();
  }

  void _focusChanged() {
    widget.session.sim.post(
      FocusOp(_windowFocused || widget.session.sim.scripted),
    );
    // Back in focus, the pointer is wherever it was left: the next
    // event in the render area re-bases the drawn cursor, as a re-entry does
    // (PointerTravel.reenter: a hidden cursor keeps its place).
    if (_windowFocused) {
      _outside = true;
    } else {
      _letGo();
    }
  }

  /// The window has focus (the pointer warp needs it; scripted runs pass
  /// the input gate regardless).
  bool get _windowFocused => _focus.focused;
  final _focus = WindowFocus();

  // --- Input: Flutter events → the exe's engine events ---
  Size _size = Size.zero;

  /// The device size the game was last told (WindowOp).
  (int, int)? _device;

  final _buttons = ButtonTracker();
  late final _trackpad = TrackpadWheel.of(widget.session.view.slice.root);

  /// The game's cursor from the pointer's travel across the warps.
  final _travel = PointerTravel();
  final _warpEcho = WarpEcho();

  /// Mouse-look on macOS and on a Wayland display of Linux: the pointer
  /// held, the game's cursor from the mouse's own movement (no host
  /// elsewhere: today's warps).
  late final _look = MouseLook(
    Platform.isMacOS ? MacMouseLookHost.find('McsmMouseLook') : _waylandLook,
  );

  /// The pointer left the render area since its last event there.
  bool _outside = true;

  /// The OS cursor is hidden while the pointer is over the game area (macOS:
  /// the runner's NSCursor hide, so "shake to locate" has nothing to
  /// enlarge); the panel and the review show it.
  final _osCursor = OsCursorHider((hidden) {
    if (!Platform.isMacOS) return;
    _cursorChannel.invokeMethod('setHidden', hidden).catchError((_) => null);
  });

  /// The pointer is over the game area.
  bool _overGame = false;

  /// The player's mouse sensitivity over the game's cursor in mouse-look.
  final _lookScale = LookScale();

  /// An open screen of the UI shows the platform's pointer over the game
  /// area in place of the game's cursor ([UiPlatformPointer]).
  bool _uiPointer = false;

  void _showOsCursor() => _osCursor.over = _overGame && !_osPointer;

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (_debugKey(e, game: true) || _free.on) return KeyEventResult.handled;
    if (_scriptKey(e)) return KeyEventResult.handled;
    // The review and the developer page have the keyboard. Nothing reaches
    // the game meanwhile.
    if (_reviewing || _dev.open || _pause.shown) return KeyEventResult.handled;
    final sim = widget.session.sim;
    if (speedKeyOf(e.logicalKey, panelOpen: _panel) case final v?) {
      if (widget.session.developerKeys && e is KeyDownEvent) {
        _panelSet(() => widget.debug.speed = v);
      }
      return KeyEventResult.handled;
    }
    if (_uiKey(e)) return KeyEventResult.handled;
    if (widget.bindings case final b?) return _boundKey(e, b);
    final vk = vkOf(e.logicalKey);
    _trace?.note({
      'key': e.logicalKey.keyLabel,
      'vk': vk,
      'kind': e.runtimeType.toString(),
    });
    if (vk == null) return KeyEventResult.ignored;
    // Auto-repeat is dropped, as the exe's window procedure does.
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

  /// The game's input of each key held down, as the bindings gave it at
  /// its press.
  final _keyInputs = <int, UiInput?>{};

  /// The same of each mouse button that is down.
  final _buttonInputs = <UiInput, UiInput?>{};

  /// The keys a screen of the UI took on their way down, whose way up the
  /// game does not receive either.
  final _uiKeys = <LogicalKeyboardKey>{};

  /// Whether the last tick stepped faster for a screen (UiHurry).
  bool _hurried = false;

  /// MCSM_UI_KEYS: the UI's own keys pressed at game times.
  final _uiKeyScript = UiKeyScript.fromEnvironment();
  late final bool Function(UiKey key) _pressUiKey = _postUiKey;

  /// MCSM_PLAY_PRESS: the mouse and keys pressed at game times.
  final _playScript = PlayPressScript.fromEnvironment();
  late final void Function(PlayPress step) _pressPlay = _playPressLater;
  Offset? _playAt;
  int _playContact = 9100;

  /// The pad's shoulder buttons of the last read, for their presses.
  bool _padLeft = false, _padRight = false;

  late final _padFeed = PadFeed()..bindings = widget.bindings;

  /// The game clock of the frame whose UI model the screens show.
  double _shownClockOf() => widget.session.view.shownClock;
  late final double Function() _shownClock = _shownClockOf;
  String? _padName;
  int _padChoiceAge = 0;

  /// A chosen controller that isn't connected: no pad matches it.
  static const _noPad = PadDevice(uuid: '', nth: -1, name: '');

  /// Wall-clock gaps between ticks (ms): the UI isolate's frame times. A
  /// session without its record keeps none.
  late final _gaps = GapStats();

  /// MCSM_FRAME_LOG's ticks and engine frame timings (frame_log.dart).
  final _frameLog = FrameLog.shared;

  Future<void> _tick(Duration now) async {
    // Should the OS call an unattended app hidden (its window covered, off
    // its Space), Flutter stops scheduling frames: each frame then asks for
    // the next one itself (a forced frame is drawn whatever the lifecycle).
    if (widget.keepTicking && !SchedulerBinding.instance.framesEnabled) {
      SchedulerBinding.instance.scheduleForcedFrame();
    }
    // The display frame's own time, before the limiter's wait: steps a
    // whole number of display frames apart get even game steps.
    final us = _clock.elapsedMicroseconds;
    // Before the frame builds anything: the GPU at most two frames behind.
    _limiter?.beginFrame();
    // --catch: the picture the window shows now (before _busy: it counts
    // the window's frames, not the game's).
    _windowReader?.take();
    final s = widget.session;
    // The picture that this display frame paints, taken before the screens
    // over it build (their tickers run after this one), so they show its
    // frame's UI model in the same frame. The player's frame delivery picks
    // it among the finished pictures.
    s.renderer?.runner.pictures = FrameDeliverySetting.pictures;
    if (s.presenting && (s.renderer?.latch() ?? false) && mounted) {
      setState(() {});
    }
    _frameLog?.tick(now, s.runtime.time, _busy ? 'busy' : 'run');
    _vsync.add(now.inMicroseconds);
    if (_busy) return;
    if (_paceTicks++ & 127 == 0) {
      _pace.setInterval(_vsync.intervalSeconds(_displaySeconds()));
    }
    // The player's frame rate limit, from the next step; `--pace` wins.
    if (widget.pace == null) {
      _pace.fixed = frameRateDivisor(
        FrameRateLimitSetting.limit,
        1 / _pace.intervalSeconds,
      );
    }
    final paced =
        _pace.enabled && (widget.pace != null || s.view.routeScreenWidth == 0);
    final last = _lastUs;
    // A paced step is whole display frames long; else the wall clock's gap.
    final stepUs = paced ? _pace.begin(us) : (last == null ? 0 : us - last);
    if (stepUs < 0) return;
    _lastUs = us;
    if (last != null && _keeps) _gaps.add((us - last) / 1000);
    final wall = frameDt(paced ? _pace.stepSeconds : stepUs / 1e6);
    // The exe's frame dt from the wall clock; the audio follows the game,
    // never the other way round.
    final audible = s.audioTime;
    final dt = wall;
    final until = widget.until;
    if (s.finished || (until != null && s.runtime.time >= until)) {
      _reportStop(s, until);
      return;
    }
    _busy = true;
    // The frame runs balanced, the time after it latency (no idle-time
    // collections; GcPacing).
    _gc.frameMicros = _pace.intervalUs * _pace.divisor;
    _gc.beginFrame();
    SchedulerBinding.instance.addPostFrameCallback((_) => _gc.endFrame());
    final prof = widget.debug.profiler;
    final tickStart = _clock.elapsedMicroseconds;
    prof?.beginFrame(t: s.runtime.time, dt: wall);
    // The raw wall gap since the last tick (dt is clamped at 0.1 s).
    if (last != null) prof?.set('gap', (us - last) / 1000);
    // The frame graph and the tracer serve the debug keys' panel alone.
    widget.debug.sampling = !widget.backdrop && s.developerKeys;
    final sample = widget.debug.beginFrame()..dt = wall;
    final gameDt = widget.debug.dt(dt);
    _readPads(s);
    // A debug pause skips the frame (nothing recorded); the picture stays.
    if (gameDt > 0 && _simError == null) {
      _sampleCursor();
      _scriptPlay?.step(gameDt);
      try {
        await s.step(gameDt);
        // A screen over the game's hidden UI that passes through states no
        // screen shows, such as the pages between two settings tabs, asks
        // for more of the game's frames a display frame (UiHurry).
        final hurry = UiHurry.wanted(s.view.shownUis);
        if (hurry != _hurried) {
          _hurried = hurry;
          _frameLog?.note(hurry ? 'ui hurry' : 'ui hurry end');
        }
        for (var k = 1; hurry && k < UiHurry.steps && mounted; k++) {
          await s.step(gameDt);
        }
        _uiKeyScript?.tick(s.runtime.time, _pressUiKey);
        if (!widget.backdrop) _playScript?.tick(s.runtime.time, _pressPlay);
      } catch (e) {
        if (!mounted) return;
        // The sim died: its error shows, the panel stays
        // live (restart from it).
        _simError = s.simError ?? '$e';
        _letGo();
        widget.log?.call('sim stopped: $_simError');
        _busy = false;
        if (mounted) _panelSet(() {});
        return;
      }
      // The view went away while the sim stepped (back to the launcher, a
      // restart): its session and trace are closed.
      if (!mounted) return;
      if (!widget.backdrop) {
        _holdPointer();
        for (final (x, y) in s.view.cursorSets) {
          _cursorSet(x, y);
        }
      }
    }
    _traceTick(s, prof, wall: wall, dt: dt, audible: audible);
    final camera = s.apply();
    _pointerOfScreens(s);
    if (!widget.backdrop) _watchPause(s);
    if (_scripts != null) PlayerScripts.shared!.frame(gameDt);
    if (_frameLog case final f?) {
      var shown = 0;
      for (final (_, u) in s.view.shownUis) {
        shown += u.version;
      }
      f.ui(
        s.view.frame,
        s.renderer?.doneFrame ?? -1,
        shown,
        s.renderer?.shown ?? -1,
      );
    }
    _autoTools(s, camera, gameDt, wall);
    final tickMs = (_clock.elapsedMicroseconds - tickStart) / 1000;
    // The tick's own work: its wall time less the wait for the sim's frame
    // (a paint that ran meanwhile counted itself).
    UiWork.add(tickMs - s.awaitedMs);
    prof?.add('tick.total', tickMs);
    final r = s.renderer;
    if (paced &&
        _pace.end(
          _clock.elapsedMicroseconds,
          // A paused frame, one off screen and one without a renderer or a
          // picture of its plan (a pause menu over the hidden scene) owe none.
          presented:
              s.presenting &&
              gameDt > 0 &&
              !_offScreen &&
              !(r?.noPictures ?? true),
          shown: r?.shown ?? 0,
          simMs: _simMs,
          uiMs: tickMs - s.awaitedMs + (r?.lastRecordMs ?? 0),
          buildMs: r?.lastBuildMs ?? 0,
          gpuMs: r?.lastGpuOwnMs ?? 0,
        )) {
      widget.log?.call(
        'frame pacing: every ${_pace.divisor}. display frame from '
        '${s.runtime.time.toStringAsFixed(2)} s',
      );
    }
    prof?.set('pace', _pace.divisor.toDouble());
    sample.tick = tickMs;
    // Open until the next tick: the paint's sections land in it too.
    widget.debug.endFrame(sample, raster: _raster, keepOpen: true);
    _traceLog(s);
    _busy = false;
    if (_scriptPlay?.ahead case final to?) unawaited(_scriptAhead(to));
    // A held frame (RenderDelay) is not presented: no repaint, so the
    // previous frame stays on screen as in the exe.
    if (!s.presenting) return;
    _camera = camera;
    if (s.developerKeys) _tool.watch(s, camera);
    if (mounted) setState(() {});
  }

  Timer? _watchdog;

  /// The session for the player scripts, or null without them.
  PlaySession? _scripts;
  _ScriptPlay? _scriptPlay;

  @override
  void dispose() {
    if (_scripts case final p?) PlayerScripts.shared!.closed(p);
    _scriptPlay?.dispose();
    if (!widget.backdrop) WindowModes.shared.watchGame(null);
    if (widget.bindings != null) {
      UiActiveInput.fight = UiBoundInputs.none;
      UiActiveInput.bound.value = UiBoundInputs.none;
    }
    _savePreviews.dispose();
    _pause.dispose();
    _reviewShots.close();
    _letGo();
    _osCursor.dispose();
    _watchdog?.cancel();
    _trace?.close(widget.session.runtime.log);
    if (widget.debug.profiler case final p?) closeProfiler(p);
    widget.debug.measureLag(false);
    SchedulerBinding.instance.removeTimingsCallback(_timings);
    widget.session.onPhases = null;
    widget.session.onTiming = null;
    widget.session
      ..onSwitchHold = null
      ..onSceneComing = null
      ..onSceneEnding = null;
    _gameFocus.dispose();
    if (!widget.backdrop) _windowChannel.setMethodCallHandler(null);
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
    if (widget.backdrop) {
      return ExcludeFocus(
        child: IgnorePointer(
          child: LayoutBuilder(
            builder: (context, c) {
              _size = c.biggest;
              _windowSize(_size);
              return _sceneLayer(s);
            },
          ),
        ),
      );
    }
    final scene = _sceneLayer(s);
    final game = _gameArea(s, scene);
    final session = widget.session;
    return Focus(
      // The developer keys also while a panel field has the keyboard.
      onKeyEvent: (_, e) => _debugKey(e, game: false)
          ? KeyEventResult.handled
          : KeyEventResult.ignored,
      child: Row(
        children: [
          Expanded(child: _playerStack(game)),
          if (_docked) _panelHandle(context),
          if (_docked) SizedBox(width: _panelWidth, child: _dock(session)),
        ],
      ),
    );
  }

  /// The panel's left edge dragged: its new width.
  void _dragPanel(BuildContext context, DragUpdateDetails d) => setState(() {
    final most = MediaQuery.sizeOf(context).width - 240;
    _panelWidth = (_panelWidth - d.delta.dx)
        .clamp(260.0, most < 260 ? 260.0 : most)
        .toDouble();
  });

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
