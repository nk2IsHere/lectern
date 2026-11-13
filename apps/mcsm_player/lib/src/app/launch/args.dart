import 'dart:io' show Platform;

import 'package:mcsm_pad/mcsm_pad.dart' show PadDevice;
import 'package:mcsm_paths/mcsm_paths.dart';

/// A bad command line (exit 64).
class UsageError implements Exception {
  UsageError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The command line:
/// `mcsm_player --slice=<dir> [--scene=<name>] [--input=<script.json>] [--seed=<n>] [--capture=<out> --at=t1,t2,…] [--size=WxH] [--until=<s>] [--audio=on|off|mute] [--look=telltale|pbr] [--camera=<ex,ey,ez>:<tx,ty,tz>:<fovY°>] [--glow=on|off] [--start-at=chore:<name>|line:<text>|scene:<adv_x>|t:<s>] [--route=<recording.jsonl|script.json>] [--routes=<dir>] [--autopilot=on|off|pad] [--profile=<dir>] [--background=on] [--start=episode|continue|treehouse] [--choices=random|A|B|save] [--saves=<dir>|off] [--load=<debug save>] [--ui=assets|overlay] [--record-frames=<t>[:<seconds>][,…]] [--history=<seconds>] [--catch=on|off] [--review-at=<t>[:save]] [--dump-at=<t>] [--panel=on|off] [--cull=on|off|ab|aa] [--sim=inline|isolate] [--s2-build=isolate|inline] [--renderer=old|new] [--preload=on|off] [--mixer=native|dart] [--prewarm=on|off] [--ui-preload=on|off] [--shared-targets=on|off] [--window=WxH] [--render-quality=<1-9>] [--aa=game|smaa|fxaa|off] [--glow-mask=prepass|own] [--retained=on|off] [--gc=paced|vm] [--snapshots=on|off|read|write] [--instancing=on|all|off|<maps,gbuffer,colour>] [--new-gen=<MB>] [--pad=on|off] [--input-device=auto|kbm|pad[:<name or number>]]`.
class PlayerArgs {
  PlayerArgs._(
    this.slice,
    this.scene,
    this.capture,
    this.at,
    this.width,
    this.height,
    this.until,
    this.audio,
    this.telltaleLook,
    this.camera,
    this.glow,
    this.input,
    this.seed,
    this.startAt,
    this.route,
    this.routes,
    this.autopilot, {
    this.profile,
    this.background = false,
    this.start,
    this.choices,
    this.ui,
    this.saves,
    this.load,
    this.recordFrames = const [],
    this.historySeconds = 3,
    this.catchGlitches = false,
    this.reviewAt,
    this.dumpAt,
    this.panel = false,
    this.cull = 'on',
    this.sim = 'inline',
    this.s2Build = 'inline',
    this.newRenderer = false,
    this.preload = true,
    this.snapshotRead = true,
    this.snapshotWrite = true,
    this.snapshotWriteAsked = false,
    this.prewarm = false,
    this.uiPreload = false,
    this.sharedTargets = true,
    this.glowMaskOverPrepass = true,
    this.retainedDraws = true,
    this.gcPaced = true,
    this.instancing = const {'maps'},
    this.renderScale = 1,
    this.audioMuted = false,
    this.mixer = 'native',
    this.renderQuality,
    Map<String, String>? renderPrefs,
    this.renderPrefsGiven = false,
    this.aa,
    this.pad = true,
    this.autopilotPad = false,
    this.inputDeviceGiven = false,
    this.inputDevice = InputDevice.auto,
  }) : renderPrefs = renderPrefs ?? {};

  /// `--input-device=auto|kbm|pad[:<name or number>]` (the launcher's Input
  /// choice; its saved choice when not given): `auto` as the exe (any
  /// controller or the keyboard and mouse, the last input decides), `kbm`
  /// keyboard and mouse with controllers ignored (the game starts in cursor
  /// mode), `pad` a controller (the one named, or the n-th connected, 1 the
  /// first; any without) with the others ignored, the game starting in pad
  /// mode. Set by the launcher before a session opens.
  InputDevice inputDevice;

