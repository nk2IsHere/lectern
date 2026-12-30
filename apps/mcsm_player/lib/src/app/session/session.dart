import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui show Image;
import 'dart:ui' show Canvas, Rect;

import 'package:flutter/widgets.dart' show ValueNotifier, WidgetsBinding;
import 'package:mcsm_audio_out/mcsm_audio_out.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart' show FrameLooks, RenderPrefs;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:mcsm_ui/mcsm_ui.dart'
    show
        ModScreens,
        UiAssets,
        UiKit,
        UiPlatformPointer,
        UiScreens,
        UiSkin,
        decodeTextureImage,
        uiPadGlyphTextures;
import 'package:prismarine_debug/prismarine_debug.dart' show UiWork;
import 'package:prismarine_jobs/prismarine_jobs.dart' show returnFreeMemory;
import 'package:prismarine_kept/prismarine_kept.dart';
import 'package:prismarine_scene/prismarine_scene.dart'
    show ScreenCopy, gpuBackend, gpuFeatures;
import 'package:vector_math/vector_math.dart' show Vector3;

import '../../binding/camera.dart';
import '../../binding/overlay_view.dart';
import '../../sim/isolate_sim.dart';
import '../../sim/sim_client.dart';
import '../../sim/sim_host.dart';
import '../debug/fast_forward.dart';
import '../developer_options.dart';
import '../launch/args.dart';
import '../menu/menu_look.dart' show MenuLook;
import '../mods/mods_mark.dart';
import '../mods/player_programs.dart';
import '../mods/session_mod_errors.dart';
import 'build_isolate.dart';
import 'device_check.dart';
import 'plan_maker.dart';
import 'plan_trace.dart';
import 'player_mod_screens.dart';
import 'render_host.dart';
import 'scene_host.dart';
import 'scene_hosts.dart';
import 'switch_clock.dart';

part 'session_apply.dart';
part 'session_hosts.dart';
part 'session_step.dart';

/// A loaded slice, the game simulation running S1's Lua on it ([sim]), the
/// player's view of the game ([view]). Both modes step it.
class Session {
  Session._(this.sim, this.view, this._args, this._log)
    : runtime = view.runtime,
      diagnostics = _args.diagnostics;
  final PlayerArgs _args;
  final void Function(String) _log;

  /// Whether the slice is an episode's (a host per 3D scene).
  bool get episode => view.slice.isEpisode;

  /// The 3D scenes' hosts: the current one is rendered.
  late final hosts = SceneHosts<SceneHost>(
    load: _loadHost,
    dispose: (h) => h.dispose(),
  );

  /// Whether [sceneFile] is a 3D scene the player hosts.
  bool _is3d(String sceneFile) => isHosted3d(view.slice, sceneFile);

