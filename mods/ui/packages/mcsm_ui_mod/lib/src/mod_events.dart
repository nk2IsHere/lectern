// The events of the game that a mod gets, the player's choices and the
// game's notes about them. Observers of the dialogs collect them, which
// change nothing in the game. The mods get them on the next tick.
import 'dart:convert';

import 'package:mcsm_flow/mcsm_flow.dart' hide hex64;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import 'dialog_texts.dart';

/// An event and its value, JSON that the mod gets as a Lua table.
typedef ModEvent = (String event, Map<String, Object?> value);

/// The events of `Mod.On`. The player scripts have the same ones.
const modEvents = {'choice', 'note'};

/// Collects the events of a session.
final class ModEvents {
  ModEvents(this.publish);

  /// Gets each event as it happens.
  final void Function(ModEvent e) publish;

  /// The events that the mods get on the next tick.
  final pending = <ModEvent>[];

  /// The value of the last `choice`, to which a note belongs.
  Map<String, Object?>? _last;

  bool _watching = false;

  // alloc-setup: once per session.
  /// Watches the dialogs of [s].
  void watch(GameSession s) {
    if (_watching) return;
    _watching = true;
    s.dlg
      ..onChoiceTaken.add((_, reg, i) => _choice(s, reg, i))
      ..onScriptRan.add((_, node) => _script(s, node));
  }

  void _add(String event, Map<String, Object?> value) {
    pending.add((event, value));
    publish((event, value));
  }

  static final _default = symbolOfLua('Choice - Default');
  static final _hidden = symbolOfLua('Choice - Hidden');

  static bool _has(ChoiceInstance c, int key) =>
      c.child.props.user?.props.any(
        (p) => p.key.crc == key && p.value == true,
      ) ??
      false;

  // alloc-cold: a choice of the player.
  void _choice(GameSession s, ChoiceRegistration reg, int taken) {
    final asked = [
      for (final c in reg.choices)
        if (c.conditions.hasInput) c,
    ];
    // The other choice nodes branch without the player.
    if (asked.isEmpty) return;
    // The game takes a last option itself when it ends the talk [SRC
    // GameDialog.lua, DialogChoices.lua].
    if (asked.length == 1 &&
        (_has(asked.single, _default) || _ends(reg.dlg, asked.single))) {
      return;
    }
    // The branch table counts the options that did not show too.
    int number(ChoiceInstance c) =>
        reg.node.choices.indexWhere((o) => o.id == c.child.id) + 1;
    final pick = reg.choices[taken];
    _add(
      'choice',
      _last = {
        'dialog': s.dialogs.nameOf(reg.dlg),
        'node': hex64(reg.node.id),
        'option': number(pick),
        'options': [
          for (final c in reg.choices)
            if (identical(c, pick) ||
                c.conditions.hasInput && !_has(c, _hidden))
              {'number': number(c), 'text': _textOf(s, reg.dlg, c)},
        ],
      },
    );
  }

  static bool _ends(FlowDoc dlg, ChoiceInstance c) =>
      readAlong(dlg, c.child.link.id, (n) => n is ExitNode ? true : null) ??
      false;

  // alloc-cold: a choice of the player.
  /// The text on the button of [c], as the game's own scripts pick it [SRC
  /// GameDialog.lua, DialogChoices.lua].
  static String _textOf(GameSession s, FlowDoc dlg, ChoiceInstance c) {
    if (c.presentation?[kChoiceDisplayText]?.value case {'mID': final num id}) {
      return s.slice.lineById(id.toInt())?.text ?? '';
    }
    if (_has(c, _default)) return '...';
    final line = readAlong(dlg, c.child.link.id, (n) {
      final lines = n is ExchangeNode ? n.lines?.lines : null;
      return lines == null || lines.isEmpty ? null : lines.first.langId;
    });
    return line == null
        ? ''
        : stripDirections(s.slice.lineById(line)?.text ?? '');
  }

  static final _call = RegExp(
    r'''Notification_ShowChoice\s*\(\s*["']([^"']+)["']''',
  );

  // alloc-cold: a script of a dialog.
  /// Every note of both seasons is a call in a dialog's script node.
  void _script(GameSession s, ScriptNode node) {
    final name = _call.firstMatch(node.script)?[1];
    if (name == null) return;
    final text = dialogText(s, 'ui_episode.dlog', name);
    if (text == null || text.isEmpty) return;
    _add('note', {...?_last, 'note': text});
  }

  // alloc-cold: once per snapshot.
  void snapWrite(SnapWriter w) => w.str(
    jsonEncode([
      _last,
      for (final (event, value) in pending) [event, value],
    ]),
  );

  // alloc-cold: once per snapshot.
  void snapRead(SnapReader r) {
    final [last as Map<String, Object?>?, ...waiting] =
        jsonDecode(r.str()) as List;
    _last = last;
    pending
      ..clear()
      ..addAll([
        for (final e in waiting.cast<List>())
          (e[0] as String, e[1] as Map<String, Object?>),
      ]);
  }
}