  /// `--input-device` was on the command line (it beats the launcher's
  /// saved choice).
  final bool inputDeviceGiven;

  /// The host's pads are read: `--pad` and not keyboard and mouse.
  bool get readPads => pad && inputDevice.kind != InputKind.kbm;

  /// `--autopilot=pad`: the autopilot plays on the game pad (the game in
  /// pad mode, with its pad prompts) instead of the keyboard.
  final bool autopilotPad;

  /// `--pad=on|off`: read the host's game pads (SDL) and hand them to the
  /// game as the exe's DirectInput pad (see
  /// formats/telltale/engine-api/input.md, "Game pads"). On by default, off
  /// for an unattended run (`--background=on`), which must not take the
  /// pad of whoever plays.
  final bool pad;

  /// `--render-quality=<1-9>`: the value S1's Project.lua passes to
  /// `RenderSetCurQualityLevel` in place of the prefs' "Render Quality"
  /// (7–9 the top level, 1–6 the lower one; see
  /// formats/telltale/visual/post.md, "Render Quality"), without touching the prefs. Null: the prefs decide (the
  /// store's value, else 7), so captures without a store draw the top level.
  final int? renderQuality;

  /// `--render-pref=<key>=<value>` (repeatable): S2's render settings as the
  /// game's prefs name them ("Render - DOF Quality" …; RenderPrefs
  /// .fromPrefs), the launcher's graphics options when not given; a setting
  /// left out follows the render size.
  Map<String, String> renderPrefs;

  /// `--render-pref` was on the command line (it beats the launcher's).
  final bool renderPrefsGiven;

  /// `--aa=game|smaa|fxaa|off`: the frame's final anti-aliasing in place of
  /// the game's choice (the prefs' "FX anti-aliasing" and the render quality
  /// level; see formats/telltale/visual/post.md, "Anti-aliasing"). Null (game):
  /// the game decides — SMAA at the top level, as the shipped PC game.
  final String? aa;

  /// `--mixer=native|dart`: the
  /// audio renders in the native mixer (default: off the Dart heap, in the
  /// output device's callback in real time) or in mcsm_audio's Dart engine
  /// (the reference). Both render the same bits.
  final String mixer;

  /// `--prewarm=on|off`: a 3D or UI scene's render pipelines are built when
  /// it is first shown (the switch, under the game's black-out), by one
  /// offscreen frame thrown away (LookBinding.prewarm), rather than on each
  /// item's first draw in play. Real time's default is on, a capture's off
  /// (its frames are the same either way).
  final bool prewarm;

  /// `--ui-preload=on|off`: every UI scene's host loads (and, with
  /// [prewarm], warms up) before play starts, rather than the first time
  /// the game opens the scene, mid-play. Real time's default is on; a
  /// capture loads hosts as the game opens them.
  final bool uiPreload;

  /// One set of intermediate render targets shared by every scene, and the
  /// targets of a scene that stopped drawing released (`--shared-targets`,
  /// default on; flutter_scene P11, mcsm_look_scene shared_targets.dart).
  final bool sharedTargets;

  /// The glow mask as the exe draws it, over the frame's depth prepass with
  /// only the glow items (`--glow-mask=prepass`, the default; macOS, where
  /// the occlusion pass draws the prepass), or every opaque item into the
  /// mask's own depth (`own`; mcsm_look_scene TtGlow.maskOverPrepass).
  final bool glowMaskOverPrepass;

  /// Retained draws for the shadow occlusion pass (`--retained=on`, the
  /// default; the mcsm6 engine's draw lists, otherwise ignored): each static
  /// item's draw recorded once and replayed, byte-identical to encoding it
  /// (mcsm_look_scene retained_occlusion.dart).
  final bool retainedDraws;

  /// `--gc=paced` (the default): the Dart VM runs no idle-time collections
  /// (frames run at its normal thresholds; idle time is let through only
  /// while GPU memory awaiting finalization grows: gc_pacing.dart);
  /// `--gc=vm` leaves it to the VM's own policy.
  final bool gcPaced;

