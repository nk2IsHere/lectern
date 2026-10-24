# Mod and patch list

Things the shipped PC game (S1 GameApp.exe) does that we keep faithful in the port, but want to change later as an optional mod or patch, after porting is done (see [goal-editor](../memory/goal-editor.md)). The port's default stays the shipped behaviour; each item here becomes a switchable patch.

Add an item when the user decides "faithful now, patch later". Give the evidence that the shipped game does it, and what the patch would change.

| # | Where | Shipped behaviour (evidence) | Patch idea | Added |
|---|---|---|---|---|
| 1 | Ep102 adv_nextTimeOnMC102, Narrator lines (run 20261022-111436 dump 21) | The Narrator agent has no Dialog/speaker event in this scene, so its two lines play no voice; the exe starts none either (lines agent, harness, 2026-10-23). Ep103's next-time-on narrator speaks. | Give the Narrator the speaker event so the recorded lines play (check the recordings exist first). | 2026-10-23 |
| 2 | Male Jesse lines longer than their female-timed chore blocks (e.g. Ep102 templeHubDusk "Who is that? Oh no… it's…", 3.76 s recording in a 3.0 s block; run 20261022-111436 dump 1) | The exe mutes the line at the block end and stops it at the chore end (0x9e234b only spares lines with < 0.5 s left) (lines agent, harness, 2026-10-23). | Let the male line finish (extend the block or skip the mute for voice). | 2026-10-23 |
| 3 | Ep102 adv_magnusInterior (run 20261021-173527 dump 19, t 1339.04) | The user confirmed these as bugs of the original game (2026-10-21). | Fix after porting; re-read the dump for details. | 2026-10-21 |
| 4 | Ep102 announcer's glasses: PC data has grey DXT1 lenses; later episodes (Minecraft104) carry an ARGB8 copy with red/blue lenses, as on Xbox footage | User decision 2026-10-22: keep PC DXT1 for now. | Use the higher-quality later-episode texture copies, together with editing support. | 2026-10-22 |
| 5 | Renderer, all episodes | The shipped game renders in SDR (8-bit output). | HDR rendering and output as an optional enhancement. | 2026-10-23 |
| 6 | Reticle verb labels (run 20261022-111436 dump 11, Ep102 sorenCourtyard) | Reticle.lua's HighlightVerb turns the verb under the reticle yellow but never clears the previous one, so "Look at" and "Talk to" can both stay yellow until each one's own Deselect (ui agent, exe harness, 2026-10-24). | Clear the previous verb's highlight when a new one is highlighted. | 2026-10-24 |
| 7 | Ep102 adv_sorenInterior, cs_beginChoredMovement_16 at 1.42 s (run 20261022-111436 dump 15) | The amulet clips through the passage wall; the exe frame shows the same clip with Jesse and the camera at the same place to 4 decimals (ui agent, exe harness, 2026-10-24). | Adjust the chore's amulet placement or camera so it stays out of the wall. | 2026-10-24 |
| 8 | Controller button glyphs | The PC game ships only Xbox-style button art (ui_*_facebutton*); the port accepts PlayStation and Switch pads too (mapped by button position), so they show A/B/X/Y prompts. | PlayStation and Switch glyph sets, picked by the connected pad. | 2026-10-24 |
