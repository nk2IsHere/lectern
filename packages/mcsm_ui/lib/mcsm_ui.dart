/// The game's UI in Flutter in S2's look. The theme kit reads the S2
/// season's own textures, fonts and sounds at run time. The screens show
/// the main menu, the saves and the settings from plain data, which the
/// game's own menus can fill too. The UI layer draws the game's screens
/// over the 3D view from the UI model that the game's UI mod fills.
library;

export 'src/game/notification_screen.dart' show notificationTextures;
export 'src/game/ui_layer.dart';
export 'src/game/ui_units.dart';
export 'src/menu/list_menu.dart';
export 'src/menu/side_menu.dart';
export 'src/play/menu_screen.dart' show menuScreen;
export 'src/play/play_assets.dart';
export 'src/play/play_screens.dart';
export 'src/play/scene_screen.dart';
export 'src/play/ui_mesh.dart';
export 'src/theme/ui_assets.dart';
export 'src/theme/ui_focus.dart';
export 'src/theme/ui_skin.dart';
export 'src/theme/ui_sounds.dart';
export 'src/theme/ui_text.dart';
export 'src/theme/ui_theme.dart';
export 'src/widgets/legend_popup.dart';
export 'src/widgets/list_items.dart';
