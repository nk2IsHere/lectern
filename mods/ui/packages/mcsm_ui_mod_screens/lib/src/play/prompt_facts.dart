// The facts of the prompts and of the reticle for a mod's screen in their
// place. The game shows a prompt by the mesh of an agent, which stands for an
// input ([promptMeshInputs]), and the wait for its moment by the cell of a
// picture.
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:mcsm_ui/mcsm_ui.dart';

import 'bound_parts.dart';
import 'play_assets.dart';
import 'play_screens.dart' show lookMeshes;
import 'prompt_inputs.dart';

const _action = 'ui_action_', _event = 'ui_quicktimeEvent_';
const _inScene = 'ui_quicktimeEventInWorld_';
const _hold = 'ui_pressAndHold_';
const _ways = ['Up', 'Down', 'Left', 'Right'];

/// The agents of the prompts of both seasons, which are the entries of the list
/// `prompts` in this order. [LOCAL S1 and S2 QuickTimeEvent_UI.lua, S1
/// Struggle.lua, S2 StruggleQTE.lua, MultiQTE.lua, Drag.lua]
final _prompts = <(String, String)>[
  for (final way in _ways) ...[
    ('${_action}prompt$way', 'press'),
    ('${_event}prompt$way', 'press'),
    ('${_inScene}prompt$way', 'press'),
  ],
  for (final side in const ['Left', 'Right']) ...[
    ('${_event}promptTrigger$side', 'press'),
    ('${_inScene}promptTrigger$side', 'press'),
  ],
  for (final button in const ['a', 'b', 'x', 'y'])
    ('ui_actionInWorld_${button}_icon', 'press'),
  for (var i = 1; i <= 5; i++) ...[
    ('${_event}multiPrompt$i', 'press'),
    ('${_inScene}multiPrompt$i', 'press'),
    ('${_event}multiArrow$i', 'direction'),
    ('${_inScene}multiArrow$i', 'direction'),
  ],
  for (final way in _ways) ...[
    ('${_action}arrow$way', 'direction'),
    ('${_event}arrow$way', 'direction'),
    ('${_inScene}arrow$way', 'direction'),
    ('ui_actionInWorld_${way.toLowerCase()}_arrow', 'direction'),
    ('${_hold}defaultArrow$way', 'direction'),
    ('${_hold}actionArrow$way', 'direction'),
  ],
  ('ui_struggle_buttonMash', 'mash'),
  ('${_event}struggleMash', 'mash'),
  ('ui_quicktimeEventInworld_struggleMash', 'mash'),
  for (final button in const ['Y', 'X', 'B'])
    ('ui_struggle_buttonFinish$button', 'press'),
  ('${_event}struggleMashFinish', 'press'),
  ('ui_quicktimeEventInworld_struggleMashFinish', 'press'),
  ('${_hold}defaultRingInner', 'hold'),
  ('${_hold}actionRingInner', 'hold'),
];

/// The meters of a struggle.
const _meters = [
  'ui_struggle_mashProgressFill',
  '${_event}struggleMashProgressFill',
];

/// The arrow keys, whose prompts are not among [promptMeshInputs].
final _arrowKeys = {
  for (final (way, key) in const [
    ('up', LogicalKeyboardKey.arrowUp),
    ('down', LogicalKeyboardKey.arrowDown),
    ('left', LogicalKeyboardKey.arrowLeft),
    ('right', LogicalKeyboardKey.arrowRight),
  ])
    '${_event}promptkeyboard$way'.toLowerCase(): UiInput.key(key.keyId),
};

