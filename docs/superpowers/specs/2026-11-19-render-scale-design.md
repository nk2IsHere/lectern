# Render scale

The owner, 2026-11-19: add a render scale option.
At the play window (3600 × 2070) the frame's own GPU time is what holds the rate ([GPU frame cuts](2026-11-19-gpu-frame-cuts-design.md)), and nearly all of it is per-pixel work of the 3D view.
A render scale lets the player trade the 3D view's sharpness for frame rate without changing the window; the default stays 100 %, the picture the exe draws.

## What the setting is

"Render - Scale", a pref of the player's own beside "Render - HBAO Work Size": the size the 3D view is worked out at, in percent of the view's size (25–100, default 100).
The graphics options offer 100, 85, 75, 67 and 50 %; `--render-scale=<0.25-1>` is short for the pref on the command line.
It is stored and changed as the other graphics options are (the launcher's choices, the F1 panel, the game's prefs), and a change shows from the next frame.

## Where the frame changes

The exe's frame has three sizes: the back buffer (the window's), the 3D view inside it (the widest 16:9), and the targets of the view's passes, all the view's size.
The render scale adds a fourth, the work size: the view's size times the scale.

- Every pass of the 3D view up to and including SMAA runs at the work size, exactly as the exe's frame runs in a window of that size: the G-buffer, depth, AO, shadows' lookups, the main pass, glow, depth of field, the grade, a 3D scene's own texts, SMAA.
  Settings left to the size (`RenderPrefs.atHeight`) keep following the view's size, not the work size: at 75 % of a 2,025-line view the AO is still worked out at half (of the work size), or a lower scale would bring the costlier setting back (measured: 75 % with full-size AO work saved 1.1 of 11.5 ms).
- Our own passes then scale SMAA's output up to a target of the view's size (`effects/post/upscale.frag`).
- Depth of field sizes its blur radii by the back buffer; they are worked out for a back buffer scaled as the view is, so the blur covers the same share of the picture.
- The UI scenes' views draw over that target at the view's own pixels, with a depth target of the same size; FinalResolve, the screen overlays and the cursor are as before.
  Text, prompts, menus and the cursor stay as sharp as at 100 %.
- The light grid is one target, read by pixel position in 32-pixel tiles. It is sized for the view; the 3D view's clustering fills the tiles of the work size (the shader takes the tile count from its camera block, not from the texture), and each UI view's clustering then fills it for the view's size, as now.

At 100 % the work size is the view's, the scaling passes are left out and the plan is the one built before this change.

## The scaling pass

Two full-screen draws, a Catmull-Rom filter along one axis each (along the rows into a target of the view's width and the work size's height, then along the columns into the view's size): four source texels a pixel and pass with exact weights for the pixel's place, fetched without a sampler.
The result is kept within the range of the two texels around the place, so a hard edge (block outlines, text in the scene) gets no bright or dark rim.
The targets are read and written as stored (sRGB-encoded), so the filter works on the values the eye sees and nothing is re-encoded.
The filter over 4 × 4 texels in one draw was tried first: 1.2 ms of GPU at 3600 × 2025, against 0.4 ms for the two.

A slice cut before the passes has no programs for them; there the work size stays the view's and the setting does nothing, until the slice's own programs are written again (`effects_refresh.dart --only=mcsm`).

## S1's frame

S1's frame (`TtFrameBuilder`) has one size for everything and draws scene by scene: the shown 3D scene into the back buffer, then each UI scene and other 3D scene as a layer laid over it, all on the same named targets.
At a render scale under 100 % (the owner, 2026-11-19: the same option, S1 too) the frame's scenes fall into two runs.

- The shown scene and the 3D scenes after it, up to the first UI scene, are built at the work size on targets of their own (every target name tagged `@w`: `hdr@w`, `backbuffer@w`, …), their whole display chain and final anti-aliasing included; a 3D layer is laid over `backbuffer@w`.
- The same filter (S1's cooked program `S1/TtUpscaleFragment`, `mcsm_look_scene/shaders/tt_upscale.frag`, the axis and the step in its block) then scales `backbuffer@w` up along the rows and the columns into the frame's back buffer.
- The UI scenes, and whatever follows the first of them, are built at the view's size on the plain targets and laid over the back buffer as before.

The setting reaches the builder as S2's does (the run's choice over the player's own value in the game's prefs).
A slice cooked before the program draws at the view's size whatever the setting, until its programs are cooked again (`mcsm cook <slice> --programs`).

## Not in this step

- A sharpening pass after the scale, or a temporal upscale: the picture at 75 % is judged first.
- A default under 100 % by window size: the owner's call once the picture is seen.

## Checks

- At 100 %: plans and captured frames identical with the build before the change (the route fingerprint and the D1 reference unchanged).
- At 75 % and 50 %: side by side with 100 % at the owner's window, the UI's pixels identical where no 3D shows through, the 3D view's picture the same framing.
- GPU time per frame at 100, 85, 75, 67 and 50 % on Ep202's damaged town and Ep201's sea temple (the replay bench).
