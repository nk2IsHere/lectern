/// The UI mod's screens over the 3D view, drawn from the UI model that the
/// mod fills. [registerUiModScreens] registers them with the UI layer of
/// mcsm_ui in the calling isolate.
library;

import 'package:mcsm_ui/mcsm_ui.dart';

import 'src/notification_screen.dart';
import 'src/play/bound_parts.dart' show anyShown;
import 'src/play/dialog_box_screen.dart';
import 'src/play/dialog_screen.dart';
import 'src/play/hud_screen.dart';
import 'src/play/menu_screen.dart';
import 'src/play/notification_scene_screen.dart' show notificationScreenOfScene;
import 'src/play/play_assets.dart';
import 'src/play/play_screens.dart';
import 'src/play/prompt_art.dart';
import 'src/play/reticle_screen.dart';
import 'src/play/screen_facts.dart';
import 'src/play/subtitle_screen.dart';
import 'src/present/present_screens.dart';

export 'src/notification_screen.dart'
    show
        NotificationPose,
        notificationBar,
        notificationHide,
        notificationMiddle,
        notificationShow,
        notificationTextures,
        notificationTwoLines;
export 'src/play/menu_screen.dart' show menuScreen;
export 'src/play/play_assets.dart';
export 'src/play/play_screens.dart';
export 'src/play/scene_screen.dart';
export 'src/play/ui_mesh.dart';

/// Registers the UI mod's screens, their textures and their assets' reads
/// with the UI layer in this isolate and the screens' pointer maps.
void registerUiModScreens() {
  UiPointerMaps.register({
    'dialog': dialogPointerMap,
    'dialogBox': dialogBoxPointerMap,
    'menu': menuPointerMap,
  });
  UiPlatformPointer.register({'menu': anyShown, 'dialogBox': anyShown});
  UiReplaceables.register(replaceableScreens);
  UiAssets.swap = PromptArt.swap;
  DrawnScreen.note = drawnNote;
  _registerScreens();
}

void _registerScreens() => UiScreens.register(
  {
    // By the priority of the scenes they draw: the presentation scenes below
    // the rest, ui_main 20, ui_subtitle 70, ui_menuPause 100, ui_overlay 150,
    // ui_dialogBox 300 (130 in S1) [LOCAL S2 UI.lua, Subtitle.lua,
    // Menu_Pause.lua, DialogBox.lua]; the popups of the menus draw by
    // their own priorities within the screen `menu`.
    'present': presentScreen,
    'reticle': reticleScreen,
    'notification': notificationScreen,
    'ui_notification': notificationScreenOfScene,
    'dialog': dialogScreen,
    'subtitle': subtitleScreen,
    'menu': menuScreen,
    'hud': hudScreen,
    'dialogBox': dialogBoxScreen,
    ...playScreens,
  },
  textures: [...notificationTextures, ...playTextures],
  reads: [PlayAssets.reads],
);