/// The list `prompts` has an entry per prompt with its `kind`, which is
/// `press`, `hold`, `mash` or `direction`, its place `x` and `y` in shares of
/// the view and its `fade`. It has the `input` to use or, for an arrow, the
/// `direction`. One that is not `ready` has the share of the wait that is `left`,
/// and a press before its moment fails. A struggle has how far it is `filled`. An
/// arrow that the player took is `done`.
bool promptFacts(UiScreenContext c, UiFactSink set) {
  var any = false;
  final letGo = BoundAgent(c, '${_event}pressReleaseFill').shown;
  for (var i = 0; i < _prompts.length; i++) {
    final (name, kind) = _prompts[i];
    final p = BoundAgent(c, name);
    if (!p.shown) continue;
    // alloc: while a prompt shows and changes
    final item = 'prompts#${i + 1}';
    final arrow =
        kind == 'direction' || _stemOf(c, name).toLowerCase().contains('arrow');
    any = true;
    set(item, 'kind', kind == 'press' && letGo ? 'hold' : kind);
    set(item, 'x', p.n('x', 0.5));
    set(item, 'y', p.n('y', 0.5));
    set(item, 'fade', p.alpha);
    if (arrow) {
      set(item, 'direction', _directionOf(p));
      if (_isDone(c, name)) set(item, 'done', true);
    } else if (_inputOf(c, name, kind) case final input?) {
      set(item, 'input', input);
    }
    final left = _leftOf(c, name);
    set(item, 'ready', left == null);
    if (left != null) set(item, 'left', left);
    if (kind == 'mash') set(item, 'filled', _filledOf(c));
  }
  return any;
}

/// What the games add to a prompt in the 3D scene: the arrow over the button of a
/// struggle, its meter and the sign between two buttons. [LOCAL S2
/// StruggleQTE.lua, MultiQTE.lua]
const _besideInScene = [
  'ui_quicktimeEventInworld_struggleMashPointer',
  'ui_quicktimeEventInworld_struggleMashProgressFill',
  '${_inScene}iconPlus',
];

/// The agents that the renderer draws in the 3D scene for the prompts, none
/// without a prompt there.
Set<String> promptsInScene(UiScreenContext c) {
  final shown = {
    for (final (name, _) in _prompts)
      if (c.flag(name, 'world') && BoundAgent(c, name).shown) name,
  };
  return shown.isEmpty ? shown : (shown..addAll(_besideInScene));
}

String _stemOf(UiScreenContext c, String name) =>
    PlayAssets.stemOf(c.text(name, 'mesh'));

/// The name of the input that the prompt [name] asks for, the one that the
/// player set in the place of the game's. Null for a prompt that no input is
/// known for, or whose action the player gave none.
String? _inputOf(UiScreenContext c, String name, String kind) {
  final UiInput? game;
  if (kind == 'hold') {
    // Any button of a pad does for the rings. Their picture is the trigger in
    // a fight and A otherwise [LOCAL S2 Drag.lua].
    final fight = name.startsWith('${_hold}action');
    final prompt = fight ? '${_hold}actionPrompt' : '${_hold}defaultFacebutton';
    final mouse = c
        .text(prompt, 'texture')
        .toLowerCase()
        .contains('promptmouse');
    game = mouse
        ? const UiInput.mouse(1)
        : UiInput.pad(fight ? UiInput.padRightTrigger : 0);
  } else {
    final own = _stemOf(c, name).toLowerCase();
    final stem = lookMeshes[own]?.toLowerCase() ?? own;
    game = promptMeshInputs[stem] ?? _arrowKeys[stem];
  }
  final shown = game == null ? null : UiActiveInput.bound.value.shown(game);
  return shown == null ? null : inputName(shown);
}

/// The way that the arrow [p] stands for. Most arrows have it in their name,
/// however the scene has turned them. One of several arrows has a number there,
/// and the game turns it. Its mesh points along its y axis.
String _directionOf(BoundAgent p) {
  final name = p.name.toLowerCase();
  if (!name.contains('multi') && name.contains('arrow')) {
    for (final way in _ways) {
      if (name.contains(way.toLowerCase())) return way.toLowerCase();
    }
  }
  final x = p.n('yx'), y = p.n('yy');
  return x.abs() > y.abs()
      ? (x < 0 ? 'left' : 'right')
      : (y > 0 ? 'down' : 'up');
}

/// Whether the arrow [name] has the picture of a taken one.
bool _isDone(UiScreenContext c, String name) {
  final values = c.screen.items[name]?.values;
  if (values == null) return false;
  for (final MapEntry(:key, :value) in values.entries) {
    if (value is String &&
        key.startsWith('tex.') &&
        value.toLowerCase().endsWith('arrowsuccess')) {
      return true;
    }
  }
  return false;
}

