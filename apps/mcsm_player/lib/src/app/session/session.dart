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
import 'package:mcsm_look/mcsm_look.dart'
    show FinalAntiAliasing, ShaderIndex, RenderPrefs;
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
import 's1_plan_maker.dart';
import 's2_build_isolate.dart';
import 's2_look_host.dart';
import 'scene_host.dart';
import 'scene_hosts.dart';

part 'session_apply.dart';
part 'session_hosts.dart';
part 'session_step.dart';

/// A loaded slice, the game simulation running S1's Lua on it ([sim]), the
/// player's view of the game ([view]) and the binding between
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
    // A 3D scene added and not shown (the next location, added in the
    // background): S2's renderer makes it ready over the frames before
    // its switch, as the exe loads it then.
    if (s2 case final s? when _args.prewarm) {
      s.dropAhead({
        for (final sc in view.active)
          if (_is3d(sc.name)) sc.name.toLowerCase(),
      });
      for (final sc in view.active) {
        if (!_is3d(sc.name) || sc.name.toLowerCase() == target?.toLowerCase()) {
          continue;
        }
        s.ahead(sc.name);
      }
    }
    if (uiAssets) await _syncUi();
  }

  /// Whether the UI scenes draw from their own assets: `--ui=assets`, by default when the slice has UI .fscene files.
  late final bool uiAssets =
      _args.ui != 'overlay' &&
      view.slice.sceneList.any((s) => s.kind == 'ui' && s.fscene != null);

  /// The UI scenes' hosts (one per active UI scene with a .fscene), by
  /// lower-cased scene file; each draws over the 3D frame in the exe's
  /// scene order (layer, render priority, activation).
  final _ui = <String, SceneHost>{};
  final _uiLoading = <String, Future<SceneHost>>{};

  /// Loads and warms up the host of every UI scene the slice has, before
  /// play (real time): a UI scene the game opened for the first time would
  /// load in that frame's tick (a few hundred ms for the bigger ones).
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

  /// A graphics option's value for the F1 panel ("Render - …"): the run's
  /// own choice, else the player's in the game's prefs; null: its default.
  int? graphicsPref(String key) {
    if (_args.renderPrefs[key] case final v?) return int.tryParse(v);
    final prefs = view.runtime.props.byStoreKey('prefs.prop');
    return switch (prefs?.own(symbolOfLua(key))?.value) {
      final num v => v.toInt(),
      _ => null,
    };
  }

  /// Sets a graphics option from the F1 panel: into the game's prefs, saved
  /// as S2's Options menu saves its toggles (a replaying route keeps its
  /// own prefs and drops it), and as the run's own choice, so the renderer
  /// takes it from the next frame either way. Null returns the option to
  /// its default. [onRenderPrefs] hears the run's choices.
  void setGraphicsPref(String key, int? value) {
    sim.post(PrefOp(key, value));
    final p = {..._args.renderPrefs};
    if (value == null) {
      p.remove(key);
    } else {
      p[key] = '$value';
    }
    _args.renderPrefs = p;
    s2?.setPrefs(p);
    onRenderPrefs?.call(p);
  }

  /// The run's own render settings changed (the launcher keeps them).
  void Function(Map<String, String> prefs)? onRenderPrefs;

  /// The game's phases of the last tick (ms), for the frame graph.
  void Function(List<(String, double)> phases)? onPhases;

  /// Host step timings (ms) for the frame graph: bridge, particles,
  /// binding, look.
  void Function(String section, double ms)? onTiming;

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
    // The frame's render-to-texture targets first (before the scene's own
    // views; see formats/telltale/visual/materials.md, "Render to texture and
    // camera Exclude Agents"), seeing this tick's state; the window's aspect is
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
      // fits.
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
    // S2's slices draw with S2's own renderer (the exe's passes); its plans
    // are built on the S2 build isolate, whose replica hears every snapshot
    // from the first.
    final s2Index = view.slice.season == 's2'
        ? ShaderIndex.load(a.slice)
        : null;
    // `--renderer=new`: an S1 slice's 3D frame through the renderer S2 draws
    // with (S1's builder over a replica), over the S1 programs its cook
    // wrote (`mcsm cook <slice> --programs`: cooked/).
    final s1Index = s2Index == null && a.newRenderer
        ? ShaderIndex.load('${a.slice}/cooked') ?? ShaderIndex.load(a.slice)
        : null;
    if (s2Index == null && a.newRenderer && s1Index == null) {
      log(
        'renderer: ${a.slice} has no cooked S1 programs '
        '(mcsm cook --programs): the old look draws',
      );
    }
    S2BuildIsolate? s2Build;
    if ((s2Index != null || s1Index != null) &&
        !sim.inline &&
        a.s2Build == 'isolate') {
      final b = s2Build = await S2BuildIsolate.spawn(
        a.slice,
        log: log,
        post: sim.post,
        prefs: RenderPrefs.fromPrefs(a.renderPrefs),
        s1: s1Index != null,
      );
      view
        ..onApply = b.forward
        ..onApplyDraw = b.forwardDraw
        ..onInput = (op) => op is ReleaseOp ? b.release(op) : sim.post(op);
    }
    view.apply(await sim.snapshot());
    final s = Session._(sim, view, a, Scene(), log)
      ..pipelined = !sim.inline && a.capture == null
      .._crashed = () => crashed;
    // S2's slices draw with S2's own renderer (the exe's passes); before
    // any host loads, as its hosts draw nothing.
    if (s2Index != null) {
      s.s2 =
          S2LookHost.open(
              view,
              a.slice,
              s2Index,
              log: log,
              remote: s2Build,
              prefs: RenderPrefs.fromPrefs(a.renderPrefs),
            )
            ..renderScale = a.renderScale
            ..onTiming = (k, ms) => s.onTiming?.call(k, ms);
    }
    if (s1Index != null) {
      s.s2 =
          S2LookHost.openWith(
              view,
              a.slice,
              s1Index,
              s2Build == null
                  ? await S1PlanMaker.open(view, a.slice, log: log)
                  : null,
              remote: s2Build,
              log: log,
            )
            ..renderScale = a.renderScale
            ..onTiming = (k, ms) => s.onTiming?.call(k, ms);
      log(
        'renderer: S1 through the new renderer (its UI scenes included; plans '
        '${s2Build == null ? 'on this isolate' : 'on the build isolate'})',
      );
    }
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

  /// S2's renderer, for an S2 slice: it draws the shown 3D scene instead
  /// of the S1 host's look.
  S2LookHost? s2;

  /// A game session runs until `--until`, the window closes, or the game
  /// opens a scene the slice lacks (its end).
  bool get finished => view.sliceEnded != null;

  /// `--camera`'s debug view, rendered instead of the runtime's camera.
  Camera? debugCamera;

  /// Real time across isolates: the sim computes the next frame while this
  /// one is drawn.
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
    final sw = Stopwatch()..start();
    // On the raw frame dt, paused or not.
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

  /// Whether each step reads the run trace's game fields (real time).
  bool traceDraw = false;

  /// Seconds the real-time runtime should be at: the audible time when audio
  /// plays, else null (wall clock).
  double? get audioTime => output?.clock.now();

  Future<void> close() async {
    try {
      await _drain();
    } catch (_) {
      // A dead sim: nothing to drain.
    }
    await sim.close();
    s2?.close();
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
    // The UI scenes over the 3D frame, each with its own camera; the
    // renderer draws them in its own frame (its UI views).
    if (s2 == null) _drawUiScenes(canvas, rect);
    // S2's renderer draws the game's cursor in its frame, as the exe does;
    // S1's leaves it to this overlay.
    final drawn =
        showCursor &&
        !view.cursorHidden &&
        (s2?.drawsCursor != true || view.cursorLook == null);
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

  /// S1's UI scenes over the 3D frame, each with its own camera.
  void _drawUiScenes(Canvas canvas, Rect rect) {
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
  }

  /// The cursor textures by stem, decoded from the slice's PNGs on first
  /// use (null: missing).
  final _cursorImages = <String, ui.Image?>{};
  final _cursorLoading = <String>{};

  /// Draw the session cursor (real time; the OS pointer is hidden).
  bool showCursor = false;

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
    // layer) keeps the previous frame; a host
    // is shown only once applied. A hidden scene (SceneHide: the pause
    // menu, EndScene's black-out) only isn't drawn:
    // the UI scenes still render over a cleared frame.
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
    // S2's frame draws its UI scenes alone when the scene is hidden. A
    // capture of S1's draws only the frames of the second before each shot
    // (its plans carry nothing from frame to frame; the shot builds the
    // frame: S2LookHost.finish), so a shot a RenderDelay holds shows the
    // frame drawn last, as the exe's.
    if (s2 case final s?
        when shown &&
            (s.everyFrame || _args.capture == null || _shotSoon(rt.time))) {
      s.frame(_dt);
    }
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

  static const _preApplyBudget = Duration(microseconds: 800);

  /// Whether a capture's shot is due within a second of [t].
  bool _shotSoon(double t) => _args.at.any((at) => at >= t && at - t < 1);
}