  /// The 3D scene to show: the first one the exe draws (a single-scene
  /// slice always shows its main scene).
  String? _target() => firstDrawn3dScene(view.slice, [
    for (final s in view.active)
      (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
  ]);

  /// Whether [scene] is a UI scene with its own assets.
  bool _isUi(String scene) => view.slice.sceneList.any(
    (s) =>
        s.kind == 'ui' &&
        s.fscene != null &&
        s.name.toLowerCase() == scene.toLowerCase(),
  );

  /// After a game tick: preloads the scenes the game asked for, shows the
  /// current one (loading it now when no preload covered it: the game's
  /// own black-out hides the wait), and drops the hosts of closed scenes.
  Future<void> syncHosts() async {
    // The scenes open now first: a predicted scene opened this frame is
    // kept before this frame's predictions (the next recap scene's preload
    // comes with the current one's open) could replace it.
    if (renderer case final s? when _args.prewarm) {
      s.dropAhead({
        for (final sc in view.active)
          if (_is3d(sc.name)) sc.name.toLowerCase(),
      });
    }
    for (final r in view.preloadRequests) {
      if (!_is3d(r)) continue;
      final f = hosts.preload(r);
      // A capture builds it in the frame that asked: its load is no longer
      // all synchronous (workers, paced turns), and its event log lines
      // would land a few frames later, as the capture loop ran on.
      if (_args.capture != null) await f;
      // Its draws made ready before its open (real time), held while the
      // scene shown from this frame (which asked) is open.
      if (_args.prewarm) renderer?.predict(r, source: _target());
      _sceneComing(r);
    }
    view.preloadRequests.clear();
    // Scenes the game is about to open (GameView.upcoming: scene, source,
    // how): their draws ahead in real time, and their hosts as the
    // renderer takes them (RenderHost.onPredicted).
    final up = view.upcoming;
    for (var i = 0; i + 2 < up.length; i += 3) {
      if (_args.capture != null || !_args.prewarm || !_is3d(up[i])) continue;
      final script = up[i + 2] == 'script';
      if (script) _sceneComing(up[i]);
      renderer?.predict(
        up[i],
        rank: script ? 4 : 1,
        source: up[i + 1],
        shown: script,
      );
    }
    up.clear();
    // The game time at which the game needs a scene, from its ScenePreload
    // (GameView.scheduled). A held or waiting prediction takes the time, and
    // a scene not added yet is predicted once its time is near.
    for (final (:scene, :at) in view.scheduled) {
      if (_args.capture != null || !_args.prewarm) continue;
      final name = view.slice.sceneEntry(scene)?.name ?? scene;
      if (_is3d(name)) renderer?.schedule(name, at, source: _target());
    }
    view.scheduled.clear();
    final target = _target();
    final shown = hosts.current;
    final sw = Stopwatch()..start();
    final h = await hosts.show(
      target,
      open: {
        for (final s in view.active)
          if (_is3d(s.name)) s.name.toLowerCase(),
      },
    );
    // A switch waits for the host's load when no preload finished it.
    if (!identical(h, shown)) {
      onTiming?.call('load.host', sw.elapsedMicroseconds / 1000);
    }
    if (episode && h != null && !identical(h, shown)) {
      runtime.log.add(runtime.time, 'host', {'scene': h.sceneFile});
    }
    hosts.retain({
      for (final s in view.active)
        if (_is3d(s.name)) s.name,
      // The predicted scene's host, loaded with its draws, stays for its
      // open however many scenes show before it.
      ...?renderer?.heldScenes,
    });
    // A 3D scene added and not shown (the next location, added in the
    // background): S2's renderer makes it ready over the frames before
    // its switch, as the exe loads it then.
    if (renderer case final s? when _args.prewarm) {
      for (final sc in view.active) {
        if (!_is3d(sc.name) || sc.name.toLowerCase() == target?.toLowerCase()) {
          continue;
        }
        s.ahead(sc.name);
        _sceneComing(sc.name);
      }
    }
  }

  /// Whether the UI scenes draw from their own assets (the slice has UI
  /// .fscene files): else the overlay paints the game's texts itself.
  late final bool uiAssets = view.slice.sceneList.any(
    (s) => s.kind == 'ui' && s.fscene != null,
  );

  final _uiNoted = <String>{};

  /// The S2 theme kit that the UI's screens draw with, from the game
  /// folder's S2 season in both seasons. Empty until it loaded, or without
  /// that season.
  final uiKit = ValueNotifier(UiKit.empty());

  /// Whether the slice's renderer blends the UI scenes in linear light
  /// ([GameSeason.linearUiBlend]), for the UI layer's black fills.
  late final bool linearUiBlend = GameSeason.byName(
    sliceSeasonName(view.slice.root),
  ).linearUiBlend;

  /// Completes when [uiKit] holds the loaded kit, at once without one.
  Future<void> get uiKitLoaded => _uiKitLoad ?? Future.value();
  Future<void>? _uiKitLoad;

  /// Set by [close]: a session can close twice (a crashed sim's own close,
  /// then the host's), and the kit's load can finish after it.
  bool _closed = false;

  // alloc-cold: once per session.
  void _loadUiKit() {
    final kit = MenuLook.kit.id;
    final dir = seasonOverlayOf(view.slice.root, kit);
    if (dir == null) return;
    // The images in the other seasons' texts, such as a notification's
    // mouse button in S1's, are their own.
    final others = [
      for (final s in gameDeclarations().seasons)
        if (s.id != kit) ?seasonOverlayOf(view.slice.root, s.id),
    ];
    _uiKitLoad =
        UiAssets.load(
          dir,
          // The UI mod holds the pads' glyphs that S2 lacks.
          fallbacks: [...SliceOverlays.of(dir).mods, ...others],
          textures: [
            ...UiSkin.textures,
            ...uiPadGlyphTextures,
            ...UiScreens.textures,
          ],
        ).then((a) {
          if (!_closed) uiKit.value = UiKit(a);
        });
  }

  /// The screens of the player's mods, none until they are read.
  final modScreens = ValueNotifier(ModScreens());

  /// The errors of the player's mods in this session.
  late final modErrors = SessionModErrors(view.slice.root);

  /// Completes when [modScreens] holds the screens.
  Future<void> modScreensLoaded = Future.value();

  // alloc-cold: once per session.
  Future<void> _loadModScreens() async {
    final m = await loadPlayerModScreens(
      view.slice.root,
      errors: modErrors,
      log: _log,
    );
    if (!_closed) modScreens.value = m;
  }

  /// The game simulation (S1's own Lua on the slice): in this isolate or
  /// its own.
  final SimClient sim;

  /// Whether the sim isolate works on a request (never for an inline sim).
  bool get simBusy => switch (sim) {
    final IsolateSim s => s.busy,
    _ => false,
  };

  /// Called when the sim isolate answered the last request in flight.
  set onSimIdle(void Function()? f) {
    if (sim case final IsolateSim s) s.onIdle = f;
  }

  /// The player's view of the game, current as of the last step.
  final GameView view;

  /// The struggle/QTE autopilot in normal play (the panel's toggle; the sim
  /// runs it).
  bool get autopilotLive => _autopilot;
  set autopilotLive(bool on) {
    _autopilot = on;
    sim.post(FlagOp('autopilot', on));
  }

  bool _autopilot = false;

  /// God mode (no combat damage, struggles mashed). The game's own value
  /// comes back in the frame snapshots, so a switch reading only the view
  /// showed the old value until the op had gone through the sim (two frames
  /// with the pipelined isolate) — and for good while paused, where the op
  /// waits for the next frame: the switch seemed not to take. The asked
  /// value is shown until the game's echoes it, or a few frames have passed
  /// without (a replaying route keeps its own).
  set godMode(bool on) {
    _godAsked = (on, view.frame);
    sim.post(FlagOp('godMode', on));
  }

  bool get godMode {
    if (_godAsked case (final on, final frame)) {
      if (view.godMode != on && view.frame <= frame + 3) return on;
      _godAsked = null;
    }
    return view.godMode;
  }

  (bool, int)? _godAsked;

  /// The prefs' Render Quality and its level (the sim's echo); setting a
  /// value writes the prefs, saves them and applies the level.
  ({int pref, int level}) get renderQuality =>
      (pref: view.renderQualityPref, level: view.renderQuality);
  set renderQualityPref(int value) => sim.post(RenderQualityOp(value));

  /// The player's own render options of the run, its brightness among
  /// them.
  Map<String, String> get renderPrefs => _args.renderPrefs;

  /// The main menu started the run.
  bool get menuRun => _args.menu;

  /// The player's store of game saves (`--saves`), null for none.
  String? get saves => _args.saves;

  /// True when the session keeps its record for diagnosis
  /// ([PlayerArgs.diagnostics]), as the run's options were at its open. The
  /// sim decided its route recording at the same moment.
  final bool diagnostics;

  /// Whether the debug keys act (F1, F3, F5, F6, F7, F12, P, [ and the
  /// speed keys): in a run the main menu started, while the player's
  /// developer option is on; always in a developer's run.
  bool get developerKeys => _args.developerOptions;

  /// A graphics option's value for the F1 panel ("Render - …"): the run's
  /// own choice, else the player's in the game's prefs; null: its default.
  int? graphicsPref(String key) {
    if (_args.renderPrefs[key] case final v?) return int.tryParse(v);
    final prefs = view.runtime.props.byStoreKey('prefs.prop');
    return switch (prefs?.own(symbolOfLua(key))?.value) {
      final num v => v.toInt(),
      // The prefs' render settings are enums (EnumHBAOPreset, …).
      {'mVal': final num v} => v.toInt(),
      _ => null,
    };
  }

  /// The game's own Windowed pref, null before the prefs are read.
  bool? get windowedPref => switch (view.runtime.props
      .byStoreKey('prefs.prop')
      ?.get(_windowedKey)
      ?.value) {
    final bool b => b,
    _ => null,
  };
  static final _windowedKey = symbolOfLua('Windowed');

  /// Sets a graphics option from the F1 panel: into the game's prefs, saved
  /// as S2's Options menu saves its toggles (a replaying route keeps its
  /// own prefs and drops it), and as the run's own choice, so the renderer
  /// takes it from the next frame either way. Null returns the option to
  /// its default. [onRenderPrefs] hears the run's choices.
  void setGraphicsPref(String key, int? value) {
    sim.post(PrefOp(key, value));
    setRenderPref(key, value?.toString());
  }

  /// Sets the player's render option [key] to [value], or removes it for
  /// null, as the run's own choice. The renderer takes it from the next
  /// frame and [onRenderPrefs] receives the run's choices.
  void setRenderPref(String key, String? value) {
    final p = {..._args.renderPrefs};
    if (value == null) {
      p.remove(key);
    } else {
      p[key] = value;
    }
    _args.renderPrefs = p;
    renderer?.setPrefs(_drawnPrefs);
    if (key == developerKey) sim.post(FlagOp('debugMenu', developerKeys));
    onRenderPrefs?.call(p);
  }

  /// Draws with [prefs] in the place of the person's own render options in
  /// this session. The value null is an option's default.
  void overridePrefs(Map<String, String?> prefs) {
    _overrides = prefs;
    renderer?.setPrefs(_drawnPrefs);
  }

  /// Makes every builder of frames take the options again, for a look whose
  /// files changed.
  void refreshLook() {
    _looks++;
    renderer?.setPrefs(_drawnPrefs);
  }

  int _looks = 0;

  /// Whether the frames hold display values, as in scenes with baked light.
  bool get displayValues => renderer?.displayValues ?? false;

  Map<String, String?> _overrides = const {};

  Map<String, String> get _drawnPrefs {
    if (_overrides.isEmpty && _looks == 0) return _args.renderPrefs;
    final p = {..._args.renderPrefs};
    if (_looks > 0) p[FrameLooks.valuesKey] = '$_looks';
    for (final MapEntry(:key, :value) in _overrides.entries) {
      value == null ? p.remove(key) : p[key] = value;
    }
    return p;
  }

  /// The run's own render settings changed (the launcher keeps them).
  void Function(Map<String, String> prefs)? onRenderPrefs;

  /// The game's phases of the last tick (ms), for the frame graph.
  void Function(List<(String, double)> phases)? onPhases;

  /// Host step timings (ms) for the frame graph: bridge, particles,
  /// binding, look.
  void Function(String section, double ms)? onTiming;

  /// A scene switch's hold, after the new scene's warm-up and the scenes
  /// added while the game holds its frames unrendered, before its first
  /// picture is asked for. The screen holds the last picture. The VM's old
  /// space may be compacted here (GcPacing.switchHold).
  void Function()? onSwitchHold;

  /// A switch's hold whose [onSwitchHold] waits for the hold's first shown
  /// frame.
  bool _holdDue = false;

  /// The cut chore that ends the shown scene ends within
  /// [sceneEndLeadSeconds] of game time (GameView.sceneEndsIn), once per
  /// cut, with the seconds left. `GcPacing.premark` starts the old space's
  /// mark here, so the switch's compaction finds it done.
  void Function(double left)? onSceneEnding;

  /// The time before the end of a scene's last cut at which its switch's
  /// mark starts. A held mark keeps the VM from collecting the old space,
  /// so it starts late.
  static const sceneEndLeadSeconds = 1.0;
  bool _endAsked = false;

  void _watchSceneEnd() {
    final left = view.sceneEndsIn;
    if (left < 0) {
      _endAsked = false;
    } else if (!_endAsked && left <= sceneEndLeadSeconds) {
      _endAsked = true;
      onSceneEnding?.call(left);
    }
  }

  /// A 3D scene is coming, once each until the next switch: the game
  /// preloads it, its scripts are about to open it, or it was added in the
  /// background; its switch's hold follows (GcPacing.premark starts the
  /// old space's mark here, so the hold's compaction only slides).
  void Function()? onSceneComing;
  final _coming = <String>{};
  void _sceneComing(String scene) {
    if (_is3d(scene) && _coming.add(scene.toLowerCase())) {
      onSceneComing?.call();
    }
  }

  /// Fast-forwards the game's logic to [target] along [route] or the
  /// script; the audio bridge and particles resume
  /// from the state it reaches.
  Future<FastForwardResult> fastForward(
    FastForwardTarget target, {
    void Function(double time)? onProgress,
  }) async {
    await _drain();
    final r = await sim.fastForward(target, onProgress: onProgress);
    // The view catches up with the state it reached.
    await view.applyArrived(await sim.snapshot());
    return r;
  }

  /// The real-time audio output (the sim's bridge plays into it).
  AudioOutput? output;

  /// Whether the last applied frame is presented: RenderDelay (the light
  /// composer's after a camera switch, CameraLens's, …) holds frames
  /// unrendered (the exe draws nothing, so the previous frame stays on
  /// screen).
  bool presenting = true;

  double _dt = 1 / 60;

  /// [route] (a recording) or [script] (an input script file) replace
  /// `--route`/`--input` (a restart along a chosen route); [noRoute]: none.
  /// [start] replaces `--start` (the panel's Continue: `kind`, `save`).
  static Future<Session> open(
    PlayerArgs a, {
    required void Function(String) log,
    InputReplay? route,
    String? script,
    bool noRoute = false,
    Map<String, Object?>? start,
    String? startAt,
    bool goesOn = false,
  }) async {
    await ScreenCopy.load();
    // The backend Flutter GPU renders on (prismarine's engine says: metal,
    // vulkan or gles), in the log once. The renderer needs Metal or Vulkan
    // (its passes bind several targets, storage and compute): a GLES device
    // can't play (the renderer merge's design, "The GLES-only machines").
    log(
      'renderer: ${gpuBackend ?? "unknown (not prismarine's engine)"}, '
      'engine features $gpuFeatures',
    );
    // Flutter's own engine can't parse our programs' bundles: it stops the
    // process in ParseShaderBundle, so it is refused here first.
    if (gpuBackend == null) {
      throw StateError(
        "the game needs prismarine's engine; this build runs on Flutter's "
        'own (build with prismarine build, a debug build after prismarine '
        'engine build --mode=debug)',
      );
    }
    if (gpuBackend == 'gles') {
      throw StateError(
        'this device renders only with OpenGL ES: the game needs Metal or '
        'Vulkan',
      );
    }
    if (storageFormatProblem() case final problem?) throw StateError(problem);
    final chosen = (
      route: route,
      script: script,
      noRoute: noRoute,
      start: start,
      // A `t:` fast-forward that follows starts from a snapshot when one
      // fits.
      restoreAt: startAt == null ? null : FastForwardTarget.parse(startAt).time,
      goesOn: goesOn,
    );
    // The game simulation: on its own isolate (real time; its tick overlaps
    // the paint) or in this one (capture, --sim=inline).
    String? crashed;
    if (a.modsRoot != null) {
      // The player's own work takes part with its last change.
      await PlayerPrograms.shared?.sync();
      ModsMark.set(a.slice);
    }
    final SimClient sim = a.sim == 'isolate'
        ? await IsolateSim.spawn(
            a,
            log: log,
            start: chosen,
            onError: (m) => crashed = m,
          )
        : InlineSim(SimHost.open(a, log: log, start: chosen));
    // The view reads the sim's frame store. With the plans built on the
    // build isolate, it keeps only what this isolate reads.
    final remoteBuild = !sim.inline && a.planBuild == 'isolate';
    final view = GameView(
      SliceIndex(a.slice),
      log: sim.sharedLog,
      store: simStoreOn ? SimStoreReader() : null,
      plans: !remoteBuild,
    )..onInput = sim.post;
    if (sim case InlineSim(:final host)) view.liveText = host.liveText;
    // The renderer draws the frame with the builder the slice's data asks
    // for ([PlanKind]). Its plans are built on the build isolate, whose
    // replica hears every snapshot from the first.
    final kind = PlanKind.of(a.slice);
    final index = kind.shadersOf(a.slice);
    if (index == null) {
      throw StateError(
        '${a.slice} has no ${kind.missing}: the renderer cannot draw it',
      );
    }
    BuildIsolate? planBuild;
    if (remoteBuild) {
      final b = planBuild = await BuildIsolate.spawn(
        a.slice,
        log: log,
        post: sim.post,
        prefs: RenderPrefs.fromPrefs(a.renderPrefs),
        kind: kind,
      );
      view
        ..onApply = b.forward
        ..onApplyDraw = b.forwardDraw
        ..onInput = (op) => op is ReleaseOp ? b.release(op) : sim.post(op);
    }
    await view.applyArrived(await sim.snapshot());
    final s = Session._(sim, view, a, log)
      ..pipelined = !sim.inline && a.capture == null
      .._crashed = (() => crashed)
      .._loadUiKit();
    s.modScreensLoaded = s._loadModScreens();
    // Before any host loads, as the hosts draw nothing.
    s.renderer =
        (await RenderHost.open(
            view,
            a.slice,
            kind,
            index,
            log: log,
            remote: planBuild,
            prefs: RenderPrefs.fromPrefs(a.renderPrefs),
          ))
          // A predicted scene's host loads as its draws are made ready.
          ..onPredicted = (scene) {
            if (s._is3d(scene)) s.hosts.preload(scene).ignore();
          }
          ..onTiming = ((k, ms) => s.onTiming?.call(k, ms))
          ..onPainted = ((seq) => s.switches.painted(seq, s.runtime.time));
    log(
      'renderer: plans ${planBuild == null ? 'on this isolate' : 'on the build isolate'}',
    );
    // A single-scene slice's host is built now, before the first tick, as
    // the scene always was; an episode's hosts follow the game's scenes.
    if (!s.episode) await s.syncHosts();
    s.debugCamera = switch (a.camera) {
      null => null,
      final c => ViewCamera(
        // The Telltale frame mirrored into the .fscene frame (z → −z).
        position: Vector3(c.eye[0], c.eye[1], -c.eye[2]),
        target: Vector3(c.target[0], c.target[1], -c.target[2]),
        up: Vector3(0, 1, 0),
        fovRadiansY: c.fovDegrees * math.pi / 180,
        near: cameraNear,
        far: cameraFar,
      ),
    };
    s._autopilot = a.autopilot;
    if (a.audio && a.capture == null) {
      final runtime = view.runtime;
      void warn(String m) {
        runtime.log.add(runtime.time, 'warning', {'what': m});
        log('warning at ${runtime.time.toStringAsFixed(2)} s: $m');
      }

      try {
        s.output = await AudioOutput.start(
          a.slice,
          extraBanks: GameExtensions.audioBanksOf(a.slice),
          log: warn,
          // The render isolate's trace with the profile (FrameProfiler).
          trace: a.profile == null ? null : '${a.profile}/audio.jsonl',
          cached: a.preload,
          muted: a.audioMuted,
          native: a.mixer == 'native',
          owner: 'the session of ${a.slice.split(RegExp(r'[/\\]')).last}',
          note: log,
        );
      } catch (e) {
        // No sound device at all (a VM, a container, a headless box): the
        // game plays on, silent, instead of stopping at its first frame.
        warn('no audio output ($e); playing without sound');
      }
    }
    // Across isolates the bridge sends to the render isolate itself.
    sim.startAudio(sim.inline ? s.output : s.output?.remote);
    return s;
  }

