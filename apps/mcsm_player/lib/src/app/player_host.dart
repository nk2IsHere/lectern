// The real-time player's host: opens the session, fast-forwards to --start-at, and
// rebuilds it for "Restart at" — the debug state (speed, tracer) outlives
// the sessions.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:mcsm_game/mcsm_game.dart'
    show DebugMenuEntry, FlagOp, InputReplay;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_pad/prismarine_pad.dart' show HostPads;

import 'debug/debug_state.dart';
import 'debug/fast_forward.dart';
import 'debug/profiler.dart';
import 'debug/saves.dart';
import 'launch/args.dart';
import 'launch/launcher.dart';
import 'launch/launcher_settings.dart';
import 'launch/season_store.dart';
import 'realtime/realtime_mode.dart';
import 'session/session.dart';

class PlayerHost extends StatefulWidget {
  const PlayerHost(this.args, {super.key, required this.log});
  final PlayerArgs args;
  final void Function(String) log;

  @override
  State<PlayerHost> createState() => _PlayerHostState();
}

class _PlayerHostState extends State<PlayerHost> {
  final debug = DebugState();

  /// The host's game pads, kept across sessions: read unless `--pad=off`
  /// or the input mode is keyboard and mouse.
  HostPads? _hostPads;
  HostPads? get _pads =>
      widget.args.readPads ? (_hostPads ??= HostPads()) : null;

  /// Redraws the launcher each second, so its controller list follows pads
  /// connecting and going away.
  Timer? _devicesTimer;

  @override
  void dispose() {
    _devicesTimer?.cancel();
    // The host going away ends its session (its sim isolate, recording and
    // audio): the app quits through exit(), but a test's teardown only
    // unmounts it, and the next test's session used to load beside a live
    // one.
    unawaited(_session?.close());
    super.dispose();
  }

  /// The launcher's settings (the Input option), kept across launches.
  late final _settings = LauncherSettings(mcsmPath('launcher.json'));
  Session? _session;
  int _generation = 0;
  String _status = 'loading…';

  /// The launcher shows (a plain real-time start, or the panel's way back).
  bool _launcher = false;
  List<(String, String)> _gameSaves = const [];
  List<DebugSave> _debugSaves = const [];
  List<DebugMenuEntry>? _debugMenu;
  int _episode = 1;

  /// Shows the launcher: the recent debug saves at once; the store's game
  /// saves and the shipped debug menu after a frame (a throw-away session).
  void _showLauncher() {
    setState(() {
      _launcher = true;
      _debugSaves = debugSaves(mcsmPath('runs'));
    });
    Future<void>.delayed(const Duration(milliseconds: 50), () {
      if (!mounted || !_launcher) return;
      final d = launcherData(
        widget.args.slice,
        seasonStore(widget.args.saves, widget.args.slice),
      );
      if (!mounted) return;
      setState(() {
        _gameSaves = d.saves;
        _debugMenu = d.debugMenu;
        _episode = d.episode;
      });
    });
  }

  /// Leaves the launcher for a session that starts so.
  void _launch(
    String? startAt, {
    InputReplay? route,
    Map<String, Object?>? start,
    Map<String, Object?>? fallback,
  }) {
    setState(() => _launcher = false);
    _open(
      startAt,
      route: route,
      start: start,
      none: route == null,
      fallback: fallback,
    );
  }

  /// Back to the launcher from a running session (the panel).
  Future<void> _backToLauncher() async {
    final old = _session;
    setState(() => _session = null);
    await old?.close();
    _showLauncher();
  }

  void _log(String m) {
    widget.log(m);
    final t = _session?.runtime.time ?? 0;
    debug.trace(t, m.startsWith('dev:') ? 'dev' : 'player', m);
  }

  /// The slice's golden route, when it exists.
  String? get _golden {
    final g = widget.args.goldenRoute;
    return g != null && File(g).existsSync() ? g : null;
  }

