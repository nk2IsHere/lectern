import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_scene/scene.dart';

import 'session.dart';

/// Real-time mode: the D1 target at wall-clock time in a window, with the
/// latest events (choices, lines, cuts) as a debug overlay.
class PlayerApp extends StatefulWidget {
  const PlayerApp(this.session, {super.key, this.until, this.log});
  final Session session;
  final double? until;
  final void Function(String)? log;

  @override
  State<PlayerApp> createState() => _PlayerAppState();
}

class _PlayerAppState extends State<PlayerApp>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  Camera? _camera;
  bool _busy = false;
  bool _reported = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
  }

  Future<void> _tick(Duration now) async {
    if (_busy) return;
    final s = widget.session;
    final wall = ((now - _last).inMicroseconds / 1e6).clamp(0.0, 0.1);
    _last = now;
    // With audio the runtime follows the audible time; it never runs back.
    final audible = s.audioTime;
    final dt = audible == null
        ? wall
        : (audible - s.runtime.time).clamp(0.0, 0.1).toDouble();
    final until = widget.until;
    if (s.finished || (until != null && s.runtime.time >= until)) {
      if (!_reported) {
        _reported = true;
        widget.log?.call(
          'stopped at ${s.runtime.time.toStringAsFixed(2)} s runtime; '
          'audio consumed ${s.output?.consumed().toStringAsFixed(2) ?? '-'} s; '
          '${s.runtime.log.lines.where((l) => l['type'] == 'warning').length} warnings',
        );
      }
      return;
    }
    _busy = true;
    await s.step(dt);
    _camera = s.apply();
    _busy = false;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final recent = s.runtime.log.lines.reversed
        .where((l) => l['type'] != 'sound')
        .take(8)
        .map(
          (l) =>
              '${(l['t'] as double).toStringAsFixed(2)} ${l['type']} '
              '${l['text'] ?? l['name'] ?? l['file'] ?? ''}',
        )
        .toList();
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(painter: _ScenePainter(s.scene, _camera)),
          ),
          Positioned(
            left: 8,
            bottom: 8,
            child: Text(
              recent.join('\n'),
              style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _ScenePainter extends CustomPainter {
  _ScenePainter(this.scene, this.camera);
  final Scene scene;
  final Camera? camera;

  @override
  void paint(Canvas canvas, Size size) {
    final c = camera;
    if (c == null) return;
    scene.render(c, canvas, viewport: Offset.zero & size);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
