# The presentation scenes: cards, credits and the end of episode

Which `ui_*` presentation scenes each season opens in its episodes on a PC, what animates them and in which order.

## S2's previously on [LOCAL mcsm s2 PreviouslyOn.lua, ui_previouslyOn.chore] [ORACLE2 ep203 Previously On]

- `PreviouslyOn.lua` of Ep202 to Ep205 adds `ui_previouslyOn` when it loads; the recap's cutscene chore `env_previouslyOn_cs_previouslyOn_1` (6.25 s in Ep202, 6.815 s in Ep203, 4.565 s in Ep204) plays `ui_previouslyOn.chore` on the scene's four agents.
- `ui_previouslyOn_fillForeground` (black, Render Layer 1) has Render Constant Alpha 1 at 0 s, 0 from 2.5 s to 5.25 s and 1 again at 6.25 s; `ui_previouslyOn_fillBackground` (black, layer −1) stays.
- `ui_previouslyOn_titleLogo` fades in by its material's alpha (`material_ui_base - Alpha`, 0 to 1 from 0 to 2.5 s) and grows by Render Global Scale from 1 to 1.06 over 6.25 s.
- `ui_previouslyOn_text` ("Previously on", GameplayDisplayMedium) moves from z 0 to z 3 over 6.25 s, toward the UI camera.
- The exe draws the card in its 16:9 view, the episode's aspect ratio (`RenderSetAspectRatio(1.7777778)` in `EpisodeSystem.lua`), letterboxed in a 16:10 window.
- Ep201's recap (`PreviouslyOnMC201.lua`) adds `ui_fryingPan` and no `ui_previouslyOn`.

## S2's next time on and end of episode [LOCAL mcsm s2 NextTimeOn*.lua, Menu_EndEpisode.lua, Credits.lua, Menu_Credits.lua] [ORACLE2 ep202 Next Time On] [ORACLE2 ep203 Next Time On]

- `NextTimeOn`, `NextTimeOnMC201` and `NextTimeOnMC203` call `Menu_EndEpisode` before `Game_StartScene`, so the end of episode comes first and the next time on's cutscene plays after the stats' Continue.
- `Menu_EndEpisode` shows `ui_menuEndOfEpisode` with the episode's title (`title_episode<n>`) for `ui_menuEndOfEpisode_titleCard.chore` (5 s), then `ui_creditsClosing` and `ui_stats` side by side: `Menu_ShowCreditsEnd` scrolls the credits right-aligned, 4.1 units wide, beside the stats, and `ui_closingCredits.chore` runs 240 s.
- `Credits` fills `ui_creditsClosing_text` from the episode's `ui_credits<n>.dlog` at run time and moves it every frame by `Credits - Percent`; `ui_creditsClosing_gradientTop` and `_gradientBottom` (Render Layer 1000) fade it at the top and bottom.
- Menu_Stats makes the stats' agents in `ui_stats` from Lua; offline it shows `ui_stats_backgroundOffline` behind its warning.
- `NextTimeOnMC203` adds `ui_nextTimeOn`, but no chore, dialog or Lua of S2 shows its agents (`ui_nextTimeOn.chore` has no user), and the exe's frames of Ep203's next time on show no card.
- `NextTimeOnMC201` adds `ui_nextTimeOnOverlay.scene`, which no S2 install file holds; `NextTimeOn` of Ep202 and Ep204 adds no UI scene; Ep205 has no next time on.

## S2 scenes not shown on a PC [LOCAL mcsm s2]

- `ui_titleCard`: `TitleCard.lua` only preloads it at each scene open; `TitleCard_Show` has no caller.
- `ui_locationCard`, `ui_creditsOpening`: no Lua, chore, dialog or flow names them or their agents. The opening credits are text agents of the 3D scenes (`ui_creditsOpening_*` in `adv_underneathTower` and others).
- `ui_letterbox`: `CameraOverlay.lua` adds the scene of a camera whose props have `cam_overlay.prop` as a parent, and no prop or agent of Ep201 to Ep205 has.
- `ui_vignette`: `Game.lua` calls `Vignette_Show` in cutscene mode only on a touch platform (`IsPlatformTouch`).
- `ui_videoPlayer`: `Menu_VideoPlayer` is opened from the main menu's extras only.

## S1 [LOCAL mcsm s1 NextTimeOn.lua, Menu_EndEpisode.lua, Vignette.lua, WildernessMine.lua] [ORACLE ep101 Next Time On]

- `NextTimeOn` of Ep101, Ep102, Ep103 and Ep106 plays `ui_nextTimeOn.chore` (6.25 s) on `ui_nextTimeOn`, removes the scene and starts the cutscene; Ep105's `VillagePyramidBeacon` adds the scene with its Runtime: Visible off.
- After the cutscene `Menu_EndEpisode` shows `ui_menuEndOfEpisode` over `ui_credits`, a 3D mine with lights and a cart; the stats (`ui_stats`, `ui_cubeStat`) show only while `MenuUtils_PlatformIsConnectedToInternet` holds, else the offline popup.
- `ui_previouslyOn` and `ui_titleCard` are not added in any episode; S1's recaps are 3D scenes.
- `WildernessMine.lua` adds `ui_openingCredits`, whose agents stay hidden; Ep107's opening credits are text agents of `adv_portalHallway`.
- `Vignette.lua` adds `ui_vignette`, and `Vignette_Show` runs only on a touch platform.
