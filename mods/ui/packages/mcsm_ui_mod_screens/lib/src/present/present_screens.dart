// The presentation screens: the recap and next episode cards, the credits
// and the end of episode with its stats, each scene mirrored whole from the
// game's hidden UI scenes into the screen `present`.
import 'package:flutter/widgets.dart';

import 'package:mcsm_ui/mcsm_ui.dart';
import '../play/scene_screen.dart';
import 'mirror_screen.dart';

/// The meshes that draw as the session's season has them: a season's
/// title logos and the end of episode's backdrop (stems in lower case).
const _ownMeshes = {
  'ui_previouslyon_titlelogo',
  'ui_nexttimeon_titlelogo',
  'ui_menuendofepisode_background',
};

const _present = SceneScreen('present', own: _ownMeshes);

/// The screen `present`.
Widget presentScreen(UiScreenContext c) => mirrorScreen(c, _present);
