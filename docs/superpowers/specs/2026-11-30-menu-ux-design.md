# The menus' layout: main menu, settings, pause

Status: design (owner, 2026-11-30, from their mockups in `$MCSM_DATA/evidence/owner-menu-2026-11-30/mockup-*.jpg`); steps 1 to 5 and the brightness built.
It changes the layout of the game-wide main menu, the settings and the pause menu of the
[one UI](2026-11-29-flutter-ui-design.md); their items, texts and commands stay the game's. The end result must be
pleasing to look at and easy to use: the owner judges it by eye and by hand.

## Main menu

- One list on the left: Continue, Episodes, Save Files, Your Choices, Settings, Exit Game. Season One and Season Two
  become one entry, Episodes, which opens the one episode menu of both seasons (S2's card strip in story order).
- Nothing over the backdrop but the list: the season's title art and its characters, the Minecraft logo and the
  episode panel's gradient go.
- The backdrop is 3D: S2's main menu scene (`adv_keyArt201`) running live behind the list, S1's menu scene for S1's
  pages where it differs. Until the 3D backdrop runs well (a hidden menu session per season, its audio and input
  kept apart, the scene's load held behind the menu's own first frame), the still key art stands in.

## One tab screen for every menu

Every page of the menus but the main page's list is the settings' tab screen (owner, 2026-11-30): Settings, Save
Files (a tab per season, the save's picture and details in the panel), Your Choices (a tab per season), Credits (a tab
per season with its own credits, read at run time, and a tab of the licences of the player's code) and an episode's
More Options. They share one breadcrumb with the way back at the top left, one tab bar, one list with one value
column and one panel, and one focus look: a subtle grey fill and the yellow frame, also on buttons and on a dropdown's
values. The main page alone has the logos: mcsm's at the top left and the partners' small at the bottom left.

## Settings

- A bar along the top: Back on the left, then the tabs, one per settings page (Controls, Audio, Display, Graphics,
  Gameplay, and the pages the seasons' own settings menus have), switched with the mouse, the shoulder buttons of a
  pad or Q and E. Back replaces the Previous Menu legend at the bottom.
- The tab's settings as one scrollable list down the left, each row its label and its value (toggle, slider, choice),
  aligned left.
- A panel on the right for the setting in focus: an example of its effect (a picture or a live preview where the
  setting has one, such as render scale or subtitles' size), its description, and for Controls the remapping of
  keyboard, mouse and pad: each game action with its keys and buttons, changed by selecting it and pressing the new
  one, kept in the player's settings and applied by the player's input layer before the game reads input (the game's
  own input maps stay as they are).
- The backdrop is the main menu's when settings open from the main menu, the game itself, dimmed, when they open in
  play; no Minecraft dirt.

## Brightness, ours

- A brightness setting of our own in the Display tab for both seasons (owner, 2026-11-30): S2's Adjust Brightness is
  greyed out on PC and S1 has none. It applies to the 3D picture, not to the UI, in the renderer's last pass (our own
  programs), as a gamma curve, saved with the player's settings.
- With a setup: the first start and a "Set up" button open a calibration screen in the menus' look: a picture of
  dark and light patches (S2's own gamma screen, `Menu_Gamma` and `ui_popupGamma`, gives the layout: an image that
  should be barely visible), a slider, and Done; the panel's example shows the effect live.

## The reference: Control's options

The owner's model for the tabs and settings is the options screen of Control (Remedy;
`$MCSM_DATA/evidence/owner-menu-2026-11-30/reference-control-options.png`). From it:

- A breadcrumb at the top left: the back glyph (key and pad button) and the path, `Main Menu / Options`, the last part
  bright.
- The tabs in a row under it, the pad's LB and RB glyphs at the ends; the current tab filled light with dark text,
  the others plain text with thin separators.
- Each row a label in a fixed left column and its value in a fixed second column: a checkbox for on and off, a row
  of segments for a few choices (Small, Normal, Large, the current one outlined in the accent colour), a dropdown with
  its chevron for many choices, a slider for amounts; the row in focus brighter, a disabled row dimmed.
- A thin scrollbar between the list and the panel; the list fading out at its last visible rows.
- The panel on the right with the focused setting's description (and, ours, its example and remapping).
- Its structure and spacing only: the look on top is S2's and Minecraft's (owner, 2026-11-30), not Control's flat style (below).

## Every action answered

Every user action gets a visible answer at once, and an audible one where S2 has a sound for it (owner, 2026-11-30):

- Hover highlights the row, tab or button under the pointer; pressing shows a pressed state; releasing acts.
- Focus moves with the mouse, keys and pad alike and shows where it is at all times; the list scrolls to keep it in
  view; a tab switch, a page change and a panel's new content ease in over a short time instead of jumping.
- A change of value applies at once and shows its effect where it can (volume, subtitle size, render scale), with
  the panel's example following; nothing waits for a separate Apply.
- A disabled row says why in the panel when focused; no click or key lands without an answer.
- S2's sounds for move, press, toggle and back; answers within the frame the input arrives in.

## Pause menu

- The same family: Resume, Settings, Main Menu, Exit Game as a list on the left over the game, dimmed, no dirt;
  Settings opens the tabs above over the same backdrop.
- With Enable Developer Options on, a Developer entry in line under Exit Game opens the developer page, a screen of
  the same family (Run, Skip, Saves, Graphics) over the game (owner, 2026-12-02). Tools that serve a running game
  (dumps, frame recording, the review, the log) stay with their keys, which Controls' remapping binds.

## Hints and shades

- Every menu page has a line of its inputs at the bottom right, key caps or a pad's glyphs by the device touched
  last, switching live both ways. The tab bar's arrows have their keys beside them (owner, 2026-12-02, the brighter
  of two levels).
- A pad's glyphs are Xbox, PlayStation or Nintendo by the pad in use, which Settings > Controls > Button Prompts
  overrides (owner, 2026-12-02). The PlayStation and Nintendo face buttons are pixel-crisp in the grid of S2's
  letters; the triggers of all three sets share one shape; the middle buttons are pills.
- A row with nothing to show but its label fades the panel out; the list never moves.
- The shades that darken the backdrop under the menus' texts are light, at about 65 % of their old peak with a long
  tail (owner, 2026-12-02).

## The look

- S2's and Minecraft's look comes first (owner, 2026-11-30): Control's options give the structure and spacing, S2 and
  Minecraft give every surface. S2's blocky bitmap fonts with their drop shadows; S2's stone button and panel
  textures for tabs, rows, segments and dropdowns; S2's selection (the blue fill and the yellow frame) for focus;
  Minecraft-style pixel pieces for checkboxes, chevrons, scrollbars and slider handles drawn from S2's textures or in
  the same pixel style; S2's legend glyphs for keys and pad buttons; S2's sounds.
- The layout is ours, sized by the view's height as S2's UI is, with clear spacing, aligned edges and a consistent
  focus that the mouse, keys and a pad move alike.
- Every page is checked by eye beside the mockups and S2's own menus, and by hand with mouse, keys and a pad, before
  it lands.

## Steps

1. The main menu's list and backdrop rules (one Episodes entry, the art and logo gone, the still key art as stand-in).
2. Settings as tabs, list and detail panel, from the main menu; the game's settings pages and our own options in it.
3. Settings and the pause menu in play over the dimmed game (the mod's menu mirror gives way to these pages, driven
   by the game's own Menu_* items and commands).
4. Remapping of keyboard, mouse and pad.
5. The 3D backdrop.
