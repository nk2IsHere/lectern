// The F1 debug panel (docs/superpowers/specs/2026-10-13-player-debug-tools-
// design.md): pause/step/speed, dump + screenshot, skip forward / restart
// at a target, the frame graph and the tracer.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'debug_state.dart';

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
    required this.onSkip,
    required this.onRestart,
  });

  final DebugState state;
  final DebugStatus status;

  /// Chore names for the target suggestions.
  final List<String> chores;
  final void Function(bool paused) onPause;
  final VoidCallback onStep;
  final void Function(double speed) onSpeed;
  final VoidCallback onDump;

  /// Fast-forward from now to the target (`chore:`, `line:`, `t:`).
  final void Function(String target) onSkip;

  /// Rebuild the session and fast-forward along this run's recording.
  final void Function(String target) onRestart;

  @override
  State<DebugPanel> createState() => _DebugPanelState();
}

class _DebugPanelState extends State<DebugPanel> {
  final _target = TextEditingController();
  final _filter = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _target.dispose();
    _filter.dispose();
    super.dispose();
  }

  String? _checked() {
    final t = _target.text.trim();
    final ok = RegExp(r'^(chore|line|t):.+').hasMatch(t);
    setState(
      () => _error = ok ? null : 'chore:<name>, line:<text> or t:<seconds>',
    );
    return ok ? t : null;
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.state;
    final st = widget.status;
    final text = Theme.of(context).textTheme;
    final small = text.bodySmall!.copyWith(fontSize: 11);
    final q = _target.text.trim();
    final query = q.startsWith('chore:') ? q.substring(6).toLowerCase() : null;
    final suggestions = query == null || query.isEmpty
        ? const <String>[]
        : widget.chores
              .where((c) => c.toLowerCase().contains(query))
              .take(8)
              .toList();
    final lines = d.filtered(_filter.text);
    return Material(
      color: const Color(0xF0181A1F),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              't ${st.time.toStringAsFixed(2)} s · frame ${st.frame}',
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
            const SizedBox(height: 8),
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
            if (st.lastDump case final p?)
              SelectableText('dump: $p', style: small),
            const Divider(),
            TextField(
              controller: _target,
              style: small,
              decoration: InputDecoration(
                isDense: true,
                hintText: 'chore:<name> · line:<text> · t:<seconds>',
                errorText: _error,
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) {
                if (_checked() case final t?) widget.onSkip(t);
              },
            ),
            for (final c in suggestions)
              InkWell(
                onTap: () => setState(() {
                  _target.text = 'chore:$c';
                  _error = null;
                }),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    c,
                    style: small.copyWith(color: Colors.lightBlue),
                  ),
                ),
              ),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                FilledButton.tonal(
                  onPressed: st.busy != null
                      ? null
                      : () {
                          if (_checked() case final t?) widget.onSkip(t);
                        },
                  child: const Text('Skip forward'),
                ),
                OutlinedButton(
                  onPressed: st.busy != null
                      ? null
                      : () {
                          if (_checked() case final t?) widget.onRestart(t);
                        },
                  child: const Text('Restart at'),
                ),
              ],
            ),
            const Divider(),
            SizedBox(height: 120, child: FrameGraph(d)),
            const SizedBox(height: 4),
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
                        '${g.name} ${_avg(d, g).toStringAsFixed(1)}',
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
            const Divider(),
            TextField(
              controller: _filter,
              style: small,
              decoration: const InputDecoration(
                isDense: true,
                hintText: 'filter the tracer (words, any case)',
              ),
              onChanged: (_) => setState(() {}),
            ),
            Expanded(
              child: ListView.builder(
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
      ),
    );
  }

  static double _avg(DebugState d, FrameGroup g) {
    final f = d.frames.toList();
    final last = f.skip(math.max(0, f.length - 60));
    if (last.isEmpty) return 0;
    return last.map((s) => s.ms[g] ?? 0).reduce((a, b) => a + b) / last.length;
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
  FrameGroup.particles => const Color(0xFFE67E22),
  FrameGroup.binding => const Color(0xFFC0392B),
  FrameGroup.look => const Color(0xFFF1C40F),
  FrameGroup.other => const Color(0xFF95A5A6),
};

/// Stacked CPU time per group plus raster (white) for the last 240 frames;
/// lines at 16.7 and 33.3 ms.
class FrameGraph extends StatelessWidget {
  const FrameGraph(this.state, {super.key});
  final DebugState state;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _GraphPainter(state.frames.toList()));
}

class _GraphPainter extends CustomPainter {
  _GraphPainter(this.frames);
  final List<FrameSample> frames;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF0E0F12),
    );
    const maxMs = 50.0;
    double y(double ms) => size.height * (1 - math.min(ms, maxMs) / maxMs);
    final w = size.width / 240;
    for (var i = 0; i < frames.length; i++) {
      final f = frames[i];
      final x = size.width - (frames.length - i) * w;
      var acc = 0.0;
      for (final g in FrameGroup.values) {
        final ms = f.ms[g] ?? 0;
        if (ms <= 0) continue;
        canvas.drawRect(
          Rect.fromLTRB(x, y(acc + ms), x + w, y(acc)),
          Paint()..color = groupColor(g),
        );
        acc += ms;
      }
      if (f.raster > 0) {
        canvas.drawRect(
          Rect.fromLTRB(x, y(acc + f.raster), x + w, y(acc)),
          Paint()..color = const Color(0x80FFFFFF),
        );
      }
    }
    final line = Paint()
      ..color = const Color(0x60FFFFFF)
      ..strokeWidth = 1;
    for (final ms in [1000 / 60, 1000 / 30]) {
      canvas.drawLine(Offset(0, y(ms)), Offset(size.width, y(ms)), line);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}
