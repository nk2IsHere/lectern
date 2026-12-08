// The menus inside an episode in S2's look: the pause menu and the
// settings it opens, the controls diagram, the brightness popup and the
// popups of the menu framework, each the mirror of its hidden UI scene.
// The game's menus clone their widgets from template scenes into these
// scenes, so the mirror holds every widget a menu adds. The pause and
// settings menus draw in the layout of menu_layout.dart. The cursor's
// clicks and the keys reach the hidden buttons.
import 'package:flutter/widgets.dart';

import 'package:mcsm_ui/mcsm_ui.dart';
import '../present/mirror_screen.dart';
import 'bound_parts.dart';
import 'menu_layout.dart';
import 'play_assets.dart';
import 'popup_look.dart';
import 'scene_screen.dart';

/// The S2 meshes that draw S1's menu meshes (stems, the
/// keys in lower case) [LOCAL S1 and S2 ui_listButton, ui_listToggle,
/// ui_listSlider, ui_popup, ui_popupSplash, ui_menuPause].
/// S1's slider and toggle rows draw as S2's list button, as S1 draws them
/// with its own, the slider's bar in the atlas's dark row that its mesh's
/// texture coordinates take [LOCAL S1 ui_listSlider, ui_listToggle].
const menuMeshes = {
  'ui_menu_pause_background': 'ui_menuPause_background',
  'ui_listbutton_button': 'ui_listButton_background',
  'ui_listbuttonbig_button': 'ui_listButtonBig_background',
  'ui_listtoggle_button': 'ui_listButton_background',
  'ui_listslider_bar': 'ui_listButton_background',
  'ui_popup_button': 'ui_popupSplash_button',
  'ui_popupsplash_background': 'ui_popupSplash_imageBackground',
};

/// The meshes that draw as the session's season has them: the controls
/// diagrams, whose labels the scene places on its own picture, S1's popup
/// window, whose light panel S2's popups share, and the pictures S2 has no
/// counterpart of.
const _ownMeshes = {
  'ui_diagram_controller',
  'ui_diagram_keyboardandmouse',
  'ui_diagram_touch',
  'ui_menupause_vignette',
  'ui_popupsplash_image',
  'ui_popup_window',
  'ui_listslider_slider',
  'ui_popuprewind_window',
  'ui_popuprewind_chapter',
};

/// The legend's icons, S2's pictures of the pad's buttons and of the way
/// back, loaded with the kit [LOCAL S1 and S2 UI_Legend.lua, LegendButton.lua].
const menuTextures = [
  'ui_legend_backIcon',
  'ui_legend_faceButtonDown',
  'ui_legend_faceButtonLeft',
  'ui_legend_faceButtonRight',
  'ui_legend_faceButtonUp',
  'ui_legend_shoulderButtonLeft',
  'ui_legend_shoulderButtonRight',
  'ui_legend_triggerButtonLeft',
  'ui_legend_triggerButtonRight',
];

/// The screen of an S1 scene, its meshes drawn as S2's, and of an S2 scene.
const _menuMapped = SceneScreen(
  'menu',
  meshes: menuMeshes,
  own: _ownMeshes,
  rows: {'ui_listslider_bar': 0.5},
);
const _menu = SceneScreen('menu');

/// The legend buttons' frame meshes, which their chores size to the label.
/// The screen draws S2's legend button in their place.
const _legendMeshes = {'ui_legendbutton', 'ui_legendbuttonbig'};

