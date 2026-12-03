// The F1 debug panel: pause/step/speed, dump + screenshot, skip forward / restart
// at a target, the frame graph and the tracer.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:prismarine_debug/prismarine_debug.dart';

import '../launch/graphics_options.dart';
import 'debug_state.dart';
import 'game_info.dart';
import 'saves.dart';

/// What the panel shows of the running game.
class DebugStatus {
  const DebugStatus({
    required this.time,
    required this.frame,
    this.camera,
    this.bottomScene,
    this.busy,
    this.lastDump,
  });
  final double time;
  final int frame;
  final String? camera, bottomScene;

  /// A running fast-forward / restart ("fast-forwarding … 123.4 s").
  final String? busy;
  final String? lastDump;
}

/// The label of a restart's route: `golden`, `this run` or `none`.
String routeLabel(String route) => switch (route) {
  'golden' => 'Golden',
  'this run' => 'This Run',
  _ => 'None',
};

class DebugPanel extends StatefulWidget {
  const DebugPanel({
    super.key,
    required this.state,
    required this.status,
    required this.chores,
    required this.onPause,
    required this.onStep,
    required this.onSpeed,
    required this.onDump,
    this.onRecordFrames,
    this.onReview,
    this.frames,
    required this.onSkip,
    required this.onRestart,
    this.routes = const ['this run', 'none'],
    this.autopilot = false,
    this.onAutopilot,
    this.godMode = false,
    this.onGodMode,
    this.renderQuality,
    this.onRenderQuality,
    this.graphicsPref,
    this.onGraphicsPref,
    this.info = const [],
    this.debugSaves = const [],
    this.gameSaves = const [],
    this.lastSave,
    this.onSaveHere,
    this.onLoadDebug,
    this.onContinue,
    this.onLauncher,
    this.keys =
        'P holds the game. [ moves the held game by one frame. 1 to 8 set '
        'the speed from 1× to 8×. F12 saves a dump. F6 records frames. F1 '
        'opens and closes this panel.',
  });

  /// The line of the developer keys as the player bound them.
  final String keys;

  /// Back to the launcher (new game, saves, the game's debug menu).
  final VoidCallback? onLauncher;

  /// Debug saves of recent runs, newest first.
  final List<DebugSave> debugSaves;

  /// The store's game saves: (bundle, its script and checkpoint).
  final List<(String, String)> gameSaves;
  final String? lastSave;
  final VoidCallback? onSaveHere;
  final void Function(DebugSave save)? onLoadDebug;

  /// Continue from the latest checkpoint (null) or a game save.
  final void Function(String? save)? onContinue;

  /// The game's live state (scenes, chores, agents, scripts, …).
  final List<InfoSection> info;

  /// The struggle/QTE autopilot in real time.
  final bool autopilot;
  final void Function(bool on)? onAutopilot;

  /// God mode (GameSession.godMode): no combat damage, stamina kept, and
  /// the autopilot on (struggles mashed by the game without it).
  final bool godMode;
  final void Function(bool on)? onGodMode;

  /// The prefs' Render Quality (1–9) and the level it gives (0 top, 1 the
  /// lower one): S1 keeps it in its prefs and its menus have no control for
  /// it, so the panel sets it (saved with the prefs, applied at once).
  final ({int pref, int level})? renderQuality;
  final void Function(int value)? onRenderQuality;

  /// The graphics options (GraphicsOptionsView): a key's current choice,
  /// and setting one; null without them (S1).
  final int? Function(String key)? graphicsPref;
  final void Function(String key, int? value)? onGraphicsPref;

  final DebugState state;
  final DebugStatus status;

  /// Chore names for the chore list.
  final List<String> chores;
  final void Function(bool paused) onPause;
  final VoidCallback onStep;
  final void Function(double speed) onSpeed;
  final VoidCallback onDump;

  /// The frame recorder (F6): the next ~2 s of frames and their look
  /// inputs; [frames] is its state line (recording, writing, the folder).
  final VoidCallback? onRecordFrames;

  /// The review (F7): scrub the last seconds of frames and mark an issue.
  final VoidCallback? onReview;
  final String? frames;

  /// Fast-forward from now to the target (`chore:`, `line:`, `t:`).
  final void Function(String target) onSkip;

  /// Rebuild the session and fast-forward to the target along a route
  /// (one of [routes]).
  final void Function(String target, String route) onRestart;

