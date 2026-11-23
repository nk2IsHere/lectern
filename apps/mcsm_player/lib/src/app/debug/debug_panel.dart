// The F1 debug panel: pause/step/speed, dump + screenshot, skip forward / restart
// at a target, the frame graph and the tracer.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../launch/graphics_options.dart';
import 'debug_state.dart';
import 'game_info.dart';
import 'profiler.dart' show UiWork;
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
    this.keepVerbGaps = false,
    this.onKeepVerbGaps,
    this.info = const [],
    this.debugSaves = const [],
    this.gameSaves = const [],
    this.lastSave,
    this.onSaveHere,
    this.onLoadDebug,
    this.onContinue,
    this.onLauncher,
  });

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

  /// The player option "keep the selection in verb gaps" (off by default:
  /// the exe drops the reticle's selection between two verbs), kept in the
  /// game's prefs.
  final bool keepVerbGaps;
  final void Function(bool on)? onKeepVerbGaps;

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

  /// Sections' open state by id (kept here: a PageStorage entry would share
  /// its id with the text fields' scroll offsets inside the section).
  final _open = <String, bool>{};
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
    setState(() => _error = ok ? null : 'line:<text> or t:<seconds>');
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

  /// Frames per second over the last 60 frames' wall time.
  static double _fps(DebugState d) {
    final f = d.frames.toList();
    final last = f.skip(math.max(0, f.length - 60)).where((s) => s.dt > 0);
    if (last.isEmpty) return 0;
    final mean = last.map((s) => s.dt).reduce((a, b) => a + b) / last.length;
    return mean > 0 ? 1 / mean : 0;
  }

  @override
  Widget build(BuildContext context) {
    // The panel's own build (`panel.build`; its layout and paint are
    // Flutter's, untimed).
    final sw = Stopwatch()..start();
    final w = _build(context);
    final ms = sw.elapsedMicroseconds / 1000;
    UiWork.add(ms);
    widget.state.profiler?.add('panel.build', ms);
    widget.state.openFrame?.add('panel.build', ms);
    return w;
  }

  Widget _build(BuildContext context) {
    final d = widget.state;
    final st = widget.status;
    final text = Theme.of(context).textTheme;
    final small = text.bodySmall!.copyWith(fontSize: 11);
    final chores = _chores();
    final busy = st.busy != null;
    final lines = d.filtered(_filter.text);
    return Material(
      color: const Color(0xF0181A1F),
      child: Padding(
        padding: const EdgeInsets.all(10),
        // Scrolls as a whole, so it fits any window height.
        child: ListView(
          children: [
            Text(
              't ${st.time.toStringAsFixed(2)} s · frame ${st.frame} · '
              '${_fps(d).toStringAsFixed(0)} fps',
              style: text.titleSmall,
            ),
            Text(
              'camera ${st.camera ?? '-'} · bottom ${st.bottomScene ?? '-'}',
              style: small,
            ),
            if (st.busy case final b?)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(b, style: small.copyWith(color: Colors.amber)),
              ),
            _Section(
              'Frame graph',
              open: _open,
              children: [
                FrameGraph(d, style: small),
                const SizedBox(height: 4),
                // Means over the last 60 frames (rebuilt with the panel).
                Wrap(
                  spacing: 8,
                  children: [
                    for (final g in FrameGroup.values)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(width: 8, height: 8, color: groupColor(g)),
                          const SizedBox(width: 3),
                          Text(
                            '${g.label} ${_avg(d, g).toStringAsFixed(1)}',
                            style: small,
                          ),
                        ],
                      ),
                    Text(
                      'raster ${_avgRaster(d).toStringAsFixed(1)} ms',
                      style: small,
                    ),
                  ],
                ),
              ],
            ),
            _Section(
              'Tracer',
              open: _open,
              children: [
                TextField(
                  controller: _filter,
                  style: small,
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'filter the tracer (words, any case)',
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
            _Section(
              'Skip / restart',
              open: _open,
              children: [
                TextField(
                  key: const Key('choreFilter'),
                  controller: _choreFilter,
                  style: small,
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'find a chore (words, any case)',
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
                      child: const Text('Skip to chore'),
                    ),
                    OutlinedButton(
                      onPressed: busy || _chore == null
                          ? null
                          : () => widget.onRestart('chore:$_chore', _route),
                      child: const Text('Restart at chore'),
                    ),
                    DropdownButton<String>(
                      value: _route,
                      isDense: true,
                      style: small,
                      items: [
                        for (final r in widget.routes)
                          DropdownMenuItem(value: r, child: Text('route: $r')),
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
                          hintText: 'or line:<text> · t:<seconds>',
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
            _Section(
              'Controls',
              open: _open,
              children: [
                Text(
                  'P pause · [ step · 1–8 speed n× · F12 dump · F6 record '
                  'frames · F1 panel',
                  style: small,
                ),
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
                      child: const Text('Record frames (F6)'),
                    ),
                    OutlinedButton(
                      onPressed: widget.onReview,
                      child: const Text('Review last frames (F7)'),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Text('speed ${d.speed.toStringAsFixed(2)}×', style: small),
                    Expanded(
                      child: Slider(
                        // Log scale 0.1–8×.
                        value: math.log(d.speed) / math.ln10,
                        min: -1,
                        max: math.log(8) / math.ln10,
                        onChanged: (v) =>
                            widget.onSpeed(math.pow(10, v).toDouble()),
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
                    Switch(
                      value: widget.autopilot,
                      onChanged: widget.onAutopilot,
                    ),
                    Expanded(
                      child: Text(
                        'autopilot: QTEs and struggles',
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
                        'god mode: no combat damage or stamina loss; '
                        'struggles and QTEs by the autopilot',
                        style: small,
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Switch(
                      key: const Key('keepVerbGaps'),
                      value: widget.keepVerbGaps,
                      onChanged: widget.onKeepVerbGaps,
                    ),
                    Expanded(
                      child: Text(
                        'keep the selection between two verbs (the game '
                        'drops it there)',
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
                          'Render Quality (prefs; 7–9 top, 1–6 lower): '
                          '${rq.level == 0 ? 'top' : 'lower'}',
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
                  SelectableText('dump: $p', style: small),
                if (widget.frames case final f?)
                  SelectableText(f, style: small),
              ],
            ),
            _saves(small, busy),
            if (widget.info.isNotEmpty) _gameState(small),
          ],
        ),
      ),
    );
  }

  /// Saves: save here, continue, the debug saves of
  /// recent runs and the store's game saves.
  Widget _saves(TextStyle small, bool busy) => _Section(
    'Saves',
    open: _open,
    children: [
      Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          FilledButton.tonal(
            onPressed: busy ? null : widget.onSaveHere,
            child: const Text('Save here (F5)'),
          ),
          OutlinedButton(
            onPressed: busy || widget.onContinue == null
                ? null
                : () => widget.onContinue!(null),
            child: const Text('Continue (latest checkpoint)'),
          ),
          OutlinedButton(
            onPressed: busy ? null : widget.onLauncher,
            child: const Text('Launcher'),
          ),
        ],
      ),
      if (widget.lastSave case final p?)
        SelectableText('saved: $p', style: small),
      _Section(
        'Debug saves (${widget.debugSaves.length})',
        id: 'saves:debug',
        open: _open,
        children: [
          for (final d in widget.debugSaves.take(20))
            _SaveRow(
              label: d.label,
              detail: 'frame ${d.frame}',
              style: small,
              onLoad: busy || widget.onLoadDebug == null
                  ? null
                  : () => widget.onLoadDebug!(d),
            ),
        ],
      ),
      _Section(
        'Game saves (${widget.gameSaves.length})',
        id: 'saves:game',
        open: _open,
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

  /// The game state: its filter, then one collapsible section per
  /// [InfoSection], filtered by plain words; long lines wrap.
  Widget _gameState(TextStyle small) {
    final words = _infoFilter.text
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    return _Section(
      'Game state',
      open: _open,
      children: [
        TextField(
          key: const Key('infoFilter'),
          controller: _infoFilter,
          style: small,
          decoration: const InputDecoration(
            isDense: true,
            hintText: 'filter the game state (words, any case)',
          ),
          onChanged: (_) => setState(() {}),
        ),
        for (final sec in widget.info)
          () {
            final lines = [
              for (final l in sec.lines)
                if (words.every(l.toLowerCase().contains)) l,
            ];
            return _Section(
              '${sec.title} (${lines.length})',
              id: 'info:${sec.title}',
              open: _open,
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

  static double _avg(DebugState d, FrameGroup g) {
    final f = d.frames.toList();
    final last = f.skip(math.max(0, f.length - 60));
    if (last.isEmpty) return 0;
    return last.map((s) => s.ms[g.index]).reduce((a, b) => a + b) / last.length;
  }

  static double _avgRaster(DebugState d) {
    final f = d.frames.toList();
    final last = f.skip(math.max(0, f.length - 60));
    if (last.isEmpty) return 0;
    return last.map((s) => s.raster).reduce((a, b) => a + b) / last.length;
  }

  static Color _kindColor(String kind) => switch (kind) {
    'warning' || 'dev' => Colors.orangeAccent,
    'line_start' => Colors.lightGreenAccent,
    'chore_start' || 'chore_end' => Colors.lightBlueAccent,
    'choices' => Colors.amberAccent,
    _ => Colors.white70,
  };
}

Color groupColor(FrameGroup g) => switch (g) {
  FrameGroup.input => const Color(0xFF8E44AD),
  FrameGroup.scenes => const Color(0xFF2980B9),
  FrameGroup.scripts => const Color(0xFF27AE60),
  FrameGroup.chores => const Color(0xFF16A085),
  FrameGroup.gameOther => const Color(0xFF7F8C8D),
  FrameGroup.audio => const Color(0xFFD35400),
  FrameGroup.load => const Color(0xFFFF4D8D),
  FrameGroup.simWait => const Color(0xFF3B4A5C),
  FrameGroup.particles => const Color(0xFFE67E22),
  FrameGroup.binding => const Color(0xFFC0392B),
  FrameGroup.look => const Color(0xFFF1C40F),
  FrameGroup.uiOther => const Color(0xFF5D6D7E),
  FrameGroup.sceneUpdate => const Color(0xFF85C1E9),
  FrameGroup.shadows => const Color(0xFF5B5FD6),
  FrameGroup.sceneRender => const Color(0xFF48C9B0),
  FrameGroup.glow => const Color(0xFFF7DC6F),
  FrameGroup.overlay => const Color(0xFFBB8FCE),
  FrameGroup.pipelines => const Color(0xFFFF2020),
  FrameGroup.unaccounted => const Color(0xFFE8E8E8),
};

/// Stacked time per group plus raster (translucent white) for the last 240
/// frames, a tick at each frame's wall gap, lines at 16.7 and 33.3 ms. It
/// repaints every frame on [DebugState.graph] (the rest of the panel
/// rebuilds at most every 250 ms); hovering a bar lists that frame's
/// sections.
class FrameGraph extends StatefulWidget {
  const FrameGraph(this.state, {super.key, this.style});
  final DebugState state;
  final TextStyle? style;

  @override
  State<FrameGraph> createState() => _FrameGraphState();
}

class _FrameGraphState extends State<FrameGraph> {
  /// The frame under the pointer.
  final _hover = ValueNotifier<FrameSample?>(null);

  @override
  void dispose() {
    _hover.dispose();
    super.dispose();
  }

  void _pick(Offset at, double width) {
    final frames = widget.state.frames;
    final i = frames.length - 1 - ((width - at.dx) / (width / 240)).floor();
    _hover.value = i >= 0 && i < frames.length ? frames.elementAt(i) : null;
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SizedBox(
        height: 90,
        child: LayoutBuilder(
          builder: (_, c) => MouseRegion(
            onHover: (e) => _pick(e.localPosition, c.maxWidth),
            onExit: (_) => _hover.value = null,
            child: RepaintBoundary(
              child: CustomPaint(
                size: Size.infinite,
                painter: _GraphPainter(widget.state, _hover),
              ),
            ),
          ),
        ),
      ),
      ValueListenableBuilder(
        valueListenable: _hover,
        builder: (_, f, _) => f == null
            ? const SizedBox.shrink()
            : SelectableText(_hoverText(f), style: widget.style),
      ),
    ],
  );
}

/// A frame's groups (largest first), its gap and raster, then its sections
/// in the order they came.
String _hoverText(FrameSample f) {
  String n(double v) => v.toStringAsFixed(v >= 10 ? 1 : 2);
  final groups = [
    for (final g in FrameGroup.values)
      if (f.ms[g.index].abs() >= 0.005) (g, f.ms[g.index]),
  ]..sort((a, b) => b.$2.compareTo(a.$2));
  final sections = <String, double>{};
  for (var i = 0; i < f.sectionCount; i++) {
    final k = f.sectionNames[i], v = f.sectionMs[i];
    if (k.startsWith('draws.') || k.startsWith('count.')) continue;
    sections[k] = (sections[k] ?? 0) + v;
  }
  return 'gap ${n(f.gap)} · tick ${n(f.tick)} · raster ${n(f.raster)} ms\n'
      '${[for (final (g, v) in groups) '${g.label} ${n(v)}'].join(' · ')}\n'
      '${[for (final MapEntry(:key, :value) in sections.entries)
        if (value >= 0.05) '$key ${n(value)}'].join(' · ')}';
}

class _GraphPainter extends CustomPainter {
  _GraphPainter(this.state, this.hover)
    : super(repaint: Listenable.merge([state.graph, hover]));
  final DebugState state;
  final ValueNotifier<FrameSample?> hover;

  static final _fills = [
    for (final g in FrameGroup.values) Paint()..color = groupColor(g),
  ];
  static final _raster = Paint()..color = const Color(0x80FFFFFF);
  static final _back = Paint()..color = const Color(0xFF0E0F12);
  static final _gapTick = Paint()..color = const Color(0xFFFFFFFF);
  static final _line = Paint()
    ..color = const Color(0x60FFFFFF)
    ..strokeWidth = 1;
  static final _hoverPaint = Paint()
    ..color = const Color(0x40FFFFFF)
    ..style = PaintingStyle.fill;
  final _sw = Stopwatch();

  @override
  void paint(Canvas canvas, Size size) {
    _sw
      ..reset()
      ..start();
    canvas.drawRect(Offset.zero & size, _back);
    const maxMs = 50.0;
    double y(double ms) => size.height * (1 - math.min(ms, maxMs) / maxMs);
    final w = size.width / 240;
    final paths = [for (final _ in FrameGroup.values) Path()];
    final raster = Path(), gaps = Path();
    final frames = state.frames;
    final hovered = hover.value;
    var i = 0;
    for (final f in frames) {
      final x = size.width - (frames.length - i) * w;
      i++;
      if (identical(f, hovered)) {
        canvas.drawRect(Rect.fromLTRB(x, 0, x + w, size.height), _hoverPaint);
      }
      var acc = 0.0;
      for (final g in FrameGroup.values) {
        final ms = f.ms[g.index];
        if (ms <= 0) continue;
        paths[g.index].addRect(Rect.fromLTRB(x, y(acc + ms), x + w, y(acc)));
        acc += ms;
      }
      if (f.raster > 0) {
        raster.addRect(Rect.fromLTRB(x, y(acc + f.raster), x + w, y(acc)));
      }
      if (f.gap > 0) {
        final gy = y(f.gap);
        gaps.addRect(Rect.fromLTRB(x, gy, x + w, gy + 1));
      }
    }
    for (final g in FrameGroup.values) {
      canvas.drawPath(paths[g.index], _fills[g.index]);
    }
    canvas.drawPath(raster, _raster);
    canvas.drawPath(gaps, _gapTick);
    for (final ms in [1000 / 60, 1000 / 30]) {
      canvas.drawLine(Offset(0, y(ms)), Offset(size.width, y(ms)), _line);
    }
    // The graph's own cost (`--profile --panel=on`).
    final ms = _sw.elapsedMicroseconds / 1000;
    UiWork.add(ms, paint: true);
    state.profiler?.add('panel.graph', ms);
    state.openFrame?.add('panel.graph', ms);
  }

  @override
  bool shouldRepaint(covariant _GraphPainter old) =>
      !identical(old.state, state) || !identical(old.hover, hover);
}

/// A collapsible panel section; its open state lives in [open] (by [id],
/// default the title), so it survives rebuilds, collapses and scrolling.
class _Section extends StatelessWidget {
  _Section(
    this.title, {
    required this.open,
    required this.children,
    this.initiallyExpanded = true,
    String? id,
  }) : id = id ?? title,
       super(key: ValueKey(id ?? title));
  final String title, id;
  final Map<String, bool> open;
  final List<Widget> children;
  final bool initiallyExpanded;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: Text(title, style: Theme.of(context).textTheme.labelLarge),
    initiallyExpanded: open[id] ?? initiallyExpanded,
    onExpansionChanged: (v) => open[id] = v,
    dense: true,
    visualDensity: VisualDensity.compact,
    tilePadding: EdgeInsets.zero,
    childrenPadding: const EdgeInsets.only(bottom: 6),
    expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
    shape: const Border(),
    collapsedShape: const Border(),
    children: children,
  );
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
