// The way through the game above the fields of a tool: the scenes of the
// episode, the cuts of the camera and a run ahead.
import 'package:flutter/material.dart';
import 'package:mcsm_ui/mcsm_ui.dart' show UiJump, UiJumps;

/// The buttons of [jumps] with the list of the episode's scenes.
class JumpRow extends StatelessWidget {
  const JumpRow(this.jumps, {super.key});
  final UiJumps jumps;

  /// What the key to the right of the full stop prints.
  static const _slash = 'the key after the .';

  static const _small = TextStyle(fontSize: 11, color: Color(0xFF8D95A3));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: jumps.changes,
    builder: (context, _) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _icon(
                Icons.skip_previous,
                'Last scene (Shift and ,). Starts the episode there. A run after '
                'a start writes no save.',
                UiJump.lastScene,
              ),
              _icon(
                Icons.chevron_left,
                'Last cut (,). Starts the run again and plays it fast up to '
                'that shot, which takes longer the further the run is. The '
                'run writes no save after that.',
                UiJump.lastCut,
              ),
              Expanded(child: _scenes()),
              _icon(Icons.chevron_right, 'Next cut (.)', UiJump.nextCut),
              _text('+10 s', 'On by 10 seconds ($_slash)', UiJump.ahead),
              _text(
                '+1 min',
                'On by a minute (Shift and $_slash)',
                UiJump.farAhead,
              ),
              _icon(
                Icons.skip_next,
                'Next scene (Shift and .). Starts the episode there. A run '
                'after a start writes no save.',
                UiJump.nextScene,
              ),
            ],
          ),
          if (jumps.busy ?? jumps.note case final text?)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                text,
                style: jumps.busy != null
                    ? _small
                    : _small.copyWith(color: const Color(0xFFF2C46D)),
              ),
            ),
        ],
      ),
    ),
  );

  VoidCallback? _go(UiJump step) =>
      jumps.busy == null ? () => jumps.jump(step) : null;

  Widget _icon(IconData icon, String tooltip, UiJump step) => IconButton(
    iconSize: 20,
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(width: 34, height: 30),
    style: const ButtonStyle(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
    tooltip: tooltip,
    onPressed: _go(step),
    icon: Icon(icon),
  );

  Widget _text(String text, String tooltip, UiJump step) => Tooltip(
    message: tooltip,
    child: TextButton(
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 30),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 5),
      ),
      onPressed: _go(step),
      child: Text(text, style: const TextStyle(fontSize: 11)),
    ),
  );

  Widget _scenes() {
    final all = jumps.scenes, at = jumps.at;
    if (all == null || all.isEmpty) {
      return Text(
        all == null ? 'Reading the scenes…' : 'No list of scenes',
        textAlign: TextAlign.center,
        overflow: TextOverflow.ellipsis,
        style: _small,
      );
    }
    final known = at != null && at < all.length;
    return PopupMenuButton<int>(
      tooltip: 'The scenes of the episode',
      enabled: jumps.busy == null,
      initialValue: known ? at : null,
      onSelected: jumps.start,
      itemBuilder: (_) => [
        for (final (i, name) in all.indexed)
          PopupMenuItem(
            value: i,
            height: 30,
            child: Text(name, style: const TextStyle(fontSize: 12)),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(
          known ? all[at] : 'Scenes',
          textAlign: TextAlign.center,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12),
        ),
      ),
    );
  }
}