  /// Instanced draws: a second copy of every skin's joints in one texture a
  /// frame (flutter_scene P36 JointPool), and draws that differ only per
  /// agent merged into instanced draws in the shadow maps, the G-buffer and
  /// the colour pass (mcsm_look_scene). `--instancing=on` (the default) is
  /// the shadow maps only: measured on the M2 Pro and the Linux RTX, the
  /// G-buffer's and the colour pass's instanced draws cost more than the
  /// draws they replace; `all`, `off` or a list of `maps`, `gbuffer`,
  /// `colour` for A/B checks.
  final Set<String> instancing;

  /// The 3D scenes' render resolution as a fraction of the window's pixels
  /// (`--render-scale=<0.25-1>`, default 1: the window's pixels, as the exe
  /// renders at its back buffer's). The UI scenes stay at the window's.
  final double renderScale;

  /// `--audio=mute`: real-time audio rendered and paced as `on`, at volume 0
  /// (measuring the audio path in an unattended run without sound).
  final bool audioMuted;

  /// `--preload=on|off`: real time decodes the audio the game's preload
  /// signals reach ahead of play into a scene-scoped cache (on, the
  /// default); off decodes at first play. Captures never preload.
  final bool preload;

  /// `--snapshots=on|off|read|write`:
  /// [snapshotRead] — a `--start-at=t:` along a recording starts from the
  /// latest of its run's snapshots before the target instead of the
  /// route's start; [snapshotWrite] — a recording run writes the game's
  /// state into `<run>/snapshots` at scene opens and every 180 s. Real time
  /// defaults to on, a capture to read (a capture without a recording
  /// writes its own by frame count).
  final bool snapshotRead, snapshotWrite;

  /// Whether `--snapshots` was given (a capture writes only then).
  final bool snapshotWriteAsked;

  /// `--sim`: where the game simulation runs — `isolate`
  /// (its own isolate, real time's default: its tick overlaps the paint) or
  /// `inline` (this isolate, a capture's default and the fallback).
  final String sim;

  /// `--s2-build`: where S2's frame plan is built — `isolate` (the S2
  /// build isolate, the default with an isolate sim) or `inline` (the UI
  /// isolate; always with an inline sim, whose texts resolve live).
  final String s2Build;

  /// `--renderer=new`: an S1 slice's frame, its UI scenes included,
  /// through the renderer S2 draws with (S1's builder, the renderer
  /// merge's M3); `old` (default): S1's look on flutter_scene.
  final bool newRenderer;

  /// `--cull`: `on` (default) skips skinned agents wholly outside a pass's
  /// view (AgentBounds); `off` draws them all; `ab` (capture) writes each
  /// frame both ways from one state (`frame_<t>.png` culled,
  /// `frame_<t>.nocull.png` not), `aa` both unculled (the control).
  final String cull;

  /// `--panel=on`: the F1 debug panel starts open (profiling it unattended).
  final bool panel;

  /// `--record-frames=<t>[:<seconds>][,…]`: the frame recorder (F6) starts
  /// by itself once the runtime reaches each t (after the previous window
  /// ends), for its seconds (default 2), each window in a folder of its own.
  final List<({double at, double seconds})> recordFrames;

  /// `--history=<seconds>`: the shown frames the review (F7) keeps (default
  /// 3 s; 0 keeps none).
  final double historySeconds;

  /// `--catch=on`: the glitch catcher (debug/glitch_catcher.dart) reads every
  /// frame of the history ring back and saves the ones with a one-frame
  /// bright artefact to `<run>/caught/` (off by default: a read-back a
  /// frame).
  final bool catchGlitches;

  /// `--review-at=<t>[:save]`: the review opens by itself at runtime t;
  /// with `:save` it marks the frame 10 back and saves (unattended check).
  final ({double at, bool save})? reviewAt;

  /// `--dump-at=<t>`: the sim writes an F12-like dump (state and route, no
  /// screenshot) under the run directory at the frame that reaches t, e.g.
  /// to check a route's replay against a reported dump (real time).
  final double? dumpAt;

  /// The user store on disk (`--saves`): real time
  /// defaults to `<data>/saves/default`, captures to none; `off` is none
  /// (the store lives in memory).
  final String? saves;

