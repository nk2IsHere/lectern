// The launcher (a plain real-time start): a new game, Continue and the
// store's game saves (as the main menu loads them), the debug saves of recent
// runs, and the shipped debug menu's buttons (DebugMenu.lua, Episode_Init),
// pressed as the game's own menu presses them.
import 'package:flutter/material.dart';
import 'package:mcsm_game/mcsm_game.dart' show DebugMenuEntry;
import 'package:mcsm_pad/mcsm_pad.dart' show PadDevice;

import '../debug/saves.dart';
import 'args.dart' show InputDevice, InputKind;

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

  /// The graphics options (S2's render settings by pref name; kept across
  /// launches), and the choice of one ([value] null: the size's default).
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

  /// The dropdown's entries: Auto, keyboard and mouse, each connected
  /// controller, and the chosen one when it isn't connected.
  List<(InputDevice, String)> get _choices {
    final out = <(InputDevice, String)>[
      (InputDevice.auto, 'Auto (any controller or keyboard & mouse)'),
      (InputDevice.kbm, 'Keyboard & mouse'),
    ];
    final names = <String, int>{};
    for (final p in pads) {
      names[p.name] = (names[p.name] ?? 0) + 1;
    }
    for (final p in pads) {
      final n = names[p.name]! > 1 ? ' (${p.nth + 1})' : '';
      out.add((InputDevice(InputKind.pad, pad: p), '${p.name}$n'));
    }
    if (_selected case final s when !out.any((e) => e.$1 == s)) {
      out.add((
        s,
        s.pad != null
            ? '${s.pad!.name} (not connected)'
            : 'Controller ${s.match ?? ''}'.trim(),
      ));
    }
    return out;
  }

  /// The entry for [inputDevice]: a saved pad that is connected under
  /// another place shows as that pad.
  InputDevice get _selected {
    if (inputDevice.pad case final saved? when !pads.contains(saved)) {
      for (final p in pads) {
        if (p.name == saved.name) return InputDevice(InputKind.pad, pad: p);
      }
    }
    return inputDevice;
  }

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
              Text('mcsm — Episode $episode', style: text.headlineSmall),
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
                    'Any controller, or the keyboard and mouse: the last '
                        'input decides, as in the original game.',
                  InputKind.pad =>
                    'Starts with controller prompts and the cursor off; '
                        'other controllers are ignored. The mouse or keys '
                        'still switch back, as in the game.',
                  InputKind.kbm =>
                    'Starts with keyboard and mouse prompts; controllers '
                        'are ignored.',
                }, style: small),
              ),
              Row(
                children: [
                  Text('Depth of field', style: text.labelLarge),
                  const SizedBox(width: 12),
                  DropdownButton<String?>(
                    value: renderPrefs[_dofKey],
                    onChanged: onRenderPref == null
                        ? null
                        : (v) => onRenderPref!(_dofKey, v),
                    items: const [
                      DropdownMenuItem(value: null, child: Text('Auto')),
                      DropdownMenuItem(value: '0', child: Text('Off')),
                      DropdownMenuItem(value: '1', child: Text('Low')),
                      DropdownMenuItem(value: '2', child: Text('Medium')),
                      DropdownMenuItem(value: '3', child: Text('High')),
                    ],
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 4),
                child: Text(
                  'S2. Auto: the original game\'s Medium, Low from a render '
                  'height of 1440 (as wide a blur in pixels, less GPU work).',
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
                      child: const Text('New game'),
                    )
                  else ...[
                    FilledButton(
                      onPressed: () => onNewGame('random'),
                      child: const Text('New game (random earlier choices)'),
                    ),
                    FilledButton.tonal(
                      onPressed: () => onNewGame('A'),
                      child: const Text('New game (choice set A)'),
                    ),
                    FilledButton.tonal(
                      onPressed: () => onNewGame('B'),
                      child: const Text('New game (choice set B)'),
                    ),
                    FilledButton.tonal(
                      onPressed: () => onNewGame('save'),
                      child: const Text('New game (my save\'s choices)'),
                    ),
                  ],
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

/// The depth of field's quality pref (S2RenderPrefs.fromPrefs).
const _dofKey = 'Render - DOF Quality';