  final Runtime runtime;

  /// The renderer (either season's plans).
  RenderHost? renderer;

  /// Each cut's and scene switch's hold to its first picture (real time).
  late final switches = SwitchClock(_log);

  /// The 3D scene shown at the last apply (a switch's request).
  String? _shownScene;

  /// A game session runs until `--until`, the window closes, or the game
  /// opens a scene the slice lacks (its end).
  bool get finished => view.sliceEnded != null;

  /// `--camera`'s debug view, rendered instead of the runtime's camera.
  ViewCamera? debugCamera;

  /// Real time across isolates: the sim computes the next frame while this
  /// one is drawn.
  bool pipelined = false;

  /// The frame requested ahead (pipelined) and the time it was asked for on
  /// the frame log's clock.
  Future<SimFrame>? _next;
  int _nextAskedAt = 0;

  /// The isolate step in flight (it ends when its frame is applied):
  /// a fast-forward or close started meanwhile (a panel click while the UI
  /// waits for the sim) waits for it.
  Future<void>? _stepping;

  String? Function() _crashed = () => null;

  /// The sim isolate's crash, if it died (the panel stays live).
  String? get simError => _crashed();

  /// A frame that switched the shown scene was drawn with its new host but
  /// without the game's sounds: they start (`present`) at the next step.
  bool _presentDue = false;