  /// A debug save to open (`--load=<runs/…/saves/n>`): its run's
  /// start, fast-forwarded to its time along its route.
  final String? load;

  /// Whether the run opens the launcher (new game, the game's saves, debug
  /// saves, the shipped debug menu): a plain real-time start with nothing
  /// chosen on the command line.
  bool get launcher =>
      capture == null &&
      !background &&
      start == null &&
      load == null &&
      startAt == null &&
      route == null &&
      input == null;

  /// How the UI draws (`--ui`): `assets` (the UI scenes' own meshes,
  /// or `overlay` (the placeholder 2D overlay);
  /// null: assets when the slice has UI scenes' .fscene files.
  final String? ui;

  /// Where the game starts (`--start`): `episode` (a new game: the
  /// prologue), `continue` (the store's latest save, as the
  /// main menu's Continue) or `treehouse` (the slice
  /// seed); null: an episode slice starts the episode, others the
  /// treehouse.
  final String? start;

  /// A later episode's new game (`--choices`): the earlier episodes'
  /// choices the game reads — `random` (as the menu randomises), `A`/`B`
  /// (the shipped generatedLog10<n>A/B.estore) or `save` (the save slot's
  /// own event log); null: random.
  final String? choices;

  final String slice, scene;

  /// Capture mode's output directory; null for real time.
  final String? capture;

  /// Capture times in runtime seconds, sorted, unique.
  final List<double> at;
  final int width, height;

  /// Stop after this many seconds (default: when the driver ends).
  final double? until;

  /// Play (real time) or render (capture: `audio.wav`) the audio.
  final bool audio;

  /// S1's look (mcsm_look's TtMesh materials, default) or flutter_scene's PBR
  /// default (`--look=pbr`, for comparison).
  final bool telltaleLook;

  /// A debug view instead of the runtime's camera: eye and target in the
  /// Telltale world frame, vertical field of view in degrees (e.g. a sun
  /// check); null: the scene's cameras.
  final ({List<double> eye, List<double> target, double fovDegrees})? camera;

  /// The glow render feature (feature 4, on on PC);
  /// `--glow=off` for comparisons.
  final bool glow;

  /// An input script (mcsm_game's InputScript) fed to the session.
  final String? input;

  /// The run's time() seed (`os.time`, `RandomSeed(0)`: the seed plus the
  /// game clock's whole seconds), when given. Unset, a replayed route keeps
  /// its header's, a capture takes mcsm_game's fixedTimeSeed and a live run
  /// the start's epoch seconds, as the exe's time(). Never 0: the exe's
  /// time() never is, and 0 sticks the engine RNG at 0.
  final int? seed;

  /// Fast-forward to this target before playing (`chore:<name>`,
  /// `line:<text>`, `t:<seconds>`).
  final String? startAt;

  /// The input that reaches [startAt]: a recording (`.jsonl`, a run's
  /// `route.jsonl`) or an input script (`.json`).
  final String? route;

  /// `--profile=<dir>`: per-frame phase timings and a summary
  /// (debug/profiler.dart).
  final String? profile;

  /// `--background=on` (tool/run.sh): an unattended run; the window never
  /// takes focus, and frames are kept coming when the OS stops sending them.
  final bool background;

  /// The golden routes (`<scene>.json`: input scripts that play a slice
  /// through its free walks); play.sh passes the repo's tool/routes.
  final String? routes;

  /// The struggle/QTE autopilot in normal play (`--autopilot=on`; it always
  /// runs in fast-forward).
  final bool autopilot;

  /// This slice's golden route, when there is one.
  String? get goldenRoute {
    final dir = routes;
    return dir == null ? null : '$dir/$scene.json';
  }

  String get scenePath => '$slice/scenes/$scene.fscene';

