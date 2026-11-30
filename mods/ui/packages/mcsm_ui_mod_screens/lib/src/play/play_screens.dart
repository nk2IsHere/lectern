// The screens of play drawn from the game's hidden UI scenes: the dialog,
// the reticle, the notifications and the HUD drawn piece by piece, and
// QTEs, struggles, health, death, crafting, inventory and the rest, each the
// mirror of one hidden UI scene ([SceneScreen]).
import 'package:flutter/widgets.dart';

import 'package:mcsm_ui/mcsm_ui.dart';
import '../notification_screen.dart' show notificationTextures;
import '../present/mirror_screen.dart';
import 'dialog_box_screen.dart';
import 'dialog_screen.dart';
import 'hud_screen.dart';
import 'menu_screen.dart';
import 'reticle_verbs.dart';
import 'scene_screen.dart';

/// The textures the screens of play draw, for the kit to load.
const playTextures = [
  ...DialogPieces.textures,
  ...notificationTextures,
  ...dialogBoxTextures,
  ...hudTextures,
  ...menuTextures,
  ...reticleVerbTextures,
];

/// The S2 meshes that stand for S1's play meshes of another name. An S1
/// mesh whose name S2 also has draws as S2's. S1's struggle pointer keeps
/// its own: its texture's margin makes S2's tight one far too large.
const lookMeshes = {
  'ui_action_promptfacebutton': 'ui_quicktimeEvent_promptFacebutton',
  'ui_action_promptfacebuttondown': 'ui_quicktimeEvent_promptFacebuttonDown',
  'ui_action_promptfacebuttonleft': 'ui_quicktimeEvent_promptFacebuttonLeft',
  'ui_action_promptfacebuttonright': 'ui_quicktimeEvent_promptFacebuttonRight',
  'ui_action_promptfacebuttonup': 'ui_quicktimeEvent_promptFacebuttonUp',
  'ui_action_promptkeyboarddown': 'ui_quicktimeEvent_promptKeyboardDown',
  'ui_action_promptkeyboarde': 'ui_quicktimeEvent_promptKeyboardE',
  'ui_action_promptkeyboardleft': 'ui_quicktimeEvent_promptKeyboardLeft',
  'ui_action_promptkeyboardq': 'ui_quicktimeEvent_promptKeyboardQ',
  'ui_action_promptkeyboardright': 'ui_quicktimeEvent_promptKeyboardRight',
  'ui_action_promptkeyboardup': 'ui_quicktimeEvent_promptKeyboardUp',
  'ui_struggle_mashprogressfill': 'ui_quicktimeEvent_struggleMashProgressFill',
  'ui_struggle_touchfinish': 'ui_quicktimeEvent_struggleMashFinishTouch',
};

/// The meshes that draw as the session's season has them: S1's panic
/// meter squares carry their red in their own textures, where S2's take it
/// from their material's colour [LOCAL S1 and S2 ui_panicMeter].
const _ownPlay = {
  'ui_panicmeter_squaregroup01',
  'ui_panicmeter_squaregroup02',
  'ui_panicmeter_squaregroup03',
  'ui_panicmeter_squaregroup04',
  'ui_panicmeter_squaregroup05',
  'ui_panicmeter_squaregroup06',
};

/// The play screens by the names the UI mod opens them with. A screen's
/// item `scene` holds `shown` (its scene draws) and `season` (`s1` for a
/// scene of S1, drawn with S2's meshes in place of S1's).
final Map<String, UiScreenBuilder> playScreens = {
  for (final name in const [
    'qte',
    'struggle',
    'health',
    'death',
    'combat',
    'pressAndHold',
    'peek',
    'panicMeter',
    'fryingPan',
    'station',
    'inventory',
    'crafting',
    'freeBuild',
    'airBubbles',
    'harperVR',
  ])
    name: (c) =>
        _playScreen(c, SceneScreen(name, meshes: lookMeshes, own: _ownPlay)),
};

/// A play screen draws as a mirror: its meshes in S2's look and its texts
/// (the death screen's title) in S2's bitmap fonts.
Widget _playScreen(UiScreenContext c, SceneScreen screen) =>
    mirrorScreen(c, screen);
