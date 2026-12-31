// The screens of play drawn from the game's hidden UI scenes: the dialog,
// the reticle, the notifications and the HUD drawn piece by piece, and
// QTEs, struggles, health, death, crafting, inventory and the rest, each the
// mirror of one hidden UI scene ([SceneScreen]).
import 'dart:ui' show PictureRecorder;

import 'package:flutter/widgets.dart';

import 'package:mcsm_ui/mcsm_ui.dart';
import '../notification_screen.dart' show notificationTextures;
import '../present/mirror_screen.dart';
import 'bound_parts.dart';
import 'dialog_box_screen.dart';
import 'dialog_screen.dart';
import 'hud_screen.dart';
import 'menu_screen.dart';
import 'play_assets.dart';
import 'prompt_art.dart';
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

/// The textures of S1's QTE prompts by the textures of S2's prompt parts
/// that stand for them, in lower case: S1's show and timed chores hide,
/// move and scale S1's, and S2's parts follow [LOCAL S1
/// ui_action_promptShowTimedKeyboardQ.chore, S1 and S2
/// PromptKeyboardProgress textures, the same flipbook].
final lookTextures = {
  'ui_quicktimeevent_promptkeyboardqprogress':
      'ui_action_PromptKeyboardProgressQ',
  'ui_quicktimeevent_promptkeyboardqfill': 'ui_action_PromptKeyboardFillQ',
  'ui_quicktimeevent_promptkeyboardeprogress':
      'ui_action_PromptKeyboardProgressE',
  'ui_quicktimeevent_promptkeyboardefill': 'ui_action_PromptKeyboardFillE',
  'ui_quicktimeevent_promptkeyboardinner': 'ui_action_PromptKeyboardText',
  for (final d in ['Up', 'Down', 'Left', 'Right']) ...{
    'ui_quicktimeevent_promptfacebutton${d.toLowerCase()}progress':
        'ui_action_PromptFacebuttonProgress$d',
    'ui_quicktimeevent_promptfacebutton${d.toLowerCase()}fill':
        'ui_action_PromptFacebuttonFill$d',
    'ui_quicktimeevent_promptfacebutton${d.toLowerCase()}inner':
        'ui_action_PromptFacebuttonFacebutton$d',
  },
  // S1's recipe page has a texture a holder, S2's one texture on nine
  // materials, and both games' Crafting.lua fill the holders in the same
  // order, the bottom row first [LOCAL S1 and S2 Crafting.lua
  // Crafting_SetRecipeIndex, ui_crafting_recipe.d3dmesh].
  for (var k = 0; k < 9; k++)
    k == 0 ? 'ui_crafting_recipeholder1' : 'ui_crafting_recipeholder1#$k':
        'ui_crafting_recipeHolder${k + 1}',
};

/// The meshes that draw as the session's season has them: S1's panic
/// meter squares carry their red in their own textures, where S2's take it
/// from their material's colour [LOCAL S1 and S2 ui_panicMeter]. S1's
/// struggle meter is a thin band that follows S1's key and starts under
/// the pointer, where S2's is a wider ring [LOCAL S1
/// ui_struggle_mashProgressFill, Ep101 route A's shipped frames at 536.5 to
/// 556 s].
const _ownPlay = {
  'ui_struggle_mashprogressfill',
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
    name: (c) => _playScreen(c, _sceneOf(name)),
};

SceneScreen _sceneOf(String name) => SceneScreen(
  name,
  meshes: lookMeshes,
  own: _ownPlay,
  textures: lookTextures,
  ownParts: const {'ui_action_pointer'},
);

/// The meshes that [preparePlayScreen] has seen in each season's look.
final _prepared = <(String?, String)>{};

/// Reads the meshes and the textures of what the play screen [name] shows, as a
/// mod draws in its place. Each is drawn once and shown nowhere.
void preparePlayScreen(String name, UiScreenContext c) {
  final s2 = c.season;
  if (s2 == null) return;
  SceneScreenPainter? painter;
  for (final item in c.screen.items.values) {
    final v = item.values, mesh = v['mesh'];
    if (v['shown'] != true || mesh is! String) continue;
    if (!_prepared.add((s2, mesh))) continue;
    // alloc: once for each mesh
    final canvas = Canvas(PictureRecorder());
    (painter ??= _painterOf(
      name,
      c,
      s2,
    )).drawAgent(canvas, c.units.screen.size, v);
  }
}

// alloc-cold: once for each mesh
SceneScreenPainter _painterOf(String name, UiScreenContext c, String s2) {
  PromptArt.use(c);
  final look = PlayAssets.of([s2]), season = c.text('scene', 'season');
  return SceneScreenPainter(
    screen: c.screen,
    spec: _sceneOf(name),
    look: look,
    own: season.isEmpty
        ? look
        : PlayAssets.of(['${s2.substring(0, s2.lastIndexOf('/'))}/$season']),
    linearBlend: c.linearBlend,
  );
}

/// A play screen draws as a mirror: its meshes in S2's look and its texts
/// (the death screen's title) in S2's bitmap fonts. Its texts' button
/// pictures (S1's crafting legend) take the pad's style from the prompt
/// art of its overlay, as the notifications' do, also before any of its
/// meshes drew.
Widget _playScreen(UiScreenContext c, SceneScreen screen) {
  PromptArt.use(c);
  return mirrorScreen(c, screen, text: _recipeTitle);
}

/// S1's recipe title draws as S2's on S2's page: black with a white shadow
/// 2 pixels high, 2.15 units above the page's node where S1's sits 1.05
/// above S1's. S1's white title without a shadow suits S1's own page and
/// is lost on S2's parchment, over the top of S2's grid [LOCAL S1
/// ui_crafting.scene, ui_crafting_recipeHeader; S2 ui_crafting.scene,
/// ui_crafting_recipeHeader.prop, ui_text.prop].
Widget? _recipeTitle(BoundAgent a, String font) =>
    // game-name: only S1's title has the white, shadowless style traced above.
    a.name == 'ui_crafting_recipeHeader' && a.c.text('scene', 'season') == 's1'
    ? boundText(
        a,
        font: font,
        color: const Color(0xFF000000),
        shadow: const Color(0xFFFFFFFF),
        lift: 2.15 - 1.05,
      )
    : null;