/// The widget of the screen `menu`: the pause and settings menus in the
/// menus' layout over the dimmed game. The rest of its scenes (the
/// controls diagram, the popups) draw mirrored over them.
Widget menuScreen(UiScreenContext c) {
  final layout = MenuLayout.of(c);
  // Between two pages no page shows its header: the menu's own agents wait
  // for the next page, and the popups draw.
  final up = layout == null ? menuUp(c) : null;
  // Between two pages of a tab switch the page before stays.
  final kept = up != null ? MenuLayout.keptPage : null;
  final popup = menuPopupOf(c);
  final pageSkip =
      layout?.skip ?? (_, v) => v['priority'] == up || isMenuBackdrop(v);
  // The pause menu's black foreground, which the game's show and hide
  // chores fade over the whole view, draws as the shade's fade instead.
  bool skip(String name, Map<String, Object?> v) =>
      name == _foreground || pageSkip(name, v);
  final mirror = mirrorScreen(
    c,
    c.text('scene', 'season').isEmpty ? _menu : _menuMapped,
    text: _legendText,
    hide: _legendMeshes,
    skip: popup == null
        ? skip
        : (name, v) => isMenuPopupItem(name) || skip(name, v),
  );
  // The Developer entry has the focus only on the pause menu and a player's
  // row only on its page.
  if (layout == null || !layout.pause) UiDeveloperEntry.focused = false;
  if (UiPlayerRows.focused?.page case final p? when layout?.page.prefix != p) {
    UiPlayerRows.focused = null;
  }
  if (layout == null && up == null && popup == null) {
    // The menu closed: a switch on its way ends with it.
    MenuLayout.endSwitch();
    return mirror;
  }
  // The menu fades in on top of the game, snappily, where the game's own
  // show chore fades its black foreground out over the whole view (the
  // owner's note): the game stays in view under the shade. The fade plays
  // once as the menu opens; pages that follow keep this widget.
  return TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 120),
    curve: Curves.easeOut,
    builder: (_, t, child) => Opacity(opacity: t, child: child),
    child: Stack(
      children: [
        if (layout != null)
          const Positioned.fill(child: IgnorePointer(child: menuShade))
        else if (up != null)
          // Between two pages and while the menu closes the shade fades out
          // as the game's foreground fades in, over the hide chore's 0.5 s
          // in S2 and 1 s in S1 [LOCAL S1 and S2 ui_menuPause_hide.chore].
          Positioned.fill(
            child: IgnorePointer(
              child: Opacity(
                opacity: 1 - _foregroundAlpha(c),
                child: menuShade,
              ),
            ),
          ),
        if (layout != null)
          Positioned.fill(
            child: UiView(
              child: !layout.pause
                  ? _settings(c, layout)
                  : UiDeveloperEntry.pageOpen
                  ? const SizedBox.shrink()
                  : layout.pauseList(),
            ),
          )
        else if (kept != null)
          Positioned.fill(child: UiView(child: UiSettingsScreen(kept))),
        Positioned.fill(
          child: switch (layout?.pictureScale) {
            final s? when s != 1 => Transform.scale(
              scale: s,
              alignment: MenuLayout.pictureAnchor,
              child: mirror,
            ),
            _ => mirror,
          },
        ),
        if (popup != null) Positioned.fill(child: popup.build()),
      ],
    ),
  );
}

/// The settings page of [layout], drawn again on each change of the
/// player's rows.
Widget _settings(UiScreenContext c, MenuLayout layout) {
  final seen = UiPlayerRows.changed.value;
  return ListenableBuilder(
    listenable: UiPlayerRows.changed,
    builder: (_, _) => UiSettingsScreen(
      (UiPlayerRows.changed.value == seen ? layout : MenuLayout.of(c) ?? layout)
          .settings(),
    ),
  );
}

/// The pause menu's black foreground [LOCAL S1 and S2 Menu_Pause.lua,
/// ui_menuPause_show.chore, ui_menuPause_hide.chore].
const _foreground = 'ui_menuPause_fillForeground';

/// The foreground's alpha while it shows, else 0.
double _foregroundAlpha(UiScreenContext c) {
  final v = c.screen.items[_foreground]?.values;
  if (v == null || v['shown'] != true) return 0;
  return switch (v['alpha']) {
    final double a => a.clamp(0.0, 1.0),
    _ => 0,
  };
}

/// An icon of the game's text markup, `<ui_legend_backIcon.d3dtx:-15>`.
final _icon = RegExp(r'<([^>.:]+)(?:\.d3dtx)?(?::[^>]*)?>');

/// The entries of a legend text, an icon each with the label after it, as
/// UI_Legend.lua and LegendButton.lua build the text. Empty for a text
/// without icons.
List<UiLegendEntry> legendEntries(String text) {
  final marks = _icon.allMatches(text).toList();
  return [
    for (final (i, m) in marks.indexed)
      UiLegendEntry(
        stripMarkup(
          text.substring(
            m.end,
            i + 1 < marks.length ? marks[i + 1].start : text.length,
          ),
        ).trim(),
        icon: m[1],
      ),
  ];
}

/// A legend's text drawn as S2's legend buttons at the agent's place, by
/// its alignment. The game's hidden legend button takes the cursor's
/// clicks there.
Widget? _legendText(BoundAgent a, String font) {
  var entries = legendEntries(a.text);
  if (entries.isEmpty) {
    // A legend button's plain label, S1's Previous Menu, on its button.
    final mesh = a.c.value(a.name, 'mesh');
    if (mesh is! String ||
        !_legendMeshes.contains(PlayAssets.lowerOf(PlayAssets.stemOf(mesh)))) {
      return null;
    }
    entries = [UiLegendEntry(stripMarkup(a.text).trim())];
  }
  final fx = switch (a.n('align', 2).toInt()) {
    1 => 0.0,
    3 => 1.0,
    _ => 0.5,
  };
  final fy = switch (a.n('valign', 2).toInt()) {
    1 => 0.0,
    3 => 1.0,
    _ => 0.5,
  };
  return placeAt(
    a.at,
    fx,
    fy,
    Opacity(
      opacity: (a.alpha * a.n('textAlpha', 1)).clamp(0.0, 1.0),
      child: UiLegend(entries),
    ),
  );
}