  /// The routes "Restart at" can take: `golden` (the slice's scripted
  /// route through its free walks), `this run` (this run's recording),
  /// `none`.
  final List<String> routes;

  @override
  State<DebugPanel> createState() => _DebugPanelState();
}

class _DebugPanelState extends State<DebugPanel> {
  final _target = TextEditingController();
  final _choreFilter = TextEditingController();
  final _filter = TextEditingController();
  final _infoFilter = TextEditingController();

  String? _error, _chore;
  late String _route = widget.routes.first;

  @override
  void dispose() {
    _target.dispose();
    _choreFilter.dispose();
    _filter.dispose();
    _infoFilter.dispose();
    super.dispose();
  }

  /// A typed line:/t: (or chore:) target.
  String? _checked() {
    final t = _target.text.trim();
    final ok = RegExp(r'^(chore|line|t):.+').hasMatch(t);
    setState(() => _error = ok ? null : 'Type line:<words> or t:<seconds>.');
    return ok ? t : null;
  }

  /// Cutscene and environment chores first, then the rest; each group by
  /// name. Kept until the filter or the list changes: the panel rebuilds
  /// 4 times a second and the slice holds thousands of chores.
  List<String> _chores() {
    final key = (_choreFilter.text, widget.chores);
    if (_choresKey case (
      final f,
      final c,
    ) when f == key.$1 && identical(c, key.$2)) {
      return _choresList;
    }
    _choresKey = key;
    return _choresList = _filterChores();
  }

  (String, List<String>)? _choresKey;
  List<String> _choresList = const [];

  List<String> _filterChores() {
    final words = _choreFilter.text
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    int rank(String c) => c.startsWith('env_') || c.contains('_cs_') ? 0 : 1;
    return [
      for (final c in widget.chores)
        if (words.every(c.toLowerCase().contains)) c,
    ]..sort((a, b) {
      final r = rank(a) - rank(b);
      return r != 0 ? r : a.compareTo(b);
    });
  }

  @override
  Widget build(BuildContext context) => DebugPanelShell(
    samples: widget.state,
    header: _header,
    sections: _sections,
  );