  @override
  void initState() {
    super.initState();
    final a = widget.args;
    // The launcher's saved Input choice, for launcher runs only (scripted,
    // captured and unattended runs keep the command line's, Auto by
    // default, so a saved choice never changes them).
    if (!a.inputDeviceGiven && a.launcher) {
      a.inputDevice = _settings.inputDevice;
    }
    // Its graphics options likewise.
    if (!a.renderPrefsGiven && a.launcher) {
      a.renderPrefs = _settings.renderPrefs;
    }
    if (a.profile case final dir?) debug.profiler = FrameProfiler(dir);
    _devicesTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _launcher) setState(() {});
    });
    if (a.launcher) {
      _launcher = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _showLauncher());
      return;
    }
    // --start-at without a route plays the golden route through the free
    // walks.
    // --load: a debug save — its run's start, replayed to its time.
    if (a.load case final dir?) {
      final save = DebugSave(
        dir,
        jsonDecode(File('$dir/save.json').readAsStringSync())
            as Map<String, Object?>,
      );
      _open('t:${save.t}', route: InputReplay.file(save.route));
      return;
    }
    final golden = a.startAt != null && a.route == null && a.input == null
        ? _golden
        : null;
    _open(a.startAt, script: golden);
  }

  /// A new session along the chosen route ([route] a recording, [script]
  /// an input script, [none] neither; default the command line's),
  /// fast-forwarded to [startAt].
  Future<void> _open(
    String? startAt, {
    InputReplay? route,
    String? script,
    bool none = false,
    Map<String, Object?>? start,
    Map<String, Object?>? fallback,
    bool liveAfter = false,
  }) async {
    final old = _session;
    setState(() {
      _session = null;
      _status = 'loading…';
    });
    await old?.close();
    final s = await Session.open(
      widget.args,
      log: _log,
      route: route,
      script: script,
      noRoute: none,
      start: start,
      startAt: startAt,
    );
    if (startAt != null) {
      final target = FastForwardTarget.parse(startAt);
      setState(() => _status = 'fast-forwarding to $target…');
      final sw = Stopwatch()..start();
      final r = await s.fastForward(
        target,
        onProgress: (t) {
          if (mounted) {
            setState(
              () => _status =
                  'fast-forwarding to $target… ${t.toStringAsFixed(1)} s',
            );
          }
        },
      );
      _log(
        'fast-forward to $target: ${r.reached
            ? 'reached'
            : r.why == 'stalled'
            ? 'stalled — waiting for input (a free walk or a QTE without a route?)'
            : 'stopped (${r.why})'} '
        'at ${s.runtime.time.toStringAsFixed(2)} s, ${r.frames} frames in '
        '${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)} s',
      );
      // A restart along this run's recording plays live from its target
      // (a command-line route plays on to its end).
      if (liveAfter) s.sim.post(const FlagOp('routeEnd', true));
      // A debug save whose route no longer replays (another build): its
      // game save of the moment instead.
      if (!r.reached && fallback != null && mounted) {
        _log('debug save: the route no longer replays; loading its game save');
        return _open(null, none: true, start: fallback);
      }
    }
    if (!mounted) return;
    // The F1 panel's graphics choices are kept as the launcher's (a
    // launcher run's only, as the launcher's own are).
    if (widget.args.launcher) {
      s.onRenderPrefs = (p) => _settings.renderPrefs = p;
    }
    setState(() {
      _session = s;
      _generation++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = _session;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: _launcher
          ? Launcher(
              gameSaves: _gameSaves,
              debugSaves: _debugSaves,
              debugMenu: _debugMenu,
              episode: _episode,
              inputDevice: widget.args.inputDevice,
              pads: _pads == null && !widget.args.pad
                  ? const []
                  : (_hostPads ??= HostPads()).devices(),
              onInputDevice: (d) => setState(() {
                widget.args.inputDevice = d;
                _settings.inputDevice = d;
              }),
              renderPrefs: widget.args.renderPrefs,
              onRenderPref: (key, value) => setState(() {
                final p = {...widget.args.renderPrefs};
                if (value == null) {
                  p.remove(key);
                } else {
                  p[key] = value;
                }
                widget.args.renderPrefs = p;
                _settings.renderPrefs = p;
              }),
              onNewGame: (choices) => _launch(
                null,
                start: {'kind': 'episode', 'choices': ?choices},
              ),
              onContinue: (save) =>
                  _launch(null, start: {'kind': 'continue', 'save': ?save}),
              onDebugSave: (d) => _launch(
                't:${d.t}',
                route: InputReplay.file(d.route),
                fallback: d.fallback,
              ),
              onDebugEntry: (e) => _launch(
                null,
                start: {
                  'kind': 'debug',
                  'script': e.script,
                  'command': ?e.command,
                },
              ),
            )
          : s == null
          // Material: text without it draws Flutter's yellow "missing
          // Material" underline.
          ? Material(
              color: Colors.black,
              child: Center(
                child: Text(
                  _status,
                  style: const TextStyle(color: Colors.white70, fontSize: 16),
                ),
              ),
            )
          : PlayerApp(
              s,
              key: ValueKey(_generation),
              until: widget.args.until,
              recordFrames: widget.args.recordFrames,
              historySeconds: widget.args.historySeconds,
              catchGlitches: widget.args.catchGlitches,
              reviewAt: widget.args.reviewAt,
              panel: widget.args.panel,
              keepTicking: widget.args.background,
              pads: _pads,
              inputDevice: widget.args.inputDevice,
              gcPaced: widget.args.gcPaced,
              gcIdle: widget.args.gcIdle,
              gcCompact: widget.args.gcCompact,
              pace: widget.args.pace,
              log: _log,
              debug: debug,
              golden: _golden,
              onRestart: (target, route) => _open(
                target,
                route: route.replay,
                script: route.script,
                none: route.replay == null && route.script == null,
                start: route.start,
                fallback: route.fallback,
                liveAfter: true,
              ),
              onLauncher: _backToLauncher,
            ),
    );
  }
}
