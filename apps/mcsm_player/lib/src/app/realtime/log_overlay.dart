part of 'realtime_mode.dart';

// The F3 strip: the latest events over the game.
extension _LogOverlay on _PlayerAppState {
  Widget _logOverlay(Session s) {
    // The F3 strip leaves out the high-volume kinds (sounds, visibility
    // toggles, held frames, footsteps, hitches); events.jsonl keeps them all.
    final recent = s.runtime.log.lines.reversed
        .where((l) => !_stripHidden.contains(l['type']))
        .take(8)
        .map(
          (l) =>
              '${(l['t'] as double).toStringAsFixed(2)} ${l['type']} '
              '${l['text'] ?? l['name'] ?? l['file'] ?? ''}',
        )
        .toList();
    return Positioned(
      left: 8,
      bottom: 8,
      child: Text(
        recent.join('\n'),
        style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 12),
      ),
    );
  }
}
