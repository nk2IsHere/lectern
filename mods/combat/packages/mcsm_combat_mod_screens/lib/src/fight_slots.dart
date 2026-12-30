// The things that the player can take in a fight, each in a cell of the game's
// inventory. The one in the hands has the frame of a chosen cell and the picture
// of the button that uses it.
import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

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

/// The cells of the things that the player has in [c].
List<Widget> slotCells(UiScreenContext c) {
  final has = [
    for (final s in _slots)
      if (c.value(s.$1, 'icon') is String) s,
  ];
  return [
    for (final (i, (item, action)) in has.indexed)
      _slot(c, item, action, has.length - 1 - i, alone: has.length == 1),
  ];
}

/// The cell of [item], [back] cells before the last one.
Widget _slot(
  UiScreenContext c,
  String item,
  String action,
  int back, {
  required bool alone,
}) {
  final u = c.units, size = u.px(_size);
  final icon = c.value(item, 'icon')! as String;
  final used = c.value(item, 'chosen') == true;
  final left = c.value(item, 'left');
  final shown = used ? 1.0 : 0.5;
  final whole = icon.startsWith(_weapon);
  Widget image(String name, {Color? fallback}) => UiImage(
    name,
    nearest: true,
    opacity: shown,
    fallback: fallback ?? const Color(0x00000000),
  );
  final input = used ? fightInput(action) : null;
  return Positioned.fromRect(
    key: ValueKey(item),
    rect: Rect.fromCenter(
      center: u.at(_x - back * _step, _y),
      width: size,
      height: size,
    ),
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: image(whole ? icon : _cell, fallback: const Color(0x80202020)),
        ),
        if (!whole)
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.all(size * 0.19),
              child: image(icon),
            ),
          ),
        if (used && !alone) Positioned.fill(child: image(_chosen)),
        // The number is at the lower right of the thing, as in Minecraft.
        if (left is num)
          Positioned(
            right: size * (used ? 0.2 : 0.1),
            bottom: size * 0.06,
            child: Opacity(
              opacity: used ? 1 : 0.7,
              child: UiText(
                '${left.round()}',
                style: const UiTextStyle(
                  font: 'GameplayBodyMedium',
                  shadowHeight: 3,
                ),
              ),
            ),
          ),
        if (input != null)
          Positioned(
            left: size * 0.86,
            top: size * 0.66,
            child: UiInputGlyph(input, height: 62),
          ),
      ],
    ),
  );
}
