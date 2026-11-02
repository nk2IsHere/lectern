import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui show Image, instantiateImageCodec;
import 'dart:ui' show Canvas, Rect, Size;

import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:flutter_scene/scene.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as fsgpu;
import 'package:mcsm_audio_out/mcsm_audio_out.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart' show FinalAntiAliasing;
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart';
import 'package:vector_math/vector_math.dart' show Vector3;

import '../../binding/camera.dart';
import '../../binding/overlay_view.dart';
import '../../binding/particles.dart';
import '../../binding/scene_binding.dart';
import '../../binding/world_text.dart';
import '../../sim/isolate_sim.dart';
import '../../sim/sim_client.dart';
import '../../sim/sim_host.dart';
import '../debug/fast_forward.dart';
import '../debug/profiler.dart' show UiWork;
import '../launch/args.dart';
import 'scene_host.dart';
import 'scene_hosts.dart';

/// A loaded slice, the game simulation running S1's Lua on it ([sim]), the
/// player's view of the game ([view], perf plan C2) and the binding between
/// them. Both modes step it.
class Session {
  Session._(this.sim, this.view, this._args, this._blank, this._log)
    : runtime = view.runtime;
  final PlayerArgs _args;
  final void Function(String) _log;

  /// Drawn while no 3D scene is shown (nothing: there is no camera).
  final Scene _blank;

  /// Whether the slice is an episode's (a host per 3D scene).
  bool get episode => view.slice.isEpisode;

  /// The 3D scenes' hosts (episode M0 R4): the current one is rendered.
  late final hosts = SceneHosts<SceneHost>(
    load: _loadHost,
    dispose: (h) => h.dispose(),
  );

  Future<SceneHost> _loadHost(String sceneFile) async {
    final h = await SceneHost.load(
      view,
      _args,
      sceneFile,
      episode: episode,
      log: _log,
    );
    h.look?.onLap = (name, ms) => onTiming?.call(name, ms);
    h.look?.shadows?.onLap = (name, ms) => onTiming?.call(name, ms);
    if (_screen case (final w, final hh)) {
      h.look?.setScreen(w * h.renderScale, hh * h.renderScale);
    }
    return h;
  }

  /// Whether [sceneFile] is a 3D scene the player hosts.
  bool _is3d(String sceneFile) => isHosted3d(view.slice, sceneFile);

