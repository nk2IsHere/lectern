// The real-time player's host (docs/superpowers/specs/2026-10-13-player-debug-
// tools-design.md R7): opens the session, fast-forwards to --start-at, and
// rebuilds it for "Restart at" — the debug state (speed, tracer) outlives
// the sessions.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:mcsm_game/mcsm_game.dart' show InputReplay;

import 'args.dart';
import 'debug/debug_state.dart';
import 'debug/fast_forward.dart';
import 'debug/profiler.dart';
import 'debug/saves.dart';
import 'realtime_mode.dart';
import 'session.dart';

class PlayerHost extends StatefulWidget {
  const PlayerHost(this.args, {super.key, required this.log});
  final PlayerArgs args;
  final void Function(String) log;

  @override
  State<PlayerHost> createState() => _PlayerHostState();
}

class _PlayerHostState extends State<PlayerHost> {
  final debug = DebugState();
  Session? _session;
  int _generation = 0;
  String _status = 'loading…';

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
    if (a.profile case final dir?) debug.profiler = FrameProfiler(dir);
    // --start-at without a route plays the golden route through the free
    // walks.
    // --load: a debug save — its run's start, replayed to its time (save/
    // load spec R4).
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
    }
    if (!mounted) return;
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
      home: s == null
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
              keepTicking: widget.args.background,
              log: _log,
              debug: debug,
              golden: _golden,
              onRestart: (target, route) => _open(
                target,
                route: route.replay,
                script: route.script,
                none: route.replay == null && route.script == null,
                start: route.start,
              ),
            ),
    );
  }
}