  /// [env]: the process environment (main passes Platform.environment);
  /// `MCSM_BACKGROUND=1` (tools/toolchain/env.sh) makes a run unattended like
  /// `--background=on`, which `--background=off` overrides.
  static PlayerArgs parse(
    List<String> argv, {
    Map<String, String> env = const {},
  }) {
    final opts = <String, String>{};
    final renderPrefs = <String, String>{};
    for (final a in argv) {
      final m = RegExp(r'^--([a-z0-9-]+)=(.*)$').firstMatch(a);
      if (m == null) throw UsageError('bad argument "$a"');
      // Repeatable: one S2 render setting each.
      if (m[1] == 'render-pref') {
        final kv = m[2]!, eq = kv.indexOf('=');
        if (eq < 1) throw UsageError('--render-pref wants <key>=<value>');
        renderPrefs[kv.substring(0, eq)] = kv.substring(eq + 1);
        continue;
      }
      if (!const {
        'slice',
        'scene',
        'capture',
        'at',
        'size',
        'until',
        'audio',
        'look',
        'camera',
        'glow',
        'input',
        'seed',
        'start-at',
        'route',
        'routes',
        'autopilot',
        'profile',
        'background',
        'pad',
        'input-device',
        'start',
        'choices',
        'ui',
        'saves',
        'load',
        'record-frames',
        'history',
        'catch',
        'review-at',
        'dump-at',
        'panel',
        'cull',
        'sim',
        's2-build',
        'renderer',
        'preload',
        'snapshots',
        'mixer',
        'prewarm',
        'ui-preload',
        'shared-targets',
        'glow-mask',
        'retained',
        'gc',
        'instancing',
        'render-scale',
        'render-quality',
        'aa',
        // Read by MainFlutterWindow.swift (an unattended window's size).
        'window',
        // Read by the runners (the Dart VM's new-generation size, MB; the
        // mcsm6 engine).
        'new-gen',
      }.contains(m[1])) {
        throw UsageError('unknown option --${m[1]}');
      }
      opts[m[1]!] = m[2]!;
    }
    // Windows: paths with forward slashes. Dart's file APIs take them, and the
    // player and the game join and split paths on '/' (a backslash path
    // passed as --slice became the scene name whole).
    if (Platform.isWindows) {
      for (final k in const [
        'slice',
        'capture',
        'input',
        'route',
        'routes',
        'profile',
        'saves',
        'load',
      ]) {
        if (opts[k] case final v?) opts[k] = v.replaceAll(r'\', '/');
      }
    }
    final slice = opts['slice'] ?? (throw UsageError('--slice is required'));
    final trimmed = slice.endsWith('/')
        ? slice.substring(0, slice.length - 1)
        : slice;
    double num(String s, String what) =>
        double.tryParse(s) ?? (throw UsageError('$what: "$s" is not a number'));
    final at = <double>{
      for (final t in (opts['at'] ?? '').split(',').where((t) => t.isNotEmpty))
        num(t, '--at'),
    }.toList()..sort();
    if (at.isNotEmpty && opts['capture'] == null) {
      throw UsageError('--at needs --capture');
    }
    var (w, h) = (1280, 720);
    if (opts['size'] case final s?) {
      final m =
          RegExp(r'^(\d+)x(\d+)$').firstMatch(s) ??
          (throw UsageError('--size wants WxH, got "$s"'));
      (w, h) = (int.parse(m[1]!), int.parse(m[2]!));
    }
    final background = switch (opts['background'] ??
        (env['MCSM_BACKGROUND'] == '1' ? 'on' : 'off')) {
      'on' => true,
      'off' => false,
      final v => throw UsageError('--background wants on or off, got "$v"'),
    };
    return PlayerArgs._(
      trimmed,
      opts['scene'] ?? trimmed.split('/').last,
      opts['capture'],
      at,
      w,
      h,
      opts['until'] == null ? null : num(opts['until']!, '--until'),
      // An unattended real-time run is silent unless asked (a capture still
      // renders its audio.wav).
      switch (opts['audio'] ??
          (background && opts['capture'] == null ? 'off' : 'on')) {
        'on' || 'mute' => true,
        'off' => false,
        final v => throw UsageError('--audio wants on, off or mute, got "$v"'),
      },
      switch (opts['look'] ?? 'telltale') {
        'telltale' => true,
        'pbr' => false,
        final v => throw UsageError('--look wants telltale or pbr, got "$v"'),
      },
      switch (opts['camera']) {
        null => null,
        final v => () {
          final parts = v.split(':');
          List<double> vec(String s) {
            final xs = [for (final x in s.split(',')) double.tryParse(x)];
            if (xs.length != 3 || xs.contains(null)) {
              throw UsageError('--camera wants x,y,z, got "$s"');
            }
            return [for (final x in xs) x!];
          }

          if (parts.length != 3) {
            throw UsageError('--camera wants <eye>:<target>:<fovY>, got "$v"');
          }
          return (
            eye: vec(parts[0]),
            target: vec(parts[1]),
            fovDegrees: num(parts[2], '--camera fovY'),
          );
        }(),
      },
      switch (opts['glow'] ?? 'on') {
        'on' => true,
        'off' => false,
        final v => throw UsageError('--glow wants on or off, got "$v"'),
      },
      opts['input'],
      switch (opts['seed']) {
        null => null,
        final v => switch (int.tryParse(v)) {
          null => throw UsageError('--seed wants an integer'),
          0 => throw UsageError(
            '--seed=0 leaves the engine RNG stuck at 0 (the exe\'s time() '
            'is never 0)',
          ),
          final n => n,
        },
      },
      opts['start-at'],
      opts['route'],
      opts['routes'],
      switch (opts['autopilot'] ?? 'off') {
        'on' || 'pad' => true,
        'off' => false,
        final v => throw UsageError(
          '--autopilot wants on, off or pad, got "$v"',
        ),
      },
      profile: opts['profile'],
      ui: switch (opts['ui']) {
        null => null,
        final v when v == 'assets' || v == 'overlay' => v,
        final v => throw UsageError('--ui wants assets or overlay, got "$v"'),
      },
      start: switch (opts['start']) {
        null => null,
        final v when const {'episode', 'treehouse', 'continue'}.contains(v) =>
          v,
        final v => throw UsageError(
          '--start wants episode, continue or treehouse, got "$v"',
        ),
      },
      choices: switch (opts['choices']) {
        null => null,
        final v
            when const {'random', 'a', 'b', 'save'}.contains(v.toLowerCase()) =>
          v.length == 1 ? v.toUpperCase() : v.toLowerCase(),
        final v => throw UsageError(
          '--choices wants random, A, B or save, got "$v"',
        ),
      },
      saves: switch (opts['saves']) {
        'off' => null,
        final String dir => dir,
        null => opts.containsKey('capture') ? null : mcsmPath('saves/default'),
      },
      load: opts['load'],
      recordFrames: [
        for (final w in (opts['record-frames'] ?? '').split(','))
          if (w.isNotEmpty)
            switch (w.split(':')) {
              [final t] => (at: num(t, '--record-frames'), seconds: 2.0),
              [final t, final n] => (
                at: num(t, '--record-frames'),
                seconds: num(n, '--record-frames seconds'),
              ),
              _ => throw UsageError(
                '--record-frames wants <t>[:<seconds>][,<t>[:<seconds>]…]',
              ),
            },
      ],
      historySeconds: switch (opts['history']) {
        null => 3.0,
        final v => num(v, '--history'),
      },
      catchGlitches: switch (opts['catch'] ?? 'off') {
        'on' => true,
        'off' => false,
        final v => throw UsageError('--catch wants on or off, got "$v"'),
      },
      reviewAt: switch (opts['review-at']?.split(':')) {
        null => null,
        [final t] => (at: num(t, '--review-at'), save: false),
        [final t, 'save'] => (at: num(t, '--review-at'), save: true),
        _ => throw UsageError('--review-at wants <t>[:save]'),
      },
      dumpAt: switch (opts['dump-at']) {
        null => null,
        final t => num(t, '--dump-at'),
      },
      cull: switch (opts['cull'] ?? 'on') {
        final v when const {'on', 'off', 'ab', 'aa'}.contains(v) => v,
        final v => throw UsageError('--cull wants on, off, ab or aa, got "$v"'),
      },
      panel: switch (opts['panel'] ?? 'off') {
        'on' => true,
        'off' => false,
        final v => throw UsageError('--panel wants on or off, got "$v"'),
      },
      sim: switch (opts['sim'] ??
          (opts['capture'] == null ? 'isolate' : 'inline')) {
        final v when v == 'inline' || v == 'isolate' => v,
        final v => throw UsageError('--sim wants inline or isolate, got "$v"'),
      },
      // With the sim's isolate by default; an inline sim builds inline.
      s2Build: switch (opts['s2-build'] ??
          opts['sim'] ??
          (opts['capture'] == null ? 'isolate' : 'inline')) {
        final v when v == 'inline' || v == 'isolate' => v,
        final v => throw UsageError(
          '--s2-build wants inline or isolate, got "$v"',
        ),
      },
      newRenderer: switch (opts['renderer'] ?? 'old') {
        'new' => true,
        'old' => false,
        final v => throw UsageError('--renderer wants new or old, got "$v"'),
      },
      background: background,
      audioMuted: opts['audio'] == 'mute',
      mixer: switch (opts['mixer'] ?? 'native') {
        final v when v == 'native' || v == 'dart' => v,
        final v => throw UsageError('--mixer wants native or dart, got "$v"'),
      },
      snapshotRead: switch (_snapshots(opts)) {
        'on' || 'read' => true,
        _ => false,
      },
      snapshotWrite: switch (_snapshots(opts)) {
        'on' || 'write' => true,
        _ => false,
      },
      snapshotWriteAsked: opts['snapshots'] != null,
      preload: switch (opts['preload'] ?? 'on') {
        'on' => true,
        'off' => false,
        final v => throw UsageError('--preload wants on or off, got "$v"'),
      },
      prewarm: switch (opts['prewarm'] ??
          (opts['capture'] == null ? 'on' : 'off')) {
        'on' => true,
        'off' => false,
        final v => throw UsageError('--prewarm wants on or off, got "$v"'),
      },
      renderPrefs: renderPrefs,
      renderPrefsGiven: renderPrefs.isNotEmpty,
      renderQuality: switch (opts['render-quality']) {
        null => null,
        final v => switch (int.tryParse(v)) {
          final n? when n >= 1 && n <= 9 => n,
          _ => throw UsageError('--render-quality wants 1 to 9, got "$v"'),
        },
      },
      aa: switch (opts['aa'] ?? 'game') {
        'game' => null,
        final v when const {'smaa', 'fxaa', 'off'}.contains(v) => v,
        final v => throw UsageError(
          '--aa wants game, smaa, fxaa or off, got "$v"',
        ),
      },
      uiPreload: switch (opts['ui-preload'] ??
          (opts['capture'] == null ? 'on' : 'off')) {
        'on' => true,
        'off' => false,
        final v => throw UsageError('--ui-preload wants on or off, got "$v"'),
      },
      renderScale: switch (double.tryParse(opts['render-scale'] ?? '1')) {
        final v? when v >= 0.25 && v <= 1 => v,
        _ => throw UsageError('--render-scale wants 0.25 to 1'),
      },
      sharedTargets: switch (opts['shared-targets'] ?? 'on') {
        'on' => true,
        'off' => false,
        final v => throw UsageError(
          '--shared-targets wants on or off, got "$v"',
        ),
      },
      retainedDraws: switch (opts['retained'] ?? 'on') {
        'on' => true,
        'off' => false,
        final v => throw UsageError('--retained wants on or off, got "$v"'),
      },
      gcPaced: switch (opts['gc'] ?? 'paced') {
        'paced' => true,
        'vm' => false,
        final v => throw UsageError('--gc wants paced or vm, got "$v"'),
      },
      instancing: switch (opts['instancing'] ?? 'on') {
        'on' => const {'maps'},
        'all' => const {'maps', 'gbuffer', 'colour'},
        'off' => const <String>{},
        final v
            when v
                .split(',')
                .every(
                  (p) => const {'maps', 'gbuffer', 'colour'}.contains(p),
                ) =>
          v.split(',').toSet(),
        final v => throw UsageError(
          '--instancing wants on, all, off or a list of maps, gbuffer, colour; '
          'got "$v"',
        ),
      },
      autopilotPad: opts['autopilot'] == 'pad',
      inputDeviceGiven: opts['input-device'] != null,
      inputDevice: switch (InputDevice.parse(opts['input-device'] ?? 'auto')) {
        final d? => d,
        null => throw UsageError(
          '--input-device wants auto, kbm, pad or pad:<name or number>, '
          'got "${opts['input-device']}"',
        ),
      },
      pad: switch (opts['pad'] ?? (background ? 'off' : 'on')) {
        'on' => true,
        'off' => false,
        final v => throw UsageError('--pad wants on or off, got "$v"'),
      },
      glowMaskOverPrepass: switch (opts['glow-mask'] ?? 'prepass') {
        'prepass' => true,
        'own' => false,
        final v => throw UsageError(
          '--glow-mask wants prepass or own, got "$v"',
        ),
      },
    );
  }
}

/// The input device kinds: [auto] as the exe, [kbm] keyboard and mouse,
/// [pad] one controller.
enum InputKind { auto, kbm, pad }

/// The launcher's Input choice: a kind, and for a controller which one —
/// a known pad ([pad], the launcher's list) or a command line's name or
/// number ([match]); neither: any pad.
class InputDevice {
  const InputDevice(this.kind, {this.pad, this.match});