  /// The 3D scene to show: the first one the exe draws (a single-scene
  /// slice always shows its main scene).
  String? _target() => firstDrawn3dScene(view.slice, [
    for (final s in view.active)
      (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
  ]);

  /// The other 3D scenes drawn this frame (active, not hidden, besides the
  /// shown one; the exe draws every scene record: the Ep102 recap's
  /// `adv_previouslyOnMC102` over the Ep101 copy it added), as of the last
  /// [syncHosts].
  var _over3d = <SceneHost>[];

  /// After a game tick: preloads the scenes the game asked for, shows the
  /// current one (loading it now when no preload covered it: the game's
  /// own black-out hides the wait), and drops the hosts of closed scenes.
  Future<void> syncHosts() async {
    for (final r in view.preloadRequests) {
      if (!_is3d(r)) continue;
      final f = hosts.preload(r);
      // A capture builds it in the frame that asked: its load is no longer
      // all synchronous (workers, paced turns), and its event log lines
      // would land a few frames later, as the capture loop ran on.
      if (_args.capture != null) await f;
    }
    view.preloadRequests.clear();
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
    // Its pipelines build at the switch, under the game's black-out, not on
    // each item's first draw in play.
    if (h != null && _args.prewarm) await _prewarm(h);
    if (episode && h != null && !identical(h, shown)) {
      runtime.log.add(runtime.time, 'host', {'scene': h.sceneFile});
    }
    // The other drawn 3D scenes: SceneLoader preloaded them, else they
    // load now (the game's sounds wait for them: switchesShown).
    final over = <SceneHost>[];
    for (final s in view.active) {
      if (s.hidden || !_is3d(s.name)) continue;
      if (s.name.toLowerCase() == target?.toLowerCase()) continue;
      final o = await hosts.ensure(s.name);
      if (_args.prewarm) await _prewarm(o);
      over.add(o);
    }
    _over3d = over;
    hosts.retain({
      for (final s in view.active)
        if (_is3d(s.name)) s.name,
    });
    if (uiAssets) await _syncUi();
  }

  /// [h]'s warm-up frame (SceneHost.prewarm), once, timed as `load.prewarm`.
  Future<void> _prewarm(SceneHost h) async {
    if (h.warmed) return;
    final sw = Stopwatch()..start();
    final (w, hh) = _screen ?? (0.0, 0.0);
    await h.prewarm(width: w, height: hh);
    final ms = sw.elapsedMicroseconds / 1000;
    onTiming?.call('load.prewarm', ms);
    _log('prewarm ${h.sceneFile}: ${ms.toStringAsFixed(1)} ms');
  }

  /// Whether the UI scenes draw from their own assets (REPORT-ui-from-assets
  /// P1): `--ui=assets`, by default when the slice has UI .fscene files.
  late final bool uiAssets =
      _args.ui != 'overlay' &&
      view.slice.sceneList.any((s) => s.kind == 'ui' && s.fscene != null);

  /// The UI scenes' hosts (one per active UI scene with a .fscene), by
  /// lower-cased scene file; each draws over the 3D frame in the exe's
  /// scene order (layer, render priority, activation).
  final _ui = <String, SceneHost>{};
  final _uiLoading = <String, Future<SceneHost>>{};

  Future<void> _syncUi() async {
    final want = <String, String>{};
    for (final sc in view.active) {
      final info = view.slice.sceneList
          .where((x) => x.name.toLowerCase() == sc.name.toLowerCase())
          .firstOrNull;
      if (info == null || info.kind != 'ui' || info.fscene == null) continue;
      want[sc.name.toLowerCase()] = sc.name;
    }
    for (final MapEntry(:key, value: name) in want.entries) {
      if (_ui.containsKey(key)) continue;
      final h = _ui[key] = await (_uiLoading[key] ??= _loadHost(name));
      _uiLoading.remove(key);
      if (_args.prewarm) await _prewarm(h);
    }
    // UI hosts stay loaded: UI scenes come and go every struggle or popup
    // and are small; only active ones draw.
  }

  /// Loads and warms up the host of every UI scene the slice has, before
  /// play (real time, the user's decision of 2026-10-16): a UI scene the
  /// game opened for the first time loaded in that frame's tick (ui_action
  /// 180–290 ms, ui_credits ~400 ms, the pause menu, the popups mid-play).
  /// The episode slice holds the UI scenes its resource sets mount, so
  /// each is one the episode can open. Parsing runs on worker isolates
  /// ([loadSlice]), a few hosts at a time; the GPU side and the warm-up
  /// frames run here, one host at a time. Returns how many it loaded.
  Future<int> preloadUi() async {
    if (!episode || !uiAssets) return 0;
    final names = [
      for (final s in view.slice.sceneList)
        if (s.kind == 'ui' && s.fscene != null) s.name,
    ];
    final sw = Stopwatch()..start();
    var next = 0, loaded = 0;
    Future<void> worker() async {
      while (next < names.length) {
        final name = names[next++];
        final key = name.toLowerCase();
        if (_ui.containsKey(key)) continue;
        final h = await (_uiLoading[key] ??= _loadHost(name));
        _uiLoading.remove(key);
        _ui[key] ??= h;
        loaded++;
      }
    }

    await Future.wait([for (var i = 0; i < 4; i++) worker()]);
    final loadMs = sw.elapsedMilliseconds;
    if (_args.prewarm) {
      for (final h in _ui.values) {
        await _prewarm(h);
      }
    }
    _log(
      'ui preload: $loaded UI scene hosts in ${sw.elapsedMilliseconds} ms '
      '(load $loadMs ms, prewarm ${sw.elapsedMilliseconds - loadMs} ms)',
    );
    return loaded;
  }

  final _uiNoted = <String>{};
  void _uiNote(String m) {
    if (_uiNoted.add(m)) _log('ui: $m');
  }

  /// Realizes every pending runtime-created agent of the shown hosts
  /// (capture frames).
  Future<bool> settleRuntimeAgents() async {
    var any = false;
    for (final h in [?hosts.current, ..._over3d, ..._ui.values]) {
      if (await h.settleRuntimeAgents(view, _args.slice)) any = true;
    }
    return any;
  }

  /// Diagnostics (`MCSM_UI_DUMP=<file>`): each UI host's mesh nodes with
  /// their effective visibility and world position, appended per call.
  void dumpUi(String tag) {
    final path = Platform.environment['MCSM_UI_DUMP'];
    if (path == null) return;
    final b = StringBuffer('== $tag\n');
    for (final MapEntry(:key, value: h) in _ui.entries) {
      final active = view.active.any(
        (s) => s.name.toLowerCase() == key && !s.hidden,
      );
      b.writeln('-- $key active=$active');
      void walk(Node n, bool vis, String path) {
        final v = vis && n.visible;
        if (n.mesh != null) {
          final t = n.globalTransform.getTranslation();
          final sc = n.globalTransform.getMaxScaleOnAxis();
          b.writeln(
            '  ${v ? 'V' : '-'} $path/${n.name} '
            '(${t.x.toStringAsFixed(2)}, ${t.y.toStringAsFixed(2)}, '
            '${t.z.toStringAsFixed(2)}) s=${sc.toStringAsFixed(2)}',
          );
        }
        for (final c in n.children) {
          walk(c, v, n.name);
        }
      }

      walk(h.binding.root, true, '');
      for (final MapEntry(key: n, value: t) in h.worldText.debugTexts.entries) {
        if (t != null && t.isNotEmpty) b.writeln('  built $n: $t');
      }
      for (final c in h.scene.root.children) {
        if (!c.name.startsWith('text:')) continue;
        b.writeln(
          '  text ${c.name} visible=${c.visible} parts=${[for (final m in c.children) '${m.name}:${m.visible}:${m.renderOrder}']}',
        );
      }
    }
    File(path).writeAsStringSync(b.toString(), mode: FileMode.append);
  }

  /// Capture frames: every text pass finished for this frame's state.
  Future<void> settleTexts() async {
    await worldText?.settle();
    for (final h in [..._over3d, ..._ui.values]) {
      await h.worldText.settle();
    }
  }

  /// Waits for every shown look's pending texture swaps (a capture renders
  /// the frame's state, not whatever has loaded by then).
  Future<void> settleTextures() async {
    for (final h in [?hosts.current, ..._over3d, ..._ui.values]) {
      await h.look?.settleTextures();
    }
  }

  /// This frame's draws over the shown scene (UI scenes, other 3D scenes),
  /// in the exe's scene order (set by [apply]): the 3D ones with their look.
  var _uiDraws = <(Scene, Camera, LookBinding?)>[];

  /// The current host's scene (rendered), else an empty one.
  Scene get scene => hosts.current?.scene ?? _blank;

  /// The current host's binding.
  SceneBinding? get binding => hosts.current?.binding;

  /// The game simulation (S1's own Lua on the slice): in this isolate or
  /// its own.
  final SimClient sim;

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

  /// The game's phases of the last tick (ms), for the frame graph.
  void Function(List<(String, double)> phases)? onPhases;

  /// Host step timings (ms) for the frame graph: bridge, particles,
  /// binding, look.
  void Function(String section, double ms)? onTiming;

  /// Fast-forwards the game's logic to [target] along [route] or the
  /// script (debug tools spec R6); the audio bridge and particles resume
  /// from the state it reaches.
  Future<FastForwardResult> fastForward(
    FastForwardTarget target, {
    void Function(double time)? onProgress,
  }) async {
    await _drain();
    final r = await sim.fastForward(target, onProgress: onProgress);
    // The view catches up with the state it reached.
    view.apply(await sim.snapshot());
    return r;
  }

  /// The real-time audio output (the sim's bridge plays into it).
  AudioOutput? output;

  /// S1's look (null with `--look=pbr`): the current host's.
  LookBinding? get look => hosts.current?.look;

  /// The particle emitters (the current host's).
  ParticleBinding? get particles => hosts.current?.particles;

  /// World-space Text2 agents (the signpost; the current host's).
  WorldTextBinding? get worldText => hosts.current?.worldText;

  /// After the scene's tick, before its render: the look's view culling,
  /// shadow maps and occlusion buffer (LookBinding.beforeRender; casters out
  /// of [camera]'s view over [viewport] are skipped).
  void beforeRender({Camera? camera, Size? viewport}) {
    if (!drawScene) return;
    // The frame's render-to-texture targets first (0x4852ed: before the
    // scene's own views), seeing this tick's state; the window's aspect is
    // the frame viewport's.
    if (viewport != null && viewport.width > 0 && viewport.height > 0) {
      look?.renderTextures(
        scene,
        aspect: viewport.width / viewport.height,
        sceneName: hosts.current?.sceneFile,
      );
    }
    look?.beforeRender(
      scene,
      viewProjection: camera == null || viewport == null
          ? null
          : camera.getViewTransform(viewport),
    );
  }

  /// The render size (the shadow receivers read sRandomLookup per pixel).
  void setScreen(double width, double height) {
    if (_screen == (width, height)) return;
    _screen = (width, height);
    for (final h in [...hosts.all, ..._ui.values]) {
      h.look?.setScreen(width * h.renderScale, height * h.renderScale);
    }
  }

  (double, double)? _screen;

  /// Whether the last applied frame is presented: RenderDelay (the light
  /// composer's after a camera switch, CameraLens's, …) holds frames
  /// unrendered (the exe draws nothing, so the previous frame stays on
  /// screen).
  bool presenting = true;

  /// Whether the current 3D host is drawn this frame (its scene isn't
  /// hidden); the UI scenes draw either way.
  bool drawScene = true;

  /// The scene to render: the current host's, or an empty one while its
  /// scene is hidden.
  Scene get shownScene => drawScene ? scene : _blank;
  double _dt = 1 / 60;

  /// [route] (a recording) or [script] (an input script file) replace
  /// `--route`/`--input` (a restart along a chosen route); [noRoute]: none.
  /// [start] replaces `--start` (the panel's Continue: `kind`, `save`).
  static Future<Session> open(
    PlayerArgs a, {
    required Log log,
    InputReplay? route,
    String? script,
    bool noRoute = false,
    Map<String, Object?>? start,
    String? startAt,
  }) async {
    await Scene.initializeStaticResources();
    await Scene.preload();
    // The backend Flutter GPU renders on (mcsm8 engines say: metal, vulkan
    // or gles), in the log once.
    log(
      'renderer: ${fsgpu.mcsmBackend ?? 'unknown (not an mcsm8 engine)'}, '
      'engine features ${fsgpu.mcsmEngineFeatures}',
    );
    final chosen = (
      route: route,
      script: script,
      noRoute: noRoute,
      start: start,
      // A `t:` fast-forward that follows starts from a snapshot when one
      // fits (state snapshots spec R3).
      restoreAt: startAt == null ? null : FastForwardTarget.parse(startAt).time,
    );
    // The game simulation: on its own isolate (real time; its tick overlaps
    // the paint) or in this one (capture, --sim=inline).
    String? crashed;
    final SimClient sim = a.sim == 'isolate'
        ? await IsolateSim.spawn(
            a,
            log: log,
            start: chosen,
            onError: (m) => crashed = m,
          )
        : InlineSim(SimHost.open(a, log: log, start: chosen));
    final view = GameView(SliceIndex(a.slice), log: sim.sharedLog)
      ..onInput = sim.post;
    if (sim case InlineSim(:final host)) view.liveText = host.liveText;
    view.apply(await sim.snapshot());
    final s = Session._(sim, view, a, Scene(), log)
      ..pipelined = !sim.inline && a.capture == null
      .._crashed = () => crashed;
    // A single-scene slice's host is built now, before the first tick, as
    // the scene always was; an episode's hosts follow the game's scenes.
    if (!s.episode) await s.syncHosts();
    s.debugCamera = switch (a.camera) {
      null => null,
      final c => PerspectiveCamera(
        // The Telltale frame mirrored into flutter_scene's (z → −z).
        position: Vector3(c.eye[0], c.eye[1], -c.eye[2]),
        target: Vector3(c.target[0], c.target[1], -c.target[2]),
        up: Vector3(0, 1, 0),
        fovRadiansY: c.fovDegrees * math.pi / 180,
        fovNear: cameraNear,
        fovFar: cameraFar,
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
          log: warn,
          // The render isolate's trace with the profile (FrameProfiler).
          trace: a.profile == null ? null : '${a.profile}/audio.jsonl',
          cached: a.preload,
          muted: a.audioMuted,
          native: a.mixer == 'native',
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

  /// A game session runs until `--until`, the window closes, or the game
  /// opens a scene the slice lacks (its end; REPORT-sp4f-montage Q6).
  bool get finished => view.sliceEnded != null;

  /// `--camera`'s debug view, rendered instead of the runtime's camera.
  Camera? debugCamera;

  /// Real time across isolates: the sim computes the next frame while this
  /// one is drawn (perf spec R5 C-e).
  bool pipelined = false;

  /// The frame requested ahead (pipelined).
  Future<SimFrame>? _next;

  /// The isolate step in flight (it ends when its frame is applied):
  /// a fast-forward or close started meanwhile (a panel click while the UI
  /// waits for the sim) waits for it.
  Future<void>? _stepping;

  String? Function() _crashed = () => null;

  /// The sim isolate's crash, if it died (the panel stays live).
  String? get simError => _crashed();

  /// Applies the frame requested ahead, if any (before a fast-forward or a
  /// request that reads the game: every snapshot is applied in order).
  Future<void> _drain() async {
    // A step in flight applies its frame and may ask for the next one:
    // wait for it, so no snapshot is applied out of order.
    for (var s = _stepping; s != null; s = _stepping) {
      await s;
    }
    // A switch whose sounds were due with the next step: skipped like a
    // held frame's (a fast-forward or close follows).
    _presentDue = false;
    final next = _next;
    if (next == null) return;
    _next = null;
    final f = await next;
    view.apply(f.core);
    // A held frame's bridge is skipped (a fast-forward or close follows;
    // the next update starts what plays then).
    if (f.draw case final d?) view.applyDraw(d);
  }

  /// A frame that switched the shown scene was drawn with its new host but
  /// without the game's sounds: they start (`present`) at the next step.
  bool _presentDue = false;

  /// One frame across isolates: the frame asked for last (pipelined) or now,
  /// applied as [step] applies one; pipelined, the next is asked for once the
  /// hosts synced, so its tick runs while this frame is drawn.
  Future<void> _stepIsolate(double dt) async {
    final sim = this.sim as IsolateSim;
    if (_presentDue) {
      // The step after a switch: the new host's first picture was painted
      // (its first draw can block for most of a second: textures, shadow
      // maps), so the game's sounds start now, with it on screen, as the
      // exe's blocking scene load starts them after the load. The game
      // doesn't tick in this step.
      _presentDue = false;
      final (after, draw) = await sim.present(drawRequest, trace: traceDraw);
      _log(
        'scene switch at ${runtime.time.toStringAsFixed(3)} s: '
        '${hosts.current?.sceneFile ?? 'no 3D scene'} on screen; the '
        "game's sounds start now",
      );
      if (pipelined) {
        (_next = sim.frame(dt, drawRequest, trace: traceDraw)).ignore();
      }
      view.applyDraw(draw);
      _timings(after.timings);
      _timings(draw.timings);
      trace = after.trace;
      return;
    }
    final wait = Stopwatch()..start();
    final painted = UiWork.paintMicros;
    final f = await (_next ?? sim.frame(dt, drawRequest, trace: traceDraw));
    // The UI isolate waited this long for the sim (idle, not its work); a
    // Flutter frame painted meanwhile is its own sections, not the wait.
    awaitedMs = wait.elapsedMicroseconds / 1000;
    onTiming?.call(
      'sim.wait',
      awaitedMs - (UiWork.paintMicros - painted) / 1000,
    );
    _next = null;
    _dt = f.dt;
    final applySw = Stopwatch()..start();
    view.apply(f.core);
    onTiming?.call('view.apply', applySw.elapsedMicroseconds / 1000);
    onPhases?.call(f.core.phases);
    _timings(f.core.timings);
    final held = Stopwatch()..start();
    if (episode) await syncHosts();
    onTiming?.call('syncHosts', held.elapsedMicroseconds / 1000);
    if (f.after == null) {
      _log(
        'scene switch at ${runtime.time.toStringAsFixed(3)} s: '
        '${hosts.current?.sceneFile ?? 'no 3D scene'} shown after '
        "${held.elapsedMilliseconds} ms; the game's sounds start with the "
        'next step',
      );
      // Drawn now without the bridge (the game's sounds); `present` runs
      // them at the next step, once this picture was painted.
      final sw = Stopwatch()..start();
      particles?.step(f.dt);
      for (final h in _over3d) {
        h.particles.step(f.dt);
      }
      onTiming?.call('particles', sw.elapsedMicroseconds / 1000);
      final draw = await sim.draw(drawRequest);
      view.applyDraw(draw);
      _timings(draw.timings);
      _presentDue = true;
      return;
    }
    if (pipelined) {
      // Awaited by the next step; a sim crash before then must not be an
      // uncaught error (the zone would end the app): the step shows it.
      // Asked before this frame's particles step (they post nothing to the
      // game), so the sim's tick starts as soon as the hosts synced (perf4).
      (_next = sim.frame(dt, drawRequest, trace: traceDraw)).ignore();
    }
    final sw = Stopwatch()..start();
    particles?.step(f.dt);
    for (final h in _over3d) {
      h.particles.step(f.dt);
    }
    onTiming?.call('particles', sw.elapsedMicroseconds / 1000);
    final (after, draw) = (f.after!, f.draw!);
    final drawSw = Stopwatch()..start();
    view.applyDraw(draw);
    onTiming?.call('view.applyDraw', drawSw.elapsedMicroseconds / 1000);
    _timings(after.timings);
    _timings(draw.timings);
    trace = after.trace;
  }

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
    final sw = Stopwatch()..start();
    // On the raw frame dt, paused or not (REPORT-particles §4).
    particles?.step(dt);
    for (final h in _over3d) {
      h.particles.step(dt);
    }
    onTiming?.call('particles', sw.elapsedMicroseconds / 1000);
    final pendingAfter = sim.after(trace: traceDraw);
    final after = pendingAfter is AfterFrame
        ? pendingAfter
        : await pendingAfter;
    _timings(after.timings);
    trace = after.trace;
  }

  /// The run trace's game fields of the last step (real time).
  Map<String, Object?>? trace;

  /// What the player draws: the shown host and the UI hosts.
  DrawRequest get drawRequest => DrawRequest(
    hosts.current?.sceneFile,
    {
      ..._ui.keys,
      for (final k in hosts.keys)
        if (k != hosts.current?.sceneFile.toLowerCase()) k,
    },
    texts: view.liveText == null,
    // A frame asked for ahead shows the host its own scene list picks.
    predictShown: pipelined && episode,
  );

  /// The game's draw answers now (inline; the isolate's come with its
  /// frames).
  void _draw() {
    if (!sim.inline) return;
    final d = sim.draw(drawRequest) as DrawFrame;
    view.applyDraw(d);
    _timings(d.timings);
  }

  void _timings(List<(String, double)> ts) {
    final f = onTiming;
    if (f == null) return;
    for (final (k, ms) in ts) {
      f(k, ms);
    }
  }

  /// Whether each step reads the run trace's game fields (real time).
  bool traceDraw = false;

  /// Seconds the real-time runtime should be at: the audible time when audio
  /// plays (spec "Data flow per frame"), else null (wall clock).
  double? get audioTime => output?.clock.now();

  Future<void> close() async {
    try {
      await _drain();
    } catch (_) {
      // A dead sim: nothing to drain.
    }
    await sim.close();
    await output?.dispose();
  }

  /// Each UI scene once it rendered over the frame (the frame recorder's
  /// UI layers).
  void Function(Scene scene, int index)? onUiRendered;

  /// Whether any of [scene]'s render items is visible (its node chain and
  /// its primitive), as of the scene's last update.
  static bool _drawsAnything(Scene scene) {
    for (final i in scene.renderScene.items) {
      if (i.visible && i.primitiveVisible) return true;
    }
    return false;
  }

  /// Draws the UI overlay over the scene in [rect]: with a game session its
  /// overlay model (texts, timer, fade, cursor); else `ui_overlay`'s fade.
  void drawOverlay(Canvas canvas, Rect rect) {
    // The 3D scene rendered: its view culling ends (LookBinding.afterRender).
    hosts.current?.look?.afterRender();
    // The UI scenes over the 3D frame, each with its own camera.
    for (final (i, (scene, camera, look)) in _uiDraws.indexed) {
      // As the 3D painter does: update right before the render, so meshes
      // the text passes built since apply() are drawn.
      scene.update(_dt);
      // A UI scene with nothing visible would draw a transparent frame: it
      // isn't rendered (five or more UI scenes are active in play, most
      // empty, each a full-window pass chain).
      if (look == null && !_drawsAnything(scene)) {
        scene.surface.forgetLastImage();
        continue;
      }
      final paced = scene.pacedFrameCount;
      // Another 3D scene: its render textures, shadow maps and view
      // culling, as the shown scene's (beforeRender).
      if (rect.width > 0 && rect.height > 0) {
        look?.renderTextures(scene, aspect: rect.width / rect.height);
      }
      look?.beforeRender(
        scene,
        viewProjection: camera.getViewTransform(rect.size),
      );
      scene.render(camera, canvas, viewport: rect);
      look?.afterRender();
      if (scene.pacedFrameCount != paced) onTiming?.call('paced.ui', 1);
      onUiRendered?.call(scene, i);
    }
    final drawn = showCursor && !view.cursorHidden;
    // With the UI's assets the cursor is S1's own texture (REPORT-ui-traces
    // (d)); the placeholder ring otherwise.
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

  /// The cursor textures by stem, decoded from the slice's PNGs on first
  /// use (null: missing).
  final _cursorImages = <String, ui.Image?>{};
  final _cursorLoading = <String>{};

  ui.Image? _cursorImage(String stem) {
    if (_cursorImages.containsKey(stem)) return _cursorImages[stem];
    if (_cursorLoading.add(stem)) {
      () async {
        ui.Image? image;
        final f = File('${_args.slice}/textures/$stem.png');
        if (f.existsSync()) {
          final codec = await ui.instantiateImageCodec(await f.readAsBytes());
          image = (await codec.getNextFrame()).image;
        } else {
          _uiNote('cursor texture $stem: not in the slice');
        }
        _cursorImages[stem] = image;
      }();
    }
    return null;
  }

  /// Draw the session cursor (real time; the OS pointer is hidden).
  bool showCursor = false;

  /// Applies each active UI host and each other drawn 3D host (its binding
  /// and look, its own camera) and orders the draws as the exe's frame loop
  /// does (0x482ba0: by Scene Render Layer, then render priority, then
  /// activation; hidden scenes are skipped).
  void _applyUi() {
    final rt = runtime;
    final draws = <(int, int, int, Scene, Camera, LookBinding?)>[];
    final over = {for (final h in _over3d) h.sceneFile.toLowerCase(): h};
    for (final (i, sc) in view.active.indexed) {
      final o = over[sc.name.toLowerCase()];
      final h = o ?? _ui[sc.name.toLowerCase()];
      if (h == null || sc.hidden) continue;
      h.binding.apply(
        rt.states,
        (agent, key) => rt.properties(agent)[key],
        viewAgents: view.propertyAgents,
        propertyAgents: [
          ...view.visibilityChanged,
          if (!h.applied) ...h.binding.agentNames,
        ],
        versionOf: (agent) => propertyVersion(rt, agent),
      );
      h.applied = true;
      h.syncRuntimeAgents(view, _args.slice);
      h.applyTextures(view);
      final view0 = view.cameras[sc.name.toLowerCase()];
      if (view0 == null) {
        _uiNote('${sc.name}: no camera');
        continue;
      }
      final camera = sceneCamera(h.binding, view0);
      if (camera == null) {
        _uiNote('${sc.name}: camera ${view0.agent} has no node');
        continue;
      }
      h.binding.faceCamera(camera);
      h.look
        ?..renderQuality = view.renderQuality
        ..update(activeCamera: view0.agent, dt: _dt, camera: camera);
      if (o != null) o.particles.apply(camera);
      h.worldText.apply(camera: camera);
      final layer = sceneRenderLayer(view.slice, sc.name);
      draws.add((layer, sc.renderPriority, i, h.scene, camera, o?.look));
    }
    draws.sort((a, b) {
      final l = a.$1.compareTo(b.$1);
      if (l != 0) return l;
      final p = a.$2.compareTo(b.$2);
      return p != 0 ? p : a.$3.compareTo(b.$3);
    });
    _uiDraws = [for (final d in draws) (d.$4, d.$5, d.$6)];
  }

  /// The frame's final anti-aliasing (docs/formats/visual.md
  /// "Anti-aliasing"): the game's choice (0x66c8f0: SMAA at the top render
  /// quality level with the prefs' "FX anti-aliasing" on, FXAA below it,
  /// none with it off) or `--aa`. The exe runs it once, on the back buffer,
  /// after the last scene of the first unbroken run (in draw order) of
  /// scenes that take it (0x482dd3, 0x4854ac: a scene runs it when the next
  /// one does not take it), so the scenes drawn after it (the UI) are not
  /// anti-aliased. Our scenes draw as separate layers, so each scene of
  /// that run gets the pass on its own layer.
  void _assignAntiAliasing(bool shownHasCamera) {
    final mode = switch (_args.aa) {
      'smaa' => FinalAntiAliasing.smaa,
      'fxaa' => FinalAntiAliasing.fxaa,
      'off' => FinalAntiAliasing.none,
      _ => view.antiAliasing,
    };
    final cur = hosts.current;
    final byScene = {
      for (final h in [..._over3d, ..._ui.values]) h.scene: h,
    };
    // Draw order: the shown 3D scene, then the UI and other 3D scenes in
    // the exe's order.
    final drawn = <(SceneHost, bool)>[
      if (cur != null && drawScene) (cur, shownHasCamera),
      for (final (scene, _, _) in _uiDraws)
        if (byScene[scene] case final h?) (h, true),
    ];
    final takers = <SceneHost>{};
    for (final (h, hasCamera) in drawn) {
      if (h.takesAntiAliasing(hasCamera: hasCamera)) {
        takers.add(h);
      } else if (takers.isNotEmpty) {
        break;
      }
    }
    for (final h in [?cur, ..._over3d, ..._ui.values]) {
      h.setAntiAliasing(takers.contains(h) ? mode : FinalAntiAliasing.none);
    }
  }

  /// Writes the latest chore output into the scene and returns the camera to
  /// render with (null before any camera is active).
  Camera? apply() {
    final rt = runtime;
    final host = hosts.current;
    if (host == null) {
      presenting = false;
      return null;
    }
    final binding = host.binding;
    final sw = Stopwatch()..start();
    // Agents whose visibility the game changed (AgentHide reaches no runtime
    // property view) are re-applied too.
    final changed = [
      ...view.visibilityChanged,
      if (episode && !host.applied) ...binding.agentNames,
    ];
    binding.apply(
      rt.states,
      (agent, key) => rt.properties(agent)[key],
      viewAgents: view.propertyAgents,
      propertyAgents: changed,
      versionOf: (agent) => propertyVersion(rt, agent),
    );
    host.syncRuntimeAgents(view, _args.slice);
    host.applyTextures(view);
    onTiming?.call('binding', sw.elapsedMicroseconds / 1000);
    _draw();
    sw.reset();
    // The game scene's camera (a chore's Active Camera, else the Lua layer
    // top) with its FOV × FOV scale, which CameraLens.lua keeps current.
    final camView = view.shownCamera;
    final camera =
        debugCamera ?? (camView == null ? null : sceneCamera(binding, camView));
    // The game's own render skip (RenderDelay, a popped "Chore" camera
    // layer: REPORT-property-restore Q7) keeps the previous frame; a host
    // is shown only once applied. A hidden scene (SceneHide: the pause
    // menu, EndScene's black-out) only isn't drawn:
    // the UI scenes still render over a cleared frame (REPORT-ui-traces (b)).
    var shown = view.rendered && (!episode || host.applied);
    drawScene = !(episode && view.shownHidden);
    host.applied = true;
    binding.faceCamera(camera is PerspectiveCamera ? camera : null);
    if (look case final l?) {
      // The game's Render Quality level (the look applies the DOF switches).
      l.renderQuality = view.renderQuality;
      l.update(activeCamera: camView?.agent, dt: _dt, camera: camera);
    }
    // A RenderDelay hold starts (the light composer's RenderDelay(4) after a
    // camera switch is CameraCutDetector.lua's, run by the game).
    if (!view.rendered && presenting) rt.log.add(rt.time, 'held', const {});
    onTiming?.call('look', sw.elapsedMicroseconds / 1000);
    sw.reset();
    if (uiAssets || _over3d.isNotEmpty) _applyUi();
    _assignAntiAliasing(camera != null);
    onTiming?.call('ui.apply', sw.elapsedMicroseconds / 1000);
    sw.reset();
    view.visibilityChanged.clear();
    particles?.apply(
      camera is PerspectiveCamera ? camera : null,
      viewProjection: switch ((_screen, camera)) {
        ((final w, final hh), final Camera c) when w > 0 && hh > 0 =>
          c.getViewTransform(Size(w, hh)),
        _ => null,
      },
    );
    onTiming?.call('particles', sw.elapsedMicroseconds / 1000);
    sw.reset();
    worldText?.apply(camera: camera is PerspectiveCamera ? camera : null);
    onTiming?.call('worldText', sw.elapsedMicroseconds / 1000);
    sw.reset();
    _preApplyHosts();
    onTiming?.call('look.preApply', sw.elapsedMicroseconds / 1000);
    presenting = shown;
    return camera;
  }

  /// A preloaded 3D host not shown yet does part of its look's first update
  /// each frame ([LookBinding.preApply], within [_preApplyBudget]), so the
  /// frame that shows it applies only what changed since.
  void _preApplyHosts() {
    for (final h in hosts.all) {
      if (h.applied || identical(h, hosts.current)) continue;
      final l = h.look;
      if (l == null || l.preApplied) continue;
      l.preApply(_preApplyBudget);
      return;
    }
  }

  static const _preApplyBudget = Duration(microseconds: 800);
}