  /// The game's time, frame and rate, its camera and bottom scene and a
  /// running fast-forward.
  List<Widget> _header(BuildContext context, PanelContext panel) {
    final st = widget.status;
    final small = panel.small;
    return [
      Text(
        'Time ${st.time.toStringAsFixed(2)} s · Frame ${st.frame} · '
        '${widget.state.fps.toStringAsFixed(0)} fps',
        style: panel.text.titleSmall,
      ),
      Text(
        'Camera ${st.camera ?? 'none'} · Bottom scene '
        '${st.bottomScene ?? 'none'}',
        style: small,
      ),
      if (st.busy case final b?)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(b, style: small.copyWith(color: Colors.amber)),
        ),
    ];
  }

  List<Widget> _sections(BuildContext context, PanelContext panel) {
    final d = widget.state;
    final st = widget.status;
    final small = panel.small;
    final chores = _chores();
    final busy = st.busy != null;
    final lines = d.filtered(_filter.text);
    return [
      PanelSection(
        'Tracer',
        open: panel.open,
        children: [
          TextField(
            controller: _filter,
            style: small,
            decoration: const InputDecoration(
              isDense: true,
              hintText: 'Show only the events with these words',
            ),
            onChanged: (_) => setState(() {}),
          ),
          SizedBox(
            height: 300,
            child: ListView.builder(
              key: const PageStorageKey('tracerList'),
              reverse: true,
              itemCount: lines.length,
              itemBuilder: (_, i) {
                final l = lines[lines.length - 1 - i];
                return Text(
                  '${l.t.toStringAsFixed(2)} ${l.kind} ${l.text}',
                  style: small.copyWith(color: _kindColor(l.kind)),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                );
              },
            ),
          ),
        ],
      ),
      PanelSection(
        'Skip and Restart',
        open: panel.open,
        children: [
          TextField(
            key: const Key('choreFilter'),
            controller: _choreFilter,
            style: small,
            decoration: const InputDecoration(
              isDense: true,
              hintText: 'Find a chore, an animation of the game, by name',
            ),
            onChanged: (_) => setState(() {}),
          ),
          SizedBox(
            height: 120,
            child: ListView.builder(
              key: const PageStorageKey('choreList'),
              itemCount: chores.length,
              itemExtent: 18,
              itemBuilder: (_, i) {
                final c = chores[i];
                final on = c == _chore;
                return InkWell(
                  onTap: () => setState(() => _chore = c),
                  child: Container(
                    color: on ? const Color(0x402196F3) : null,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      c,
                      style: small.copyWith(
                        color: on ? Colors.lightBlueAccent : null,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                );
              },
            ),
          ),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              FilledButton.tonal(
                onPressed: busy || _chore == null
                    ? null
                    : () => widget.onSkip('chore:$_chore'),
                child: const Text('Skip to Chore'),
              ),
              OutlinedButton(
                onPressed: busy || _chore == null
                    ? null
                    : () => widget.onRestart('chore:$_chore', _route),
                child: const Text('Restart at Chore'),
              ),
              DropdownButton<String>(
                value: _route,
                isDense: true,
                style: small,
                items: [
                  for (final r in widget.routes)
                    DropdownMenuItem(
                      value: r,
                      child: Text('Route: ${routeLabel(r)}'),
                    ),
                ],
                onChanged: (v) => setState(() => _route = v ?? _route),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('otherTarget'),
                  controller: _target,
                  style: small,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Or type line:<words> or t:<seconds>',
                    errorText: _error,
                  ),
                  onSubmitted: (_) {
                    if (_checked() case final t?) widget.onSkip(t);
                  },
                ),
              ),
              TextButton(
                onPressed: busy
                    ? null
                    : () {
                        if (_checked() case final t?) widget.onSkip(t);
                      },
                child: const Text('Skip'),
              ),
              TextButton(
                onPressed: busy
                    ? null
                    : () {
                        if (_checked() case final t?) {
                          widget.onRestart(t, _route);
                        }
                      },
                child: const Text('Restart'),
              ),
            ],
          ),
        ],
      ),
      PanelSection(
        'Controls',
        open: panel.open,
        children: [
          Text(widget.keys, style: small),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              FilledButton.tonal(
                onPressed: () => widget.onPause(!d.paused),
                child: Text(d.paused ? 'Resume' : 'Pause'),
              ),
              OutlinedButton(
                onPressed: d.paused ? widget.onStep : null,
                child: const Text('Step'),
              ),
              OutlinedButton(
                onPressed: widget.onDump,
                child: const Text('Dump (F12)'),
              ),
              OutlinedButton(
                onPressed: widget.onRecordFrames,
                child: const Text('Record Frames (F6)'),
              ),
              OutlinedButton(
                onPressed: widget.onReview,
                child: const Text('Review Last Frames (F7)'),
              ),
            ],
          ),
          Row(
            children: [
              Text('Speed ${d.speed.toStringAsFixed(2)}×', style: small),
              Expanded(
                child: Slider(
                  // Log scale 0.1–8×.
                  value: math.log(d.speed) / math.ln10,
                  min: -1,
                  max: math.log(8) / math.ln10,
                  onChanged: (v) => widget.onSpeed(math.pow(10, v).toDouble()),
                ),
              ),
              TextButton(
                onPressed: () => widget.onSpeed(1),
                child: const Text('1×'),
              ),
            ],
          ),
          Row(
            children: [
              Switch(value: widget.autopilot, onChanged: widget.onAutopilot),
              Expanded(
                child: Text(
                  'Autopilot: plays the quick time events and struggles for '
                  'you.',
                  style: small,
                ),
              ),
            ],
          ),
          Row(
            children: [
              Switch(
                key: const Key('godMode'),
                value: widget.godMode,
                onChanged: widget.onGodMode,
              ),
              Expanded(
                child: Text(
                  'God Mode: no damage in combat and no loss of stamina. '
                  'Also turns on Autopilot.',
                  style: small,
                ),
              ),
            ],
          ),
          if (widget.renderQuality case final rq?)
            Row(
              children: [
                DropdownButton<int>(
                  key: const Key('renderQuality'),
                  value: rq.pref.clamp(1, 9),
                  isDense: true,
                  style: small,
                  items: [
                    for (var v = 9; v >= 1; v--)
                      DropdownMenuItem(value: v, child: Text('$v')),
                  ],
                  onChanged: widget.onRenderQuality == null
                      ? null
                      : (v) {
                          if (v != null) widget.onRenderQuality!(v);
                        },
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Render Quality, the game\'s own setting. 7 to 9 draw at '
                    'the higher level and 1 to 6 at the lower one. In use '
                    'now: ${rq.level == 0 ? 'higher' : 'lower'}.',
                    style: small,
                  ),
                ),
              ],
            ),
          if (widget.graphicsPref case final g?)
            GraphicsOptionsView(
              value: g,
              onChanged: widget.onGraphicsPref,
              dense: true,
            ),
          if (st.lastDump case final p?)
            SelectableText('Dump saved to $p', style: small),
          if (widget.frames case final f?) SelectableText(f, style: small),
        ],
      ),
      _saves(panel, busy),
      if (widget.info.isNotEmpty) _gameState(panel),
    ];
  }

  /// Saves: save here, continue, the debug saves of
  /// recent runs and the store's game saves.
  Widget _saves(PanelContext panel, bool busy) {
    final small = panel.small;
    return PanelSection(
      'Saves',
      open: panel.open,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            FilledButton.tonal(
              onPressed: busy ? null : widget.onSaveHere,
              child: const Text('Save Here (F5)'),
            ),
            OutlinedButton(
              onPressed: busy || widget.onContinue == null
                  ? null
                  : () => widget.onContinue!(null),
              child: const Text('Continue from the Last Checkpoint'),
            ),
            OutlinedButton(
              onPressed: busy ? null : widget.onLauncher,
              child: const Text('Developer Launcher'),
            ),
          ],
        ),
        if (widget.lastSave case final p?)
          SelectableText('Saved to $p', style: small),
        PanelSection(
          'Debug Saves (${widget.debugSaves.length})',
          id: 'saves:debug',
          open: panel.open,
          children: [
            for (final d in widget.debugSaves.take(20))
              _SaveRow(
                label: d.label,
                detail: 'Frame ${d.frame}',
                style: small,
                onLoad: busy || widget.onLoadDebug == null
                    ? null
                    : () => widget.onLoadDebug!(d),
              ),
          ],
        ),
        PanelSection(
          'Game Saves (${widget.gameSaves.length})',
          id: 'saves:game',
          open: panel.open,
          initiallyExpanded: false,
          children: [
            for (final (name, detail) in widget.gameSaves)
              _SaveRow(
                label: name,
                detail: detail,
                style: small,
                onLoad: busy || widget.onContinue == null
                    ? null
                    : () => widget.onContinue!(name),
              ),
          ],
        ),
      ],
    );
  }

  /// The game state: its filter, then one collapsible section per
  /// [InfoSection], filtered by plain words; long lines wrap.
  Widget _gameState(PanelContext panel) {
    final small = panel.small;
    final words = _infoFilter.text
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    return PanelSection(
      'Game State',
      open: panel.open,
      children: [
        TextField(
          key: const Key('infoFilter'),
          controller: _infoFilter,
          style: small,
          decoration: const InputDecoration(
            isDense: true,
            hintText: 'Show only the lines with these words',
          ),
          onChanged: (_) => setState(() {}),
        ),
        for (final sec in widget.info)
          () {
            final lines = [
              for (final l in sec.lines)
                if (words.every(l.toLowerCase().contains)) l,
            ];
            return PanelSection(
              '${sec.title} (${lines.length})',
              id: 'info:${sec.title}',
              open: panel.open,
              initiallyExpanded: false,
              children: [
                // A fixed height (not shrink-wrapped: that lays out every
                // line) and plain Text lines in one SelectionArea (copy
                // still works) keep a 600-agent list cheap to rebuild.
                SizedBox(
                  height: math.min(300, lines.length * 15.0 + 4),
                  child: SelectionArea(
                    child: ListView.builder(
                      key: PageStorageKey('info:${sec.title}:list'),
                      itemCount: lines.length,
                      itemBuilder: (_, i) => Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(lines[i], style: small),
                      ),
                    ),
                  ),
                ),
              ],
            );
          }(),
      ],
    );
  }

  static Color _kindColor(String kind) => switch (kind) {
    'warning' || 'dev' => Colors.orangeAccent,
    'line_start' => Colors.lightGreenAccent,
    'chore_start' || 'chore_end' => Colors.lightBlueAccent,
    'choices' => Colors.amberAccent,
    _ => Colors.white70,
  };
}

/// One save: its label and detail, and Load.
class _SaveRow extends StatelessWidget {
  const _SaveRow({
    required this.label,
    required this.detail,
    required this.style,
    this.onLoad,
  });
  final String label, detail;
  final TextStyle style;
  final VoidCallback? onLoad;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: style),
            Text(detail, style: style.copyWith(color: Colors.white54)),
          ],
        ),
      ),
      TextButton(onPressed: onLoad, child: const Text('Load')),
    ],
  );
}
