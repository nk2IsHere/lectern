// The things that the player can take in a fight, each in a cell of the game's
// inventory. The one in the hands has the frame of a chosen cell and the picture
// of the button that uses it.
import 'package:lectern_mod/lectern_mod.dart';

import 'fight_hint.dart' show fightInput;

/// The middle of the last cell, where the game has the icon of the weapon, the
/// width of a cell and the way from one to the next, in the units of the game's
/// screen [LOCAL S2 ui_combat.scene].
const _x = 7.17, _y = -3.58, _size = 1.26, _step = 1.42;

const _cell = 'ui_inventory_cell', _chosen = 'ui_inventory_cellSelected';

/// The textures of the cells and of the things in them, which are there before the
/// first frame. The model names the ones to show.
const slotTextures = [
  _cell,
  _chosen,
  'ui_icon_bow',
  'ui_icon_cobblestone',
  'ui_icon_dirt',
  _weapon,
  '${_weapon}_swordWooden',
  '${_weapon}_swordStone',
  '${_weapon}_swordGold',
  '${_weapon}_swordDiamond',
  '${_weapon}_swordEnchanted',
];

/// The beginning of the names of the pictures of weapons, which have a cell in
/// them.
const _weapon = 'ui_combat_weaponIcon';

/// The items of the model, from the first slot to the last, and the actions that
/// use their things.
const _slots = [('slot1', 'attack'), ('slot2', 'guard'), ('slot3', 'guard')];

/// The height of the view in the units of the game's screen.
const gameUnits = 10.795;

/// The cells of the things that the player has.
void drawSlots(ScreenValues v, Drawing to) {
  var count = 0;
  for (var i = 0; i < _slots.length; i++) {
    if (v.text(_slots[i].$1, 'icon') != null) count++;
  }
  if (count == 0) return;
  to.inPixels = true;
  var back = count;
  for (var i = 0; i < _slots.length; i++) {
    final (item, action) = _slots[i];
    final icon = v.text(item, 'icon');
    if (icon != null) {
      _slot(v, to, item, action, icon, --back, alone: count == 1);
    }
  }
  to.inPixels = false;
}

/// The cell of [item], [back] cells before the last one.
void _slot(
  ScreenValues v,
  Drawing to,
  String item,
  String action,
  String icon,
  int back, {
  required bool alone,
}) {
  final unit = to.pixelHeight / gameUnits, size = _size * unit;
  final x = to.pixelWidth / 2 + (_x - back * _step) * unit;
  final y = to.pixelHeight / 2 - _y * unit;
  final left = x - size / 2, top = y - size / 2;
  final right = x + size / 2, bottom = y + size / 2;
  final used = v.flag(item, 'chosen');
  final whole = icon.startsWith(_weapon);
  to
    ..colour(used ? 0xffffffff : 0x80ffffff)
    ..picture(
      whole ? icon : _cell,
      left,
      top,
      right,
      bottom,
      missing: 0x80202020,
    );
  if (!whole) {
    final in_ = size * 0.19;
    to.picture(icon, left + in_, top + in_, right - in_, bottom - in_);
  }
  if (used && !alone) to.picture(_chosen, left, top, right, bottom);
  // The number is at the lower right of the thing, as in Minecraft.
  if (v.has(item, 'left')) {
    to
      ..colour(0xffffffff)
      ..text(
        _count(v.number(item, 'left').round()),
        right - size * (used ? 0.2 : 0.1),
        bottom - size * 0.06,
        ax: 1,
        ay: 1,
        shadow: 3,
        opacity: used ? 1 : 0.7,
      );
  }
  if (used) {
    final input = fightInput(action, pad: to.pad);
    to.button(
      input.device,
      input.code,
      left + size * 0.86,
      top + size * 0.66,
      height: 62,
      fight: true,
    );
  }
}

/// The numbers of blocks, each a text once.
final _counts = <String>[];

String _count(int n) {
  if (n < 0 || n > 999) return '$n'; // alloc: no number of blocks
  while (_counts.length <= n) {
    _counts.add('${_counts.length}'); // alloc: a number once
  }
  return _counts[n];
}
