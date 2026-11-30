// The screens of play drawn from the game's hidden UI scenes: the dialog,
// the reticle, the notifications and the HUD drawn piece by piece, and
// QTEs, struggles, health, death, crafting, inventory and the rest, each the
// mirror of one hidden UI scene ([SceneScreen]).
import 'package:flutter/widgets.dart';

import '../game/ui_layer.dart';
import 'dialog_box_screen.dart';
import 'dialog_screen.dart';
import 'hud_screen.dart';
import 'notification_scene_screen.dart';
import 'pause_screen.dart';
import 'play_assets.dart';
import 'reticle_screen.dart';
import 'scene_screen.dart';

/// The textures the screens of play draw, for the kit to load.
const playTextures = [
  ...DialogPieces.textures,
  ...notificationTextures,
  ...dialogBoxTextures,
  ...ReticlePieces.textures,
  ...hudTextures,
  ...pauseTextures,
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
    name: (c) => _playScreen(c, SceneScreen(name, meshes: lookMeshes)),
};

Widget _playScreen(UiScreenContext c, SceneScreen screen) {
  final s2 = c.season;
  final look = PlayAssets.of(s2 == null ? const [] : [s2]);
  final season = c.text('scene', 'season');
  final own = season.isEmpty || s2 == null
      ? look
      : PlayAssets.of(['${s2.substring(0, s2.lastIndexOf('/'))}/$season']);
  return IgnorePointer(
    child: CustomPaint(
      size: Size.infinite,
      painter: SceneScreenPainter(
        screen: c.screen,
        spec: screen,
        look: look,
        own: own,
        repaint: Listenable.merge([look.changed, own.changed]),
      ),
    ),
  );
}