/// The share of the wait that the prompt [name] has left, null for one that takes
/// a press now. A timed prompt draws its letter bit by bit, in the 8 steps of the
/// first half of a grid of 4 by 4 cells, and turns white as its moment comes. Any
/// other prompt does not move that picture. [LOCAL S1 and S2, promptShowTimed
/// chores, S2 QuickTimeEvent.lua EvalTimedbuttonPrompt]
double? _leftOf(UiScreenContext c, String name) {
  final values = c.screen.items[name]?.values;
  if (values == null) return null;
  for (final MapEntry(:key, value: u) in values.entries) {
    if (u is! double || !key.startsWith('mu.')) continue;
    final texture = key.substring(3);
    if (!texture.toLowerCase().contains('progress')) continue;
    // The model has a texture's name only when something changed it.
    if (values['tex.$texture'] == '') continue;
    final v = values['mv.$texture'];
    final step = (v is double ? v * 4 : 0).round() * 4 + (u * 4).round();
    return (1 - step / 8).clamp(0.0, 1.0);
  }
  return null;
}

/// How far the player got in the struggle.
double _filledOf(UiScreenContext c) {
  for (final name in _meters) {
    for (final key in const ['fill1', 'fill2', 'fill3']) {
      final fill = c.value(name, key);
      if (fill is double) return fill.clamp(0.0, 1.0);
    }
  }
  return 0;
}

/// The buttons of the reticle's verbs, the entries of the list `verbs`, each
/// with the pad's button that takes it [LOCAL S1 and S2 Reticle.lua].
const _verbs = [
  ('ui_reticle_icon1', UiInput.pad(0)),
  ('ui_reticle_icon2', UiInput.pad(1)),
  ('ui_reticle_icon3', UiInput.pad(2)),
  ('ui_reticle_icon4', UiInput.pad(3)),
];

const _cursors = ['ui_reticle_cursorAction', 'ui_reticle_cursorDefault'];

/// The item `cursor` has its place `x` and `y` in shares of the view, whether
/// it is `over` something to use and whether it is the one of a `fight`. The
/// item `thing` has the `text` and the `fade` of what is under it. The list
/// `verbs` has what the player can do there, each with its `number`, `text`,
/// `selected`, place, `fade` and with a controller its `input`.
bool reticleFacts(UiScreenContext c, UiFactSink set) {
  var any = false, over = false;
  final noun = BoundAgent(c, 'ui_reticle_textNoun');
  final nounFade = noun.alpha * noun.n('textAlpha', 1);
  if (noun.shown && noun.text.isNotEmpty && nounFade > 0) {
    any = over = true;
    set('thing', 'text', noun.text);
    set('thing', 'fade', nounFade.clamp(0.0, 1.0));
  }
  for (var i = 0; i < _verbs.length; i++) {
    final (name, button) = _verbs[i];
    final v = BoundAgent(c, name);
    final fade = v.alpha * v.n('matAlpha', 1) * v.n('textAlpha', 1);
    if (!v.shown || v.text.isEmpty || fade <= 0) continue;
    any = over = true;
    // alloc: while a verb shows and changes
    final item = 'verbs#${i + 1}';
    set(item, 'number', i + 1.0);
    set(item, 'text', v.text);
    set(item, 'selected', v.color.b * 255 < 0x40);
    set(item, 'x', v.n('x', 0.5));
    set(item, 'y', v.n('y', 0.5));
    set(item, 'fade', fade.clamp(0.0, 1.0));
    if (UiActiveInput.pad) {
      final shown = UiActiveInput.bound.value.shown(button);
      final input = shown == null ? null : inputName(shown);
      if (input != null) set(item, 'input', input);
    }
  }
  for (var i = 0; i < _cursors.length; i++) {
    final p = BoundAgent(c, _cursors[i]);
    if (!p.shown) continue;
    set('cursor', 'x', p.n('x', 0.5));
    set('cursor', 'y', p.n('y', 0.5));
    set('cursor', 'over', over);
    set('cursor', 'fight', i == 0);
    return true;
  }
  return any;
}
