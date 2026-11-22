# S2's overlays: the save indicator and the loading screen

How Minecraft2.exe shows its T3Overlay files: the chest with the arrow after each save, the loading screen at a scene's script reset, and the overlays Lua names.
The port's side is in [s2](../../areas/s2.md) "The look" and [pipeline](../../areas/pipeline.md) "Slicing S2".

## The files [LOCAL mcsm json s2]

- S2 ships six `.overlay` files (T3OverlayData): `ui_autoSave`, `ui_loadingScreen`, `ui_loadingScreenWhite`, `ui_cloudSavingSuccess`, `ui_cloudSavingFail` and `ui_videoPlayer_buffering`; S1 ships the first five too.
- An overlay holds sprite objects (T3OverlaySpriteParams: a ParticleSprite, a place and size as fractions of the view, an animation name, a speed in frames per second, flags), text objects (all empty in the shipped files) and T3OverlayParams: a background texture, a chore, a minimum display time and a fade time.
- `ui_autoSave.overlay`: `ui_autoSaveIcon.sprite` (a 4 × 4 grid of `ui_autoSaveIcon.d3dtx`, sprite size 1.45 × 1.3, animation `default` of 16 cells, blend mode 1) at (0.871, 0.37), size (0.075, 0.15), 24 cells a second, looping; no background; minimum display 1.5 s, fade 0.5 s.
- `ui_loadingScreen.overlay`: `ui_loadingScreenIcon.sprite` (a 3 × 3 grid, 8 cells) at (0.9, 0.833), size (0.05, 0.09), 8 cells a second, looping; background `ui_loadingScreenBackgroundBlack.d3dtx`; minimum display 1.5 s, fade 0.75 s. `ui_loadingScreenWhite` is the same over `color_FFFFFF.d3dtx`.
- `_project.lua` sets the prefs `Loading Screen Overlay` = `ui_loadingScreen.overlay` and `Save Overlay` = `ui_autoSave.overlay`; the exe keeps each as a `GlobalPrefsObject<Handle<T3OverlayData>>`. [EXE2 0x14000f570, 0x14000f5e0]

## Lua [EXE2 0x14050f7e0, 0x14050f860, 0x14050f8e0, 0x14050f970, 0x14050fa40, 0x14050fa90]

- `OverlayShow(overlay, bShow)` asks the manager to show (mode 0) or hide (mode 2) the overlay; `OverlayBump(overlay, t)` and `OverlayBumpOnHitch(overlay, t)` queue a bump and a hitch bump.
- `OverlayShowLoadingScreen(true)` shows the `Loading Screen Overlay` pref's overlay (mode 0); `false` sets that overlay's hide countdown to at least 4 and queues nothing.
- `OverlayIsShowing` and `OverlayIsLoadingScreenShowing` answer the overlay's main-thread "showing" flag.
- `_system.lua` calls `OverlayShowLoadingScreen(true)` on every Lua state it starts (the boot and each `LoadScript` reset), and `Callback.lua`'s `EngineOnSceneOpenFinished` calls `OverlayShowLoadingScreen(false)`; UI.lua ignores the menu button while the loading screen shows. [LOCAL s2_view]

## The save indicator [EXE2 0x1401d8630, 0x1401d8680, 0x1401d5e50, 0x1401d6d90]

- Every save path (SaveLoadPreSave/PostSave, SaveGame, SaveGameToBundle) counts its depth in one counter; the first of nested saves shows the `Save Overlay` pref's overlay with mode 1, and the last one's end shows it with mode 2.
- The saves are synchronous, so both requests reach the render update of the same frame: the show gives the overlay its minimum display time, the hide drops its visibility, and it draws for its 1.5 s at full alpha and then stops; the fade time plays no part for an overlay without a background.

## The manager [EXE2 0x140188280, 0x140188320, 0x140188e20, 0x1401891f0, 0x140189440]

