// The launcher (a plain real-time start): a new game, Continue and the
// store's game saves (as the main menu loads them), the debug saves of recent
// runs, and the shipped debug menu's buttons (DebugMenu.lua, Episode_Init),
// pressed as the game's own menu presses them.
import 'package:flutter/material.dart';
import 'package:mcsm_game/mcsm_game.dart' show DebugMenuEntry;
import 'package:prismarine_pad/prismarine_pad.dart' show PadDevice;

import '../debug/saves.dart';
import 'args.dart' show InputDevice, InputKind;
import 'graphics_options.dart';

class Launcher extends StatelessWidget {
  const Launcher({
    super.key,
    required this.gameSaves,
    required this.debugSaves,
    required this.debugMenu,
    this.episode = 1,
    required this.onNewGame,
    required this.onContinue,
    required this.onDebugSave,
    required this.onDebugEntry,
    this.inputDevice = InputDevice.auto,
    this.pads = const [],
    this.onInputDevice,
    this.renderPrefs = const {},
    this.onRenderPref,
  });

  /// The graphics options (S2's render settings by pref name, over the
  /// game's prefs; kept across launches), and the choice of one ([value]
  /// null: the option's default).
  final Map<String, String> renderPrefs;
  final void Function(String key, String? value)? onRenderPref;

  /// The Input choice: the device the game is played with (kept across
  /// launches).
  final InputDevice inputDevice;

  /// The connected controllers (the launcher redraws as they come and go).
  final List<PadDevice> pads;
  final void Function(InputDevice device)? onInputDevice;

  /// The store's game saves: (bundle, its script and checkpoint).
  final List<(String, String)> gameSaves;
  final List<DebugSave> debugSaves;

  /// The shipped debug menu, headings included (null while it loads).
  final List<DebugMenuEntry>? debugMenu;

  /// The slice's episode (1 for Ep101): a later one offers the earlier
  /// episodes' choices to start with.
  final int episode;

  /// A new game; [choices] (a later episode): `random` (as the menu
  /// randomises), `A`, `B` (the shipped generated logs) or `save` (the
  /// save slot's own log).
  final void Function(String? choices) onNewGame;

  /// Continue from the latest checkpoint (null) or a game save.
  final void Function(String? save) onContinue;
  final void Function(DebugSave save) onDebugSave;
  final void Function(DebugMenuEntry entry) onDebugEntry;

  List<(InputDevice, String)> get _choices => inputChoices(inputDevice, pads);

  InputDevice get _selected => selectedInput(inputDevice, pads);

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
              Text(
                'Developer Launcher, Episode $episode',
                style: text.headlineSmall,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Text('Input', style: text.labelLarge),
                  const SizedBox(width: 12),
                  Flexible(
                    child: DropdownButton<InputDevice>(
                      isExpanded: true,
                      value: _selected,
                      onChanged: onInputDevice == null
                          ? null
                          : (d) {
                              if (d != null) onInputDevice!(d);
                            },
                      items: [
                        for (final (d, label) in _choices)
                          DropdownMenuItem(
                            value: d,
                            child: Text(label, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 4),
                child: Text(switch (inputDevice.kind) {
                  InputKind.auto =>
                    'Uses any controller or the keyboard and mouse. The '
                        'device that you used last decides the prompts, as in '
                        'the original game.',
                  InputKind.pad =>
                    'Starts with controller prompts and without the cursor. '
                        'Other controllers are ignored. The mouse or the '
                        'keyboard still switches the prompts back, as in the '
                        'original game.',
                  InputKind.kbm =>
                    'Starts with keyboard and mouse prompts. Controllers '
                        'are ignored.',
                }, style: small),
              ),
              GraphicsOptionsView(
                value: (k) => int.tryParse(renderPrefs[k] ?? ''),
                onChanged: onRenderPref == null
                    ? null
                    : (k, v) => onRenderPref!(k, v?.toString()),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 4),
                child: Text(
                  // game-name: the graphics options of S2's own Options menu
                  'These options apply to Season Two and override the '
                  'game\'s own Options menu. Default keeps the value of the '
                  'game\'s options, or the original game\'s default.',
                  style: small,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (episode <= 1)
                    FilledButton(
                      onPressed: () => onNewGame(null),
                      child: const Text('New Game'),
                    )
                  else ...[
                    FilledButton(
                      onPressed: () => onNewGame('random'),
                      child: const Text('New Game with Random Choices'),
                    ),
                    FilledButton.tonal(
                      onPressed: () => onNewGame('A'),
                      child: const Text('New Game with Choice Set A'),
                    ),
                    FilledButton.tonal(
                      onPressed: () => onNewGame('B'),
                      child: const Text('New Game with Choice Set B'),
                    ),
                    FilledButton.tonal(
                      onPressed: () => onNewGame('save'),
                      child: const Text('New Game with My Choices'),
                    ),
                  ],
                  FilledButton.tonal(
                    onPressed: gameSaves.isEmpty
                        ? null
                        : () => onContinue(null),
                    child: const Text('Continue from the Last Checkpoint'),
                  ),
                ],
              ),
              if (episode > 1)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'A new game starts with choices for the earlier episodes. '
                    'Choice Set A and Choice Set B come with the game. My '
                    'Choices are the ones in your save.',
                    style: small,
                  ),
                ),
              if (gameSaves.isNotEmpty)
                section('Game Saves', [
                  for (final (name, detail) in gameSaves)
                    row(name, detail, () => onContinue(name)),
                ]),
              if (debugSaves.isNotEmpty)
                section('Debug Saves (F5)', [
                  for (final d in debugSaves.take(15))
                    row(d.label, 'Frame ${d.frame}', () => onDebugSave(d)),
                ]),
              section('The Game\'s Debug Menu', [
                if (menu == null)
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: Text('Loading the debug menu…'),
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
                          if (e.script case final s?)
                            s.endsWith('.lua') ? s : '$s.lua',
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

/// The Input choices of Auto, keyboard and mouse, each connected
/// controller, and [chosen] when it isn't connected.
List<(InputDevice, String)> inputChoices(
  InputDevice chosen,
  List<PadDevice> pads,
) {
  final out = <(InputDevice, String)>[
    (InputDevice.auto, 'Auto'),
    (InputDevice.kbm, 'Keyboard and Mouse'),
  ];
  final names = <String, int>{};
  for (final p in pads) {
    names[p.name] = (names[p.name] ?? 0) + 1;
  }
  for (final p in pads) {
    final n = names[p.name]! > 1 ? ' (${p.nth + 1})' : '';
    out.add((InputDevice(InputKind.pad, pad: p), '${p.name}$n'));
  }
  if (selectedInput(chosen, pads) case final s
      when !out.any((e) => e.$1 == s)) {
    out.add((
      s,
      s.pad != null
          ? '${s.pad!.name} (not connected)'
          : 'Controller ${s.match ?? ''}'.trim(),
    ));
  }
  return out;
}

/// The entry for [chosen]. A saved pad that is connected under another place
/// shows as that pad.
InputDevice selectedInput(InputDevice chosen, List<PadDevice> pads) {
  if (chosen.pad case final saved? when !pads.contains(saved)) {
    for (final p in pads) {
      if (p.name == saved.name) return InputDevice(InputKind.pad, pad: p);
    }
  }
  return chosen;
}
