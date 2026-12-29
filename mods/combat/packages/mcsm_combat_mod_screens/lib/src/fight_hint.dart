// The hints of the keys at the beginning of a fight, in the look of the game's
// own notes and with the inputs that the player set.
import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_ui_mod_screens/mcsm_ui_mod_screens.dart'
    show
        notificationBar,
        notificationHide,
        notificationMiddle,
        notificationShow;

/// The game's inputs that a fight reads, by the names of its actions, for the
/// keyboard and mouse and for a pad.
const _keys = {
  'attack': UiInput.mouse(1),
  'guard': UiInput.mouse(2),
  'jump': UiInput.key(0x20),
  'sprint': UiInput.key(0x200000102),
  'sword': UiInput.key(0x31),
  'bow': UiInput.key(0x32),
};
const _pad = {
  'attack': UiInput.pad(UiInput.padRightTrigger),
  'guard': UiInput.pad(UiInput.padLeftTrigger),
  'jump': UiInput.pad(0),
  'sprint': UiInput.pad(1),
  'sword': UiInput.pad(5),
  'bow': UiInput.pad(5),
};

/// The text of the hint [name], in which [input] gives the label of an action.
String? hintText(
  String name,
  String Function(String action) input,
) => switch (name) {
  'attack' =>
    '${input('attack')} attacks. Wait until the bar under the crosshair is full.',
  'sweep' => 'A full swing on the ground hits all enemies before you.',
  'dodge' => '${input('sprint')}: dodge, hold to sprint.',
  'guard' => 'Hold ${input('guard')} to raise the shield.',
  'parry' =>
    'Press ${input('guard')} just before a blow lands. The enemy is open then.',
  'jump' =>
    '${input('jump')} jumps. A full swing on the way down is a critical hit.',
  'small' =>
    'The small ones leap at you. Get out of the way with ${input('sprint')}.',
  'archer' =>
    'Press ${input('guard')} as an arrow comes to send it back, or dodge it.',
  'armour' =>
    'Its armour holds a blow. Strike from above, parry it or let a creeper '
        'break it.',
  'bow' =>
    '${input('bow')} takes the bow. Hold ${input('guard')} to draw and let '
        'go to shoot.',
  _ => null,
};

/// The label of the input that does [action] now.
String _label(String action) {
  final pad = UiActiveInput.pad;
  final input = (pad ? _pad : _keys)[action]!;
  final bound = UiActiveInput.fight.shown(input);
  return bound == null
      ? 'A key of your own'
      : uiInputLabel(bound, UiActiveInput.style);
}

/// The bar of the hint in [c], or null without one. It lies under the hearts and
/// the stamina.
Widget? fightHint(UiScreenContext c) {
  final name = c.value('hint', 'name');
  if (name is! String) return null;
  final text = hintText(name, _label);
  if (text == null) return null;
  final left = c.number('hint', 'left');
  final pose = left < 0.5
      ? notificationHide(0.5 - left)
      : notificationShow(c.number('hint', 'age'));
  // The game's own notes come from above the frame, over the hearts.
  final slid = notificationMiddle(pose.y) - notificationMiddle(4.4);
  return notificationBar(
    text: text,
    icon: 'ui_notification_iconTutorial',
    alpha: pose.alpha,
    textAlpha: pose.textAlpha,
    textOffset: pose.textOffset,
    middle: 300 + slid * 0.3,
    linear: c.linearBlend,
  );
}