- Show (0x140188280) finds the overlay's instance, making one unless the mode is 2, marks it showing, clears its hide countdown and queues a show command with the mode; a hide of an overlay never shown does nothing.
- After each frame's render submission, the main thread's update (0x140188e20, called from the frame at 0x1401275cd with the frame's "rendered" flag) clears the showing flag of instances the render side dropped, and on a rendered frame counts each hide countdown down and queues a mode-2 show when it reaches 0.
- So `OverlayShowLoadingScreen(false)` hides the loading screen four rendered frames later.

## The render update [EXE2 0x140188560, 0x1405284a0, 0x140528410, 0x1405283b0]

- The render thread runs the update (0x140188560, from its loop at 0x14018b61c) once per render frame with its own wall-clock step from QueryPerformanceCounter, including the frames it presents while the main thread loads; so in the exe the overlays' timing follows the wall clock, not the game's fixed step.
- An overlay object has a time left, a visibility and a running time; showing it (0x140528410) gives it its minimum display time when it was idle (no time left and hidden); a bump (0x1405283b0) does the same and then keeps at least the bump.
- Each frame it takes `dt` off the time left (not below 0); while it has time left or is visible its running time grows by `dt` and its objects draw; an instance with no time left, hidden and no hitch bump leaves the render list.
- The loading screen's fade is the manager's own: a state (0 none, 1 to black, 2 overlay in, 3 overlay out, 4 from black), a value and a rate of 1 / max(fade time, 1e-6), stepped at the update's top by `dt · rate`.
  - State 1 lowers the value to 0 then goes to 2; state 2 raises it to 1 then goes to 0; state 3 lowers it to 0 then goes to 4; state 4 raises it to 1, then goes to 0 and releases the overlay (hidden, no time left).
  - A mode-0 show of an overlay with a background makes it the loading overlay: state 0 → 1 (value 1), 1 and 4 → 1, 2 and 3 → 2 (value 0).
  - A mode-2 hide of the loading overlay while it is visible: state 0 → 3 (value 1), 2 and 3 → 3, 1 and 4 → 4; then a bump by the fade time.
  - The fade's black ("Progress Overlay") is a black fill with alpha 1 − value in states 1 and 4, and alpha 1 in state 3, drawn before the overlays.
  - The loading overlay draws with alpha 0 in states 1 and 4 and in the frame it is shown, with the value in states 2 and 3, and with 1 otherwise; every other overlay draws its sprites with alpha 1 and its background and texts with 0.
- So the loading screen fades the frame to black, fades itself in (its opaque black background and the icon), holds, and on its hide fades the icon out over black and then the black away, each fade taking the fade time.

## Drawing [EXE2 0x140527560, 0x140527cf0, 0x140527dd0, 0x140528c70]

- An overlay's objects draw in the order they were made: the background, then the sprites, then the texts; each draws when its alpha (its colour's alpha · its animated alpha · the overlay's alpha) is above 1e-6.
- The background covers the view with its texture, opaque, its colour (1, 1, 1) scaled by the alpha and alpha 1.
- A sprite takes cell `trunc(speed · running time)` of its animation, modulo the cell count when its flags' bit 0 loops it, else the last; its grid cell is `(cell mod columns) / columns` across and `(cell div rows) / rows` down (rows, not columns: every shipped grid is square).
- Its rectangle starts at its place (fractions of the view, from the top left) and is `size · sprite size` of the view's width and height; its colour is white with its alpha, blended by its sprite's blend mode (1: alpha).
- Measured on the exe's 1280 × 800 back buffer with the game's 1280 × 720 view at y = 40: the save icon's texels at x 1161–1207, y 340–419 and the spinner's at 1156–1211, 643–698, inside the rectangles these rules give in the view. [ORACLE2 ep201 new game, the caves' swap]
- Whether the overlay pass draws before or after the cursor is not traced. [INF]

## S1 [LOCAL mcsm slice s1 ep107] [ORACLE ep107 adv_labMesaInterior]

- GameApp.exe keeps the same prefs in `project_overlay.prop` (`Save Overlay` = `ui_autoSave.overlay`, `Loading Screen Overlay` = `ui_loadingScreen.overlay`), and its `SaveLoad.lua` saves through `SaveLoadPreSave`/`SaveLoadPostSave` as S2's.
- S1's `ui_autoSave.overlay`: `ui_autoSaveIcon.sprite` (a 4 × 4 grid of the 512² `ui_autoSaveIcon.d3dtx`, linear and clamped, sprite size 1 × 1, 16 cells, blend mode 1) at (0.87, 0.36), size (0.114, 0.194), 16 cells a second, looping; no background; minimum display 1.5 s, fade 0.5 s.
- GameApp.exe draws it by the rules above: Lab Interior's debug start saves (`SaveLoad_Checkpoint` for `cs_enter`) two frames after the scene is active, and the icon shows from that frame for 34 frames stepped at 1/30 s (its 1.5 s run on the render thread's wall clock), its texels at x 931–967, y 331–392 of the 1024 × 768 back buffer with the 16:9 view at y 96, inside the rectangle the rules give (x 891–1008, y 303–415).
- In those frames GameApp.exe also shows its loading screen (black, the spinner's texels at x 926–969, y 580–624, inside `ui_loadingScreen`'s rectangle): S1's `_system.lua` calls `OverlayShowLoadingScreen(true)` at each Lua state's start and `Callback.lua` hides it as S2's do.