  static const auto = InputDevice(InputKind.auto);
  static const kbm = InputDevice(InputKind.kbm);

  final InputKind kind;
  final PadDevice? pad;
  final String? match;

  /// `auto`, `kbm`, `pad`, `pad:<name or number>`; null otherwise.
  static InputDevice? parse(String s) => switch (s) {
    'auto' => auto,
    'kbm' => kbm,
    'pad' => const InputDevice(InputKind.pad),
    _ when s.startsWith('pad:') && s.length > 4 => InputDevice(
      InputKind.pad,
      match: s.substring(4),
    ),
    _ => null,
  };

  /// The pad among [devices] this choice plays with: the known pad (by its
  /// GUID and place, else the first of its name), the named or numbered
  /// one, or for a bare `pad` null (any); null too while it isn't there.
  PadDevice? resolve(List<PadDevice> devices) {
    if (kind != InputKind.pad) return null;
    if (pad case final p?) {
      if (devices.contains(p)) return p;
      for (final d in devices) {
        if (d.name == p.name) return d;
      }
      return null;
    }
    final m = match;
    if (m == null) return null;
    if (int.tryParse(m) case final n? when n >= 1 && n <= devices.length) {
      return devices[n - 1];
    }
    for (final d in devices) {
      if (d.name.toLowerCase() == m.toLowerCase()) return d;
    }
    for (final d in devices) {
      if (d.name.toLowerCase().contains(m.toLowerCase())) return d;
    }
    return null;
  }

