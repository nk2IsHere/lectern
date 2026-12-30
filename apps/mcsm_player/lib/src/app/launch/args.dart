import 'dart:convert' show jsonDecode, utf8;
import 'dart:io' show Directory, File, Platform;

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_pad/prismarine_pad.dart' show PadDevice;

import '../debug/free_cam.dart' show freeCameraOf;
import '../developer_options.dart';

/// A bad command line (exit 64).
class UsageError implements Exception {
  UsageError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The command line:
/// `mcsm_player --slice=<dir> [--scene=<name>] [--input=<script.json>] [--seed=<n>] [--capture=<out> --at=t1,t2,…] [--size=WxH] [--until=<s>] [--audio=on|off|mute] [--camera=<ex,ey,ez>:<tx,ty,tz>:<fovY°>] [--start-at=chore:<name>|line:<text>|scene:<adv_x>|t:<s>] [--route=<recording.jsonl|script.json>] [--routes=<dir>] [--autopilot=on|off|pad] [--profile=<dir>] [--background=on] [--start=episode|continue|treehouse] [--choices=random|A|B|save] [--jesse=<n>] [--saves=<dir>|off] [--load=<debug save>] [--record-frames=<t>[:<seconds>][,…]] [--history=<seconds>] [--catch=on|off] [--review-at=<t>[:save]] [--dump-at=<t>] [--shot-at=<t>[,<t>…]] [--shot-scale=<n>|display|frame] [--panel=on|off] [--sim=inline|isolate] [--plan-build=isolate|inline] [--preload=on|off] [--mixer=native|dart] [--prewarm=on|off] [--window=WxH] [--render-quality=<1-9>] [--gc=paced|vm] [--gc-idle=<min MB>:<max MB>|off] [--gc-compact=<MB>|off] [--pace=auto|display|<2-4>] [--snapshots=on|off|read|write] [--new-gen=<MB>] [--pad=on|off] [--input-device=auto|kbm|pad[:<name or number>]] [--launcher] [--menu] [--menu-press=<id>[,<id>…]] [--gc-rounds=<MB>:<percent>|off] [--diagnostics=on|off] [--mods=on|off]`.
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
    this.camera,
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
    this.jesse,
    this.saves,
    this.load,
    this.recordFrames = const [],
    this.historySeconds = 3,
    this.catchGlitches = false,
    this.reviewAt,
    this.freeCamera,
    this.dumpAt,
    this.shotAt = const [],
    this.shotScale = 1,
    this.panel = false,
    this.sim = 'inline',
    this.planBuild = 'inline',
    this.preload = true,
    this.snapshotRead = true,
    this.snapshotWrite = true,
    this.snapshotWriteAsked = false,
    this.prewarm = false,
    this.gcPaced = true,
    this.gcIdle = (16, 48),
    this.gcCompact = 256,
    this.gcRounds = (64, 95),
    this.pace,
    this.audioMuted = false,
    this.mixer = 'native',
    this.renderQuality,
    Map<String, String>? renderPrefs,
    this.renderPrefsGiven = false,
    this.pad = true,
    this.autopilotPad = false,
    this.inputDeviceGiven = false,
    this.inputDevice = InputDevice.auto,
    this.launcherAsked = false,
    this.menuAsked = false,
    this.menuPress = const [],
    this.diagnosticsAsked,
    this.modsAsked,
    this.sliceGiven = false,
  }) : renderPrefs = renderPrefs ?? {};

  /// `--launcher` makes a plain start open the developer launcher on the
  /// slice in place of the main menu.
  final bool launcherAsked;

  /// `--menu` makes a start open the main menu even with `--slice`.
  final bool menuAsked;

  /// `--menu-press=<id>[,<id>…]`: the main menu presses the button of each
  /// id in turn, a second apart once the seasons' texts are read, and saves
  /// the picture of each page before its press under `runs/menu-<stamp>/`,
  /// for unattended checks of the menu. Steps such as `back`, `up`,
  /// `debug:<script>[:<n>]`, `device:pad`, `prompts:<style>` and
  /// `pad+:<guid>:<name>` act as player.md's command line lists.
  /// `MCSM_MENU_PRESS_MS` sets the time between presses in milliseconds,
  /// 1000 by default. `MCSM_MENU_SHOTS=<n>` saves the picture before every
  /// n-th press only, and 0 saves none.
  final List<String> menuPress;

  /// `--diagnostics=on|off`, null when the command line does not give it.
  final bool? diagnosticsAsked;

  /// `--mods=on|off`, null when the command line does not give it.
  final bool? modsAsked;

  /// The folder of the player's mods, or null for a run without them. By
  /// default the mods count in a start by the player ([plainStart]) and not
  /// in a run with a route, a capture or nobody at the screen.
  String? get modsRoot => modsAsked ?? plainStart ? playerModsDir() : null;

  /// True when the developer tools are on: always in a developer's run, in
  /// a run that the main menu started while Enable Developer Options is on.
  bool get developerOptions => !menu || developerOptionsOn(renderPrefs);

  /// True when the run keeps its record for diagnosis. The record is the run
  /// folder with its trace, events and route, the snapshot shadow, the F7
  /// review's frame history and the frame gaps of the end report. A
  /// developer's run keeps it, as does a run that asks for a tool that
  /// writes into the run folder. A run that the main menu started keeps it
  /// only while Enable Developer Options is on. `--diagnostics` decides over
  /// both.
  bool get diagnostics =>
      diagnosticsAsked ??
      (!menu ||
          developerOptionsOn(renderPrefs) ||
          shotAt.isNotEmpty ||
          recordFrames.isNotEmpty ||
          reviewAt != null ||
          dumpAt != null ||
          catchGlitches);

  /// `--slice` was on the command line.
  final bool sliceGiven;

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
  /// left out follows the render size. `--render-scale=<0.25-1>` is short
  /// for the "Render - Scale" pref (the 3D view worked out at that fraction
  /// of its size; the UI scenes stay at the window's pixels).
  Map<String, String> renderPrefs;

  /// `--render-pref` was on the command line (it beats the launcher's).
  final bool renderPrefsGiven;

  /// `--mixer=native|dart`: the
  /// audio renders in the native mixer (default: off the Dart heap, in the
  /// output device's callback in real time) or in mcsm_audio's Dart engine
  /// (the reference). Both render the same bits.
  final String mixer;

  /// `--prewarm=on|off`: the renderer makes a scene ready (its draws'
  /// pipelines and resources) when the game adds it, over the frames before
  /// its switch, rather than on each draw's first use in play. Real time's
  /// default is on, a capture's off (its frames are the same either way).
  final bool prewarm;

  /// `--gc=paced` (the default): the Dart VM runs no idle-time collections
  /// (frames run at its normal thresholds; idle time is let through only
  /// while GPU memory awaiting finalization grows: gc_pacing.dart);
  /// `--gc=vm` leaves it to the VM's own policy.
  final bool gcPaced;

  /// `--gc-idle=MIN:MAX` (MB, default 16:48; `off`): with `--gc=paced` on
  /// an engine that has it, a young collection at the frame's idle point
  /// once new space holds MIN and the VM expects it to fit the time left,
  /// or holds MAX (gc_pacing.dart). MAX stays below the new space's 64 MB,
  /// where the VM collects inside a frame. Null: none.
  final (int, int)? gcIdle;

  /// `--gc-compact=<MB>|off` (default 256): on an engine that has it, a
  /// scene switch's hold compacts the VM's old space once its capacity grew
  /// this much past what the last compaction left (gc_pacing.dart
  /// `switchHold`). Null: never.
  final int? gcCompact;

  /// `--gc-rounds=<MB>:<percent>|off` (default 16:95): on an engine with
  /// the evacuation call, the old space is compacted in rounds at the idle
  /// points in place of the switch's hold. Each round moves up to this many
  /// MB out of pages at most this full, once the capacity grew by
  /// `--gc-compact` (gc_pacing.dart). Null: the hold compacts.
  final (int, int)? gcRounds;

  /// `--pace=auto|display|<2-4>`: the game steps on every display frame
  /// (`display`, 1), on every n-th, or (`auto`, the default, null) at the
  /// fastest of those rates the scene holds evenly (frame_pace.dart). A
  /// route's replay steps every display frame unless a number is given.
  final int? pace;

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

  /// `--plan-build`: where S2's frame plan is built — `isolate` (the S2
  /// build isolate, the default with an isolate sim) or `inline` (the UI
  /// isolate; always with an inline sim, whose texts resolve live).
  final String planBuild;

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

  /// `--free-camera=<x,y,z,qx,qy,qz,qw>`: a capture from the free camera's place.
  final List<double>? freeCamera;

  /// `--dump-at=<t>`: the sim writes an F12-like dump (state and route, no
  /// screenshot) under the run directory at the frame that reaches t, e.g.
  /// to check a route's replay against a reported dump (real time).
  final double? dumpAt;

  /// `--shot-at=<t>[,<t>…]`: the player writes an F12 dump, its screenshot
  /// with the UI layer, at the frame that reaches the first t, and the
  /// screenshot of the frame that reaches each t as `shots/<time>.png` under
  /// the run (real time).
  final List<double> shotAt;

  /// `--shot-scale=<n>|display|frame`: the shots' pixels per logical pixel,
  /// 1 by default. `display` takes the window's own pixel ratio, which gives
  /// the 3D view at the size it renders in a live run. `frame` gives the 3D
  /// view at the size of a replayed route's window, which the frame renders
  /// at. Null is `display` and 0 is `frame`.
  final double? shotScale;

  /// The user store on disk (`--saves`): real time
  /// defaults to `<data>/saves/default`, captures to none; `off` is none
  /// (the store lives in memory).
  final String? saves;

  /// A debug save to open (`--load=<runs/…/saves/n>`): its run's
  /// start, fast-forwarded to its time along its route.
  final String? load;

  /// Whether the run opens the main menu, as a plain start without
  /// `--slice` or `--launcher` does, or any start with `--menu` that is not
  /// a capture, a load or a replay.
  bool get menu =>
      !launcherAsked &&
      (menuAsked
          ? capture == null && load == null && route == null
          : plainStart && !sliceGiven);

  /// Whether the run opens the launcher (new game, the game's saves, debug
  /// saves, the shipped debug menu), as a plain start does that does not
  /// open the main menu.
  bool get launcher => plainStart && !menu;

  /// A plain real-time start with nothing chosen on the command line. It
  /// opens the main menu or the launcher and keeps their choices.
  bool get plainStart =>
      capture == null &&
      !background &&
      start == null &&
      load == null &&
      startAt == null &&
      route == null &&
      input == null;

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

  /// A new game's Jesse (`--jesse`), the new playthrough's Player Choice:
  /// 1 to 6 in S1 and 1 to 12 in S2, the female looks first. Null keeps the
  /// save slot's own.
  final int? jesse;

  /// The slice played and its first scene. The main menu sets them for the
  /// episode it starts.
  String slice, scene;

  /// Capture mode's output directory; null for real time.
  final String? capture;

  /// Capture times in runtime seconds, sorted, unique.
  final List<double> at;
  final int width, height;

  /// Stop after this many seconds (default: when the driver ends).
  final double? until;

  /// Play (real time) or render (capture: `audio.wav`) the audio.
  final bool audio;

  /// A debug view instead of the runtime's camera: eye and target in the
  /// Telltale world frame, vertical field of view in degrees (e.g. a sun
  /// check); null: the scene's cameras.
  final ({List<double> eye, List<double> target, double fovDegrees})? camera;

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

  /// `--background=on`: an unattended run; the window never
  /// takes focus, and frames are kept coming when the OS stops sending them.
  final bool background;

  /// The golden routes (`<scene>.json`: input scripts that play a slice
  /// through its free walks); the repository's tool/routes by default.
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
  /// `MCSM_BACKGROUND=1`, which the gate sets, makes a run unattended like
  /// `--background=on`, which `--background=off` overrides. [note] receives
  /// the line that says which slice plays in place of a route's slice from
  /// another computer.
  static PlayerArgs parse(
    List<String> argv, {
    Map<String, String> env = const {},
    void Function(String line)? note,
  }) {
    final opts = <String, String>{};
    final renderPrefs = <String, String>{};
    for (final a in argv) {
      if (a == '--launcher' || a == '--menu') {
        opts[a.substring(2)] = 'on';
        continue;
      }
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
        'camera',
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
        'launcher',
        'menu',
        'menu-press',
        'diagnostics',
        'mods',
        // Read by main, which starts the programs of mods.
        'mods-inside',
        'start',
        'choices',
        'jesse',
        'saves',
        'load',
        'record-frames',
        'history',
        'catch',
        'review-at',
        'free-camera',
        'dump-at',
        'shot-at',
        'shot-scale',
        'panel',
        'sim',
        'plan-build',
        'preload',
        'snapshots',
        'mixer',
        'prewarm',
        'gc',
        'gc-idle',
        'gc-compact',
        'gc-rounds',
        'pace',
        'render-scale',
        'render-quality',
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
    // A `--render-pref` of the same key wins.
    if (opts['render-scale'] case final v?) {
      final scale = double.tryParse(v);
      if (scale == null || scale < 0.25 || scale > 1) {
        throw UsageError('--render-scale wants 0.25 to 1');
      }
      // RenderPrefs.renderScaleKey, in percent.
      renderPrefs.putIfAbsent(
        'Render - Scale',
        () => '${(scale * 100).round()}',
      );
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
    // Without --slice a recorded route plays on the slice its header names
    // (resolveSlice finds an old layout's path and an overlay of another
    // computer in this game folder), and anything else on the first season's base, as a
    // plain `prismarine run` in the repository starts it.
    final String slice;
    try {
      slice = resolveSlice(
        opts['slice'] ??
            _routeSlice(opts['route']) ??
            convertedSlice(
              gameDeclarations().playableNamed(
                gameDeclarations().seasons.first.base,
              ),
            ),
        note: note,
      );
    } on NotPlayable catch (e) {
      throw UsageError('--slice: ${e.message}');
    } on StateError {
      throw UsageError('--slice is required outside the mcsm repository');
    }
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
      opts['routes'] ?? _defaultRoutes(),
      switch (opts['autopilot'] ?? 'off') {
        'on' || 'pad' => true,
        'off' => false,
        final v => throw UsageError(
          '--autopilot wants on, off or pad, got "$v"',
        ),
      },
      profile: opts['profile'],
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
      jesse: switch (opts['jesse']) {
        null => null,
        final v when (int.tryParse(v) ?? 0) > 0 => int.parse(v),
        final v => throw UsageError(
          '--jesse wants a Player Choice from 1 to 12, got "$v"',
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
      freeCamera: freeCameraOf(opts['free-camera']),
      dumpAt: switch (opts['dump-at']) {
        null => null,
        final t => num(t, '--dump-at'),
      },
      shotAt: [
        for (final t in (opts['shot-at'] ?? '').split(','))
          if (t.isNotEmpty) num(t, '--shot-at'),
      ]..sort(),
      shotScale: switch (opts['shot-scale'] ?? '1') {
        'display' => null,
        'frame' => 0,
        final v => num(v, '--shot-scale'),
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
      planBuild: switch (opts['plan-build'] ??
          opts['sim'] ??
          (opts['capture'] == null ? 'isolate' : 'inline')) {
        final v when v == 'inline' || v == 'isolate' => v,
        final v => throw UsageError(
          '--plan-build wants inline or isolate, got "$v"',
        ),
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
      gcPaced: switch (opts['gc'] ?? 'paced') {
        'paced' => true,
        'vm' => false,
        final v => throw UsageError('--gc wants paced or vm, got "$v"'),
      },
      gcIdle: _gcIdle(opts['gc-idle']),
      gcCompact: switch (opts['gc-compact']) {
        null => 256,
        'off' => null,
        final v => switch (int.tryParse(v)) {
          final n? when n >= 0 => n,
          _ => throw UsageError('--gc-compact wants <MB> or off, got "$v"'),
        },
      },
      gcRounds: _gcRounds(opts['gc-rounds']),
      pace: _pace(opts['pace']),
      autopilotPad: opts['autopilot'] == 'pad',
      inputDeviceGiven: opts['input-device'] != null,
      launcherAsked: opts['launcher'] == 'on',
      menuAsked: opts['menu'] == 'on',
      menuPress: [
        for (final id in (opts['menu-press'] ?? '').split(','))
          if (id.isNotEmpty) id,
      ],
      sliceGiven: opts['slice'] != null,
      diagnosticsAsked: switch (opts['diagnostics']) {
        null => null,
        'on' => true,
        'off' => false,
        final v => throw UsageError('--diagnostics wants on or off, got "$v"'),
      },
      modsAsked: switch (opts['mods']) {
        null => null,
        'on' => true,
        'off' => false,
        final v => throw UsageError('--mods wants on or off, got "$v"'),
      },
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
/// The snapshots of a run: on by default, read only for a capture and off
/// in a release, which holds no snapshot shadow.
String _snapshots(Map<String, String> opts) => switch (opts['snapshots'] ??
    (McsmRelease.current != null
        ? 'off'
        : opts['capture'] == null
        ? 'on'
        : 'read')) {
  final v when const {'on', 'off', 'read', 'write'}.contains(v) => v,
  final v => throw UsageError(
    '--snapshots wants on, off, read or write, got "$v"',
  ),
};

int? _pace(String? v) => switch (v) {
  null || 'auto' => null,
  'display' => 1,
  '2' => 2,
  '3' => 3,
  '4' => 4,
  _ => throw UsageError('--pace wants auto, display or 2 to 4, got "$v"'),
};

(int, int)? _gcIdle(String? v) {
  if (v == null) return (16, 48);
  if (v == 'off') return null;
  final m = RegExp(r'^(\d+):(\d+)$').firstMatch(v);
  final lo = int.tryParse(m?[1] ?? ''), hi = int.tryParse(m?[2] ?? '');
  if (lo == null || hi == null || lo > hi) {
    throw UsageError('--gc-idle wants <min MB>:<max MB> or off, got "$v"');
  }
  return (lo, hi);
}

(int, int)? _gcRounds(String? v) {
  if (v == null) return (16, 95);
  if (v == 'off') return null;
  final m = RegExp(r'^(\d+):(\d+)$').firstMatch(v);
  final mb = int.tryParse(m?[1] ?? ''), pc = int.tryParse(m?[2] ?? '');
  if (mb == null || pc == null || mb == 0 || pc > 100) {
    throw UsageError('--gc-rounds wants <MB>:<percent> or off, got "$v"');
  }
  return (mb, pc);
}

/// The player's recorded routes in the repository, which the launcher lists
/// when no --routes is given, or null outside the repository.
String? _defaultRoutes() {
  final repo = mcsmRepo();
  if (repo == null) return null;
  final dir = '$repo/apps/mcsm_player/tool/routes';
  return Directory(dir).existsSync() ? dir : null;
}

/// The slice that the recorded route [route] names in its header (its first
/// line, as the player writes it), or null for none or for an input script.
String? _routeSlice(String? route) => switch (routeHeader(route)?['slice']) {
  final String s => s,
  _ => null,
};

/// The header of the recorded route [route] (its first line, as the player
/// writes it), or null for none, a missing file or an input script.
Map<String, Object?>? routeHeader(String? route) {
  if (route == null || !route.endsWith('.jsonl')) return null;
  final f = File(route);
  if (!f.existsSync()) return null;
  final first = f.openSync();
  try {
    final head = <int>[];
    for (
      var b = first.readByteSync();
      b >= 0 && b != 10;
      b = first.readByteSync()
    ) {
      head.add(b);
    }
    final j = jsonDecode(utf8.decode(head));
    return j is Map<String, Object?> ? j : null;
  } on FormatException {
    return null;
  } finally {
    first.closeSync();
  }
}
