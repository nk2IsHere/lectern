/// The combat mod's screen over a fight, drawn from the facts that the mod's
/// part of the game writes. [registerCombatModScreens] registers it with the UI
/// layer of mcsm_ui in the calling isolate.
library;

import 'package:mcsm_ui/mcsm_ui.dart';

import 'src/fight_blocks.dart';
import 'src/fight_screen.dart';

export 'src/fight_hint.dart' show hintText;
export 'src/fight_screen.dart';

/// Registers the screen of a fight.
void registerCombatModScreens() => UiScreens.register({
  'fight': (c) => FightScreen(c),
}, textures: blockTextures);
