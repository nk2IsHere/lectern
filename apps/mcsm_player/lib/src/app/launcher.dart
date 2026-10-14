// The launcher (a plain real-time start): a new game, Continue and the
// store's game saves (as the main menu loads them), the debug saves of recent
// runs, and the shipped debug menu's buttons (DebugMenu.lua, Episode_Init),
// pressed as the game's own menu presses them.
import 'package:flutter/material.dart';
import 'package:mcsm_game/mcsm_game.dart' show DebugMenuEntry;

import 'debug/saves.dart';

class Launcher extends StatelessWidget {
  const Launcher({
    super.key,
    required this.gameSaves,
    required this.debugSaves,
    required this.debugMenu,
    required this.onNewGame,
    required this.onContinue,
    required this.onDebugSave,
    required this.onDebugEntry,
  });

  /// The store's game saves: (bundle, its script and checkpoint).
  final List<(String, String)> gameSaves;
  final List<DebugSave> debugSaves;

  /// The shipped debug menu, headings included (null while it loads).
  final List<DebugMenuEntry>? debugMenu;
  final VoidCallback onNewGame;

  /// Continue from the latest checkpoint (null) or a game save.
  final void Function(String? save) onContinue;
  final void Function(DebugSave save) onDebugSave;
  final void Function(DebugMenuEntry entry) onDebugEntry;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final small = text.bodySmall!.copyWith(color: Colors.white60);
    Widget section(String title, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: text.titleMedium),
          const Divider(),
          ...children,
        ],
      ),
    );
    Widget row(String label, String detail, VoidCallback onTap) => ListTile(
      dense: true,
      title: Text(label),
      subtitle: detail.isEmpty ? null : Text(detail, style: small),
      trailing: const Icon(Icons.play_arrow),
      onTap: onTap,
    );
    final menu = debugMenu;
    return Material(
      color: const Color(0xFF111215),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text('mcsm — Episode 1', style: text.headlineSmall),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: onNewGame,
                    child: const Text('New game'),
                  ),
                  FilledButton.tonal(
                    onPressed: gameSaves.isEmpty
                        ? null
                        : () => onContinue(null),
                    child: const Text('Continue (latest checkpoint)'),
                  ),
                ],
              ),
              if (gameSaves.isNotEmpty)
                section('Game saves', [
                  for (final (name, detail) in gameSaves)
                    row(name, detail, () => onContinue(name)),
                ]),
              if (debugSaves.isNotEmpty)
                section('Debug saves (F5)', [
                  for (final d in debugSaves.take(15))
                    row(d.label, 'frame ${d.frame}', () => onDebugSave(d)),
                ]),
              section('Debug menu (the game\'s own)', [
                if (menu == null)
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: Text('loading…'),
                  )
                else
                  for (final e in menu)
                    if (e.script == null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12, bottom: 4),
                        child: Text(e.text, style: text.labelLarge),
                      )
                    else
                      row(
                        e.text,
                        [
                          '${e.script}.lua',
                          if (e.command case final c?) c.trim(),
                        ].join(' · '),
                        () => onDebugEntry(e),
                      ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
