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
  'blocks': UiInput.key(0x33),
};
const _pad = {
  'attack': UiInput.pad(UiInput.padRightTrigger),
  'guard': UiInput.pad(UiInput.padLeftTrigger),
  'jump': UiInput.pad(0),
  'sprint': UiInput.pad(1),
  'sword': UiInput.pad(4),
  'bow': UiInput.pad(5),
  'blocks': UiInput.pad(5),
};

/// The text of the hint [name], in which [input] gives the label of an action.
/// Each text fits into one line of the bar, which has room for 56 letters.
String? hintText(String name, String Function(String action) input) =>
    switch (name) {
      'attack' => '${input('attack')} attacks. Wait for the bar to fill.',
      'sweep' => 'A full swing hits all enemies before you.',
      'dodge' => '${input('sprint')}: dodge, hold to sprint.',
      'guard' => 'Hold ${input('guard')} to raise the shield.',
      'parry' => '${input('guard')} just before a blow lands: parry.',
      'jump' => '${input('jump')} jumps. A swing on the way down hits harder.',
      'reuben' => 'Protect Reuben!',
      'small' => 'A small one leaps at you. ${input('sprint')}: dodge.',
      'spider' => 'Spiders leap. ${input('sprint')}: step aside.',
      'archer' => '${input('guard')} as an arrow comes: it flies back.',
      'armour' => 'Armour breaks from above, by a parry or a blast.',
      'blocks' => '${input('blocks')}: blocks to build with.',
      'build' => '${input('guard')} places a block. Jump and place to climb.',
      'bow' =>
        '${input('bow')}: the bow. Hold ${input('guard')}, let go to shoot.',
      _ => null,
    };

/// The input that does [action] now, or null where the player took it away.
UiInput? fightInput(String action) =>
    UiActiveInput.fight.shown((UiActiveInput.pad ? _pad : _keys)[action]!);

/// The label of the input that does [action] now.
String _label(String action) {
  final bound = fightInput(action);
  return bound == null
      ? 'A key of your own'
      : uiInputLabel(bound, UiActiveInput.style);
}

/// The bar of the hint in [c], or null without one. It lies under the hearts and
/// the stamina.
Widget? fightHint(UiScreenContext c) {
  final name = c.value('hint', 'name');
  if (name is! String) return null;
  // Some hints have the words of their place.
  final own = c.value('hint', 'text');
  final text = own is String ? own : hintText(name, _label);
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