  /// Whether the player reads only one pad (a named, numbered or known one).
  bool get specific => kind == InputKind.pad && (pad != null || match != null);

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    if (pad case final p?)
      'pad': {'uuid': p.uuid, 'nth': p.nth, 'name': p.name},
    'match': ?match,
  };

  static InputDevice fromJson(Object? j) {
    if (j is! Map) return auto;
    final kind = InputKind.values.where((k) => k.name == j['kind']).firstOrNull;
    if (kind == null) return auto;
    final p = j['pad'];
    return InputDevice(
      kind,
      pad: p is Map && p['uuid'] is String
          ? PadDevice(
              uuid: p['uuid'] as String,
              nth: (p['nth'] as num?)?.toInt() ?? 0,
              name: '${p['name'] ?? ''}',
            )
          : null,
      match: j['match'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is InputDevice &&
      other.kind == kind &&
      other.pad == pad &&
      other.match == match;

  @override
  int get hashCode => Object.hash(kind, pad, match);
}

/// `--snapshots`' value (real time: on, a capture: read).
String _snapshots(Map<String, String> opts) =>
    switch (opts['snapshots'] ?? (opts['capture'] == null ? 'on' : 'read')) {
      final v when const {'on', 'off', 'read', 'write'}.contains(v) => v,
      final v => throw UsageError(
        '--snapshots wants on, off, read or write, got "$v"',
      ),
    };
