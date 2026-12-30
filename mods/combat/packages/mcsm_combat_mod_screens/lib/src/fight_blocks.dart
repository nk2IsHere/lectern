// The number of the blocks that the player has, in a cell beside the weapon.
import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

/// The middle of the cell and its width in the units of the game's screen. It is
/// as large as the icon of the weapon and stands to the left of it [LOCAL S2
/// ui_combat.scene].
const _x = 5.72, _y = -3.58, _size = 1.26;

/// The textures of the cell. That of the block comes from the model.
const blockTextures = ['ui_inventory_cell'];

/// The cell of the blocks in [c], or null in a fight without them.
Widget? blocksCell(UiScreenContext c) {
  final icon = c.value('blocks', 'icon');
  if (icon is! String) return null;
  final u = c.units, left = c.number('blocks', 'left').round();
  final size = u.px(_size), shown = left > 0 ? 1.0 : 0.45;
  return Positioned.fromRect(
    rect: Rect.fromCenter(center: u.at(_x, _y), width: size, height: size),
    child: Stack(
      children: [
        Positioned.fill(
          child: UiImage(
            blockTextures.first,
            nearest: true,
            opacity: shown,
            fallback: const Color(0x80202020),
          ),
        ),
        Positioned.fill(
          child: Padding(
            padding: EdgeInsets.all(size * 0.19),
            child: UiImage(
              icon,
              nearest: true,
              opacity: shown,
              fallback: const Color(0x00000000),
            ),
          ),
        ),
        // The number is at the lower right of the thing, as in Minecraft.
        Positioned(
          right: size * 0.1,
          bottom: size * 0.04,
          child: UiText(
            '$left',
            style: const UiTextStyle(
              font: 'GameplayBodyMedium',
              shadowHeight: 3,
            ),
          ),
        ),
      ],
    ),
  );
}
