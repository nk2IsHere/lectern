// The hints of the keys at the beginning of a fight, in the look of the game's
// own notes and with the inputs that the player set.
import 'package:lectern_mod/lectern_mod.dart';

/// An input of the game that a fight reads.
typedef FightInput = ({InputDevice device, int code});

/// The game's inputs that a fight reads, by the names of its actions, for the
/// keyboard and mouse and for a pad. The triggers of a pad are 14 and 15.
const _keys = <String, FightInput>{
  'attack': (device: InputDevice.mouse, code: 1),
  'guard': (device: InputDevice.mouse, code: 2),
  'jump': (device: InputDevice.key, code: 0x20),
  'sprint': (device: InputDevice.key, code: 0x200000102),
  'sword': (device: InputDevice.key, code: 0x31),
  'bow': (device: InputDevice.key, code: 0x32),
  'blocks': (device: InputDevice.key, code: 0x33),
};
const _pad = <String, FightInput>{
  'attack': (device: InputDevice.pad, code: 15),
  'guard': (device: InputDevice.pad, code: 14),
  'jump': (device: InputDevice.pad, code: 0),
  'sprint': (device: InputDevice.pad, code: 1),
  'sword': (device: InputDevice.pad, code: 4),
  'bow': (device: InputDevice.pad, code: 5),
  'blocks': (device: InputDevice.pad, code: 5),
};

/// The game's input that does [action].
FightInput fightInput(String action, {required bool pad}) =>
    (pad ? _pad : _keys)[action]!;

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

/// The hint of a fight. It lies under the hearts and the stamina.
final class FightHint {
  String _name = '', _text = '';
  bool _pads = false;

  void draw(ScreenValues v, Drawing to) {
    final name = v.text('hint', 'name');
    if (name == null) return;
    // Some hints have the words of their place.
    final text = v.text('hint', 'text') ?? _of(name, to.pad);
    if (text.isEmpty) return;
    to.note(
      text,
      icon: 'ui_notification_iconTutorial',
      age: v.number('hint', 'age'),
      left: v.number('hint', 'left'),
      middle: 300,
      way: 0.3,
    );
  }

  String _of(String name, bool pad) {
    if (name == _name && pad == _pads) return _text;
    _name = name;
    _pads = pad;
    // alloc: another hint than before
    return _text = _made(name, pad);
  }

  static String _made(String name, bool pad) =>
      hintText(name, (action) {
        final i = fightInput(action, pad: pad);
        return Drawing.label(i.device, i.code, fight: true);
      }) ??
      '';
}