  /// The last step's wall time awaiting the sim's frame (ms; 0 inline).
  double awaitedMs = 0;

  /// One runtime frame, then the audio bridge (and, in capture, the audio up
  /// to the new runtime time).
  Future<void> step(double dt) async {
    awaitedMs = 0;
    if (!sim.inline) {
      final done = Completer<void>();
      _stepping = done.future;
      try {
        return await _stepIsolate(dt);
      } finally {
        _stepping = null;
        done.complete();
      }
    }
    final pending = sim.tick(dt);
    final core = pending is FrameSnapshot ? pending : await pending;
    // A replayed route steps its own recorded dt.
    if (sim case InlineSim(:final host)) dt = host.lastDt;
    _dt = dt;
    view.apply(core);
    onPhases?.call(core.phases);
    _timings(core.timings);
    // The game's scene changes reach the hosts before anything draws.
    if (episode) await syncHosts();
    final pendingAfter = sim.after(trace: traceDraw);
    final after = pendingAfter is AfterFrame
        ? pendingAfter
        : await pendingAfter;
    _timings(after.timings);
    trace = after.trace;
  }

  /// The run trace's game fields of the last step (real time).
  Map<String, Object?>? trace;

  /// What the player draws: the shown host's scene, and the other 3D
  /// scenes (drawn over it or preloaded) and the active UI scenes, whose
  /// cameras and texts the renderer reads from the draw answers.
  DrawRequest get drawRequest {
    // The same request while what it is made of holds (perf: a set, its
    // lower-cased names and a request per frame, copied to the sim): the
    // names gathered in kept scratch and compared with the last ones.
    final shown = hosts.current?.sceneFile;
    final shownKey = shown == null ? null : lowerName(shown);
    final names = _requestNames..clear();
    final active = view.active;
    for (var i = 0; i < active.length; i++) {
      final sc = active[i];
      if ((uiAssets && _isUi(sc.name)) || (!sc.hidden && _is3d(sc.name))) {
        names.add(lowerName(sc.name));
      }
    }
    hosts.keys.forEach(names.add);
    final texts = view.liveText == null;
    // A frame asked for ahead shows the host its own scene list picks.
    final predictShown = pipelined && episode;
    final had = _request;
    if (had != null &&
        had.shown == shown &&
        had.texts == texts &&
        had.predictShown == predictShown &&
        _sameNames(names, _requestMade)) {
      return had;
    }
    _requestMade
      ..clear()
      ..addAll(names);
    return _request = DrawRequest(
      shown,
      {...names}..remove(shownKey),
      texts: texts,
      predictShown: predictShown,
      overlay: !uiAssets,
    );
  }

  DrawRequest? _request;
  final _requestNames = KeptList<String>(), _requestMade = KeptList<String>();

  static bool _sameNames(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Whether each step reads the run trace's game fields (real time).
  bool traceDraw = false;

  /// Seconds the real-time runtime should be at: the audible time when audio
  /// plays, else null (wall clock).
  double? get audioTime => output?.clock.now();

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await _drain();
    } catch (_) {
      // A dead sim: nothing to drain.
    }
    // The renderer and the build isolate read the sim's pose blocks in
    // place, so they end before the sim frees them.
    await renderer?.close();
    view.store?.close();
    await sim.close();
    uiKit.dispose();
    modScreens.value.dispose();
    modScreens.dispose();
    await output?.dispose();
    if (_args.modsRoot != null) ModsMark.sessionEnded();
    // The C heap's pages that the session's threads freed, off the UI thread.
    unawaited(Isolate.run(returnFreeMemory));
  }

  /// Draws the UI overlay over the scene in [rect]: with a game session its
  /// overlay model (texts, timer, fade, cursor); else `ui_overlay`'s fade.
  void drawOverlay(Canvas canvas, Rect rect) {
    // S2's renderer draws the game's cursor in its frame, as the exe does;
    // S1's leaves it to this overlay.
    final drawn =
        showCursor &&
        !view.cursorHidden &&
        !view.scenesReplaced &&
        (renderer?.drawsCursor != true || view.cursorLook == null);
    // With the UI's assets the cursor is S1's own texture; the placeholder
    // ring otherwise.
    final look = uiAssets ? view.cursorLook : null;
    paintOverlay(
      canvas,
      rect,
      view.overlayModel,
      cursor: drawn && look == null ? view.cursor : null,
      meshes: uiAssets,
      texts: !uiAssets,
    );
    if (drawn && look != null) {
      if (_cursorImage(look.texture) case final image?) {
        paintCursor(
          canvas,
          rect,
          view.cursor,
          look,
          image,
          WidgetsBinding
              .instance
              .platformDispatcher
              .views
              .first
              .devicePixelRatio,
        );
      }
    }
  }

  /// Reads the texture of the cursor the frame shows, for a capture that
  /// draws its frame at once.
  Future<void> cursorRead() async {
    if (view.cursorLook case final look?) await _cursorLoad(look.texture);
  }

  /// Draws the game's cursor over the UI's screens in [rect], while the UI
  /// mod draws scenes in the renderer's place, as the exe draws its cursor
  /// after every scene. A [capture] draws it as the renderer would, which
  /// draws it in a capture too. A screen that shows the platform's pointer
  /// ([UiPlatformPointer]) draws no game cursor.
  void drawCursorOverUi(Canvas canvas, Rect rect, {bool capture = false}) {
    final look = view.cursorLook;
    if (!(showCursor || capture) ||
        view.cursorHidden ||
        !view.scenesReplaced ||
        look == null ||
        UiPlatformPointer.shown(view.shownUis)) {
      return;
    }
    if (_cursorImage(look.texture) case final image?) {
      paintCursor(
        canvas,
        rect,
        uiCursor ?? view.cursor,
        look,
        image,
        // A capture's canvas is the frame's pixels, which the renderer's
        // cursor sizes itself by.
        capture
            ? 1
            : WidgetsBinding
                  .instance
                  .platformDispatcher
                  .views
                  .first
                  .devicePixelRatio,
      );
    }
  }

  /// The cursor textures by stem, decoded from the slice's PNGs on first
  /// use (null: missing).
  final _cursorImages = <String, ui.Image?>{};
  final _cursorLoading = <String, Future<void>>{};

  /// Draw the session cursor (real time; the OS pointer is hidden).
  bool showCursor = false;

  /// The cursor that the player draws where a screen's pointer map gave
  /// the game another one (`UiPointerMaps`), null while both are the same.
  ({double x, double y})? uiCursor;

  /// Presents the frame applied last (the renderer draws it from the
  /// replica) and returns the camera it is drawn with (null before any
  /// camera is active).
  ViewCamera? apply() {
    final rt = runtime;
    final host = hosts.current;
    if (host == null) {
      presenting = false;
      return null;
    }
    final sw = Stopwatch()..start();
    _watchSceneEnd();
    // The renderer draws from the replica and the host's nodes are never
    // rendered, so they are not posed (the retained-passes design, phase
    // 6: every agent's joints written each frame for nothing, and its
    // run-time agents' nodes loaded).
    _draw();
    // The game scene's camera (a chore's Active Camera, else the Lua layer
    // top) with its FOV × FOV scale, which CameraLens.lua keeps current:
    // the drawn camera's facts for the review and the recorder.
    final camView = view.shownCamera;
    final camera =
        debugCamera ?? (camView == null ? null : worldCamera(view, camView));
    // The game's own render skip (RenderDelay, a popped "Chore" camera
    // layer) keeps the previous frame; a host
    // is shown only once applied.
    final shown = view.rendered && (!episode || host.applied);
    host.applied = true;
    // A RenderDelay hold starts (the light composer's RenderDelay(4) after a
    // camera switch is CameraCutDetector.lua's, run by the game).
    if (!view.rendered && presenting) {
      rt.log.add(rt.time, 'held', const {});
      _switchAsked('cut', host.sceneFile);
    }
    if (!identical(host.sceneFile, _shownScene)) {
      if (_shownScene != null) _switchAsked('scene', host.sceneFile);
      _shownScene = host.sceneFile;
    }
    switches.tick();
    // A switch's compaction runs before its first shown frame is asked for.
    // A scene the game adds while it holds its frames (Beacon Town after the
    // treasure room's switch) then takes the old space's free pages before
    // the compaction gives the rest back.
    if (_holdDue && shown) {
      _holdDue = false;
      onSwitchHold?.call();
    }
    // S2's frame draws its UI scenes alone when the scene is hidden. A
    // capture of S1's draws only the frames of the second before each shot
    // (its plans carry nothing from frame to frame; the shot builds the
    // frame: RenderHost.finish), so a shot a RenderDelay holds shows the
    // frame drawn last, as the exe's.
    if (renderer case final s?
        when shown &&
            (s.everyFrame || _args.capture == null || _shotSoon(rt.time))) {
      s.frame(_dt);
    }
    onTiming?.call('look', sw.elapsedMicroseconds / 1000);
    sw.reset();
    view.visibilityChanged.clear();
    presenting = shown;
    // A step that asked for no plan ends the hold here.
    renderer?.releaseRecords();
    return camera;
  }

  /// A cut or a scene switch asked for now ([SwitchClock]); [fromUs]: its
  /// step's start on the clock.
  void _switchAsked(String kind, String scene, {int? fromUs}) {
    if (renderer case final r?) {
      switches.request(
        kind,
        scene,
        runtime.time,
        asked: r.asked,
        tally: r.runner.assets.tally,
        fromUs: fromUs,
      );
    }
  }

  /// Whether a capture's shot is due within a second of [t].
  bool _shotSoon(double t) => _args.at.any((at) => at >= t && at - t < 1);
}
