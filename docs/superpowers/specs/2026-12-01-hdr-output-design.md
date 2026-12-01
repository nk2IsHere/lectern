# HDR output

## Goal

The player shows the game's picture on HDR displays, as the goal "HDR output" in [goals](../../memory/goals.md) asks:
macOS EDR, HDR on Windows over Vulkan and on Linux under Wayland. With HDR off and on every SDR display the picture
stays as it is today, byte for byte. With HDR on, everything up to paper white looks as in SDR. Only the parts
that the exe clips at white gain range, up to the display's peak. The Flutter UI stays at paper white.

The work is rendering only. The game's state, routes, events and fingerprints do not change. Every check tool
runs in SDR.

## The picture today

### The renderer

Both seasons end their 3D picture in our grading program (`mcsm_look_scene/shaders/frame/Frame/post_color.frag`,
the exe's FX_PostColor) and clip each channel at 1.0 there or in the 8-bit target after it.

| | S1 | S2 |
|---|---|---|
| Light space | Display values: "Gamma Correct" is off, no sRGB reads or writes ([shading](../../formats/telltale/visual/shading.md) "Gamma") | Linear light: sRGB texture views, the targets written and read through sRGB views (`post_passes.dart`) |
| Scene colour | R16G16B16A16_FLOAT (`look_passes.dart`), values up to 16 in the glow chain's RGBM targets ([post](../../formats/telltale/visual/post.md) "Chain") | R11G11B10_FLOAT, clamped at 4.0 after the exposure in the main pass ([lighting](../../formats/s2/lighting.md) step 10), the glow added on top |
| Grading | Only with After Effects and a selected feature; otherwise a resolve that clamps | Every frame |
| The clip | The grading's clamp to [0, 1] and its RGBA8 target | The RGBA8 target, written through an sRGB view |
| Scene tonemaps | The filmic curve in Ep106's swamp, Ep103's TheEndMansion and its Ep104 copy ([post](../../formats/telltale/visual/post.md) "Filmic tonemap") | 12 scenes enable it: the filmic curve in 10, the linear one with white point 0.8 in adv_beaconTown and adv_previouslyOnBeaconTown201 [LOCAL census of the game folder's S2 `.fscene` files, 2026-12-01] |

Every other scene of both seasons clips each channel at 1.0. The range above 1.0 is the HDR content that the exe
produces and throws away: skies, the sun, glow halos, torches, flashes and the exposure keys' white-outs.

After the grading come SMAA (on 8-bit values), the UI scene views that the renderer still draws, FinalResolve into the
back buffer (R8G8B8A8_UNORM, `frame_targets.dart`), the screen overlays and the cursor. The frame runner then copies
the back buffer into a presentation copy (prismarine_render's `frame_runner.dart`, a blit). The player paints that
copy with `drawImageRect` (`render_host.dart`).

### The brightness

The player's brightness is a gamma curve on display values, out = in ^ (1 / b) for b from 0.5 to 1.5, applied by
`shaders/brightness.frag` as a shader filter over the scene's painter, under the Flutter UI (`brightness.dart`,
[player](../../areas/player.md)). The middle of the slider is the identity.

### The surface on macOS

The macOS embedder does not draw into a CAMetalLayer. It renders into IOSurfaces and sets them as the contents of
plain CALayers (`FlutterSurfaceManager.mm`). On an Apple GPU with a P3 screen the surfaces are BGRA10_XR in
`kCGColorSpaceExtendedSRGB`, otherwise BGRA8Unorm in `kCGColorSpaceSRGB` (`FlutterSurface.mm`,
`FlutterDartProject.mm` `enableWideGamut`, `FlutterViewController.mm` `updateWideGamutForScreen`). The layers set
neither `wantsExtendedDynamicRangeContent` nor `preferredDynamicRange`. macOS shows them in SDR. Impeller's
offscreen layers take the format of the backing store (`embedder.cc`, `UpdateOffscreenLayerPixelFormat`).

The SDK of macOS 27.2 has `CALayer.preferredDynamicRange` and `contentsHeadroom` from macOS 26, and
`wantsExtendedDynamicRangeContent` on a plain CALayer for macOS 14 to 26, deprecated from 26. `NSScreen` gives the
current headroom (`maximumExtendedDynamicRangeColorComponentValue`, 1.0 while no window uses EDR) and the potential one
(`maximumPotentialExtendedDynamicRangeColorComponentValue`).

### The surface on Windows and Linux

On Windows our `McsmVulkanSwapchain` (prismarine's engine patches 0014 and 0015) picks `VK_FORMAT_B8G8R8A8_UNORM`
with the colour space that the driver lists beside it and blits the backing store into the swapchain image. The
backing stores are B8G8R8A8_UNORM (patches 0013 and 0014). The instance does not enable `VK_EXT_swapchain_colorspace`.
Without it the driver offers no HDR colour space.

On Linux each frame reaches GTK's GL context through exported memory or a read-back. GTK paints it with cairo
(patch 0014, second commit). GTK 3 has no HDR output.

### Flutter and Flutter GPU

Flutter GPU makes R16G16B16A16_FLOAT render targets since mcsm9. The `asImage` of a float texture is an image in
extended sRGB (`dl_image_impeller.cc`). `dart:ui` has no display headroom, no SDR white level and no choice of the
surface's format or dynamic range. The display queries need no engine change: the runners in
`apps/mcsm_player/macos` and `windows` are ours and ask `NSScreen`, DXGI and DisplayConfig through a method channel.
The surface itself needs an engine patch on each platform.

## The mapping

### Working space

In HDR mode the Flutter surface holds extended sRGB in half floats: the sRGB curve, mirrored below 0 and continued above
1, with 1.0 at paper white. Impeller blends the UI in the same encoded values as on an 8-bit surface. The UI looks
as it does today. The 3D picture adds values above 1.0. On macOS this is the surface's own colour space
(`kCGColorSpaceExtendedSRGB` on RGBA16Float). On Windows the swapchain's present pass converts it for the display.

A linear surface (`kCGColorSpaceExtendedLinearSRGB`) was considered and rejected: Impeller would then blend every
UI pixel in linear light. Text edges, shadows and fades of the menus would change.

The colours keep sRGB primaries. The games are sRGB content. The design widens no gamut.

### The highlight curve

Let x be a channel's linear value relative to paper white after the exe's grading, with the grading's final clamp
removed. SDR shows min(x, 1). HDR shows h(x), with P the peak over paper white:

- h(x) = x for x up to 1;
- h(x) = 1 + (P − 1) · (1 − exp(−(x − 1) / (P − 1))) above 1.

The curve leaves everything up to paper white as in SDR. Above it the slope starts at 1 and the curve approaches P.
As P approaches 1 the curve becomes the exe's clip. The curve works per channel, as the exe's clamp does: a saturated
highlight still turns toward white as it brightens, later than in SDR.

| x | 1.25 | 1.5 | 2 | 4 | 16 |
|---|---|---|---|---|---|
| h(x) at P = 4, a 1000-nit peak over 250-nit paper white | 1.24 | 1.46 | 1.85 | 2.90 | 3.98 |

### The grading without its clip

In HDR mode the grading program takes a flag and changes in these places. With the flag off it runs as today.

- The per-channel and filmic curves clamp their input at the white point (x = min(W, c)). Above W they continue on a
  straight line with the curve's slope at W, which the Dart side computes with the coefficients. The linear and
  intensity curves need no change.
- The levels lose their upper clamp. Their lower clamp at 0 stays.
- The final clamp and S1's 8-bit rounding of its premultiplied layers go away.
- S2's alpha, the luminance's root that SMAA's edge pass reads, is taken from the clamped colour and rounded to 8 bits.
  The edges are then those of the SDR frame.

S1 runs the grading draw in every HDR frame, with no feature where the exe selects none, in place of the resolve
that clamps. S1's values stay display values through its anti-aliasing, as in SDR. The output pass decodes them to
linear with the sRGB curve. The SDR picture is shown through the same curve.

### Targets

In HDR mode the graded target, SMAA's output, the upscale's target and the back buffer are R16G16B16A16_FLOAT, and
S1's graded output is always carried as float. An attachment with the sRGB flag on a float target stores its linear
values as they are, which is what the sRGB view of an 8-bit target stores after its decode. The edge passes of SMAA and
FXAA read the colour clamped to 1 and rounded to 8 bits.

At the owner's 3600 × 2074 window a float target takes 60 MB in place of 30 MB. With the presentation copies the
renderer needs about 150–200 MB more. The Flutter surfaces on a P3 Mac are already 8 bytes a pixel. These figures are
estimates, which step 2 measures.

### The output pass

Our own program `Frame/output.frag` takes the place of the present blit. prismarine_render's frame runner copies the
present target into a presentation copy today; in HDR mode it draws the output pass into that copy instead. The pass
reads the back buffer and in turn:

1. applies the brightness on display values, out = in ^ (1 / b), continued above 1;
2. decodes S1's display values to linear (S2's are linear);
3. applies h with the frame's P;
4. encodes the result to extended sRGB.

The brightness filter over the scene's painter is off in HDR mode. The brightness then covers what it covers today:
the renderer's picture with its own UI views, overlays and cursor, under the Flutter UI.

### Paper white and peak

On macOS, EDR is relative: 1.0 is the system's SDR white, which the display's brightness sets. Paper white follows the
system. P is the smaller of the current headroom and the peak setting. The headroom changes with the display's
brightness and with the light around the display. The runner reads it once a second and sends changes above 2 %.
P eases to a new value over half a second.

On Windows, scRGB's 1.0 is 80 nits. The swapchain's pass multiplies the linear value by paper white over 80. Paper
white comes from the setting, by default the system's SDR content brightness (`DISPLAYCONFIG_SDR_WHITE_LEVEL`). The
peak comes from the setting, by default the display's `MaxLuminance` (`DXGI_OUTPUT_DESC1`). P is the peak over paper
white.

### The UI layer

The Flutter widgets draw in extended sRGB with values up to 1.0, at paper white. HDR mode changes nothing in the UI.
The images that the UI shows, such as the key art, stay SDR. The menu's live backdrop is a 3D scene and gains HDR
as the game does. The UI views, overlays and cursor that the renderer draws come before the output pass. Their
values up to 1.0 pass the curve unchanged.

## Engine patches

We prepare the patches in prismarine's `third_party/flutter_engine/patches`, build them with `prismarine engine build`
and check them with `tools/gpu_smoke`. The owner gives the release its tag and publishes it in a batch with the other pending
engine changes, such as the streaming design's compaction patch.

1. **macOS HDR surfaces.** `FlutterSurface` makes `kCVPixelFormatType_64RGBAHalf` IOSurfaces with RGBA16Float textures
   in `kCGColorSpaceExtendedSRGB`. `FlutterSurfaceManager` sets `preferredDynamicRange` to high and `contentsHeadroom`
   on its content layers on macOS 26 and later, `wantsExtendedDynamicRangeContent` on 14 to 25. `FlutterViewController`
   gains a mode switch for the runner beside the wide gamut switch, which flushes the back buffer cache in the same way.
   A feature bit shows the Dart side that the engine has it.
2. **Windows HDR swapchain.** The instance enables `VK_EXT_swapchain_colorspace` where the loader lists it. In HDR mode
   the backing stores are R16G16B16A16_SFLOAT. Impeller's offscreen layers follow them. The swapchain takes
   R16G16B16A16_SFLOAT with `VK_COLOR_SPACE_EXTENDED_SRGB_LINEAR_EXT` (scRGB), else A2B10G10R10_UNORM_PACK32 with
   `VK_COLOR_SPACE_HDR10_ST2084_EXT`. The present's blit becomes a draw of a precompiled SPIR-V program in the patch: it
   decodes extended sRGB, scales by paper white over 80 and for HDR10 converts to BT.2020 primaries and the PQ curve.
   It sends `VK_EXT_hdr_metadata` with the peak where the device has it. The Windows embedder gains a C call for the
   runner with the mode, the paper white and the peak in nits.
3. **Linux.** On Wayland the GTK embedder's Vulkan compositor presents through the same swapchain class as Windows,
   on a `wl_subsurface` of the toplevel's `wl_surface` (`gdk_wayland_window_get_wl_surface`). The subsurface is
   desynchronized, takes the view's allocation as its position and size and has an empty input region, so GTK keeps
   the input. The instance enables `VK_KHR_wayland_surface` and `VK_EXT_swapchain_colorspace` where the loader lists
   them. Mesa and NVIDIA list the HDR colour spaces on a compositor with the colour management protocol
   (`wp_color_manager_v1`). In HDR mode the backing stores are R16G16B16A16_SFLOAT, the swapchain draws them as on
   Windows and the GL area under the subsurface is not drawn. `fl_view_set_prismarine_hdr(view, hdr, paper white,
   peak)` in `fl_view.h` is the runner's call. X11, a compositor without the protocol or a swapchain without an HDR
   colour space keep the SDR path, with a log line that names the reason.

flutter_gpu needs no patch. prismarine_render gains the present draw: a program that the runner draws into the
presentation copy in place of the blit.

## Settings

The Display tab, beside the brightness rows. The keys are kept with the player's render options as
`Player - Brightness` is. They show in the launcher's settings.

| Setting | Key | Shown | Values and default |
|---|---|---|---|
| HDR | `Player - HDR` | When the display reports headroom above SDR: on macOS a potential headroom above 1, on Windows HDR on in the system | On or off. Off by default |
| Peak Brightness | `Player - HDR Peak` | With HDR on | On Windows in nits, from 400 to 10,000, by default the display's peak. On macOS in percent of the display's headroom, from 25 to 100, by default 100 |
| Paper White | `Player - Paper White` | With HDR on, on Windows and Linux | In nits, from 80 to 500, by default the system's SDR content brightness |
| Glowing Particles | `Player - HDR Particles` | With HDR on | The factor on the colour of S2's glowing particles, from 100 to 800 %, by default 400 % ([look](../../areas/look.md)) |
| HDR Setup | – | With HDR on | Opens the setup screen |

The setup screen follows the brightness screen's layout in three steps. The first shows S2's logo at the candidate
peak over a field at the display's top. Its slider raises the peak until the logo just disappears. The second, on
Windows and Linux, shows S2's key art beside a menu panel with a slider for paper white. On macOS it says that white
follows the system. The third shows the logo near black on black. Its slider moves the black level
(`Player - HDR Black`, the output pass's exponent near black) until the logo is barely visible. The logo is the
recap's title (`ui_previouslyOn_titleLogo`, 1024 texels square): its alpha times its brightest channel is the mask,
which keeps the letters' faces and drops their dark outlines. The pattern is a texture of half floats in extended
sRGB, drawn at a whole number of device pixels a texel. Left and right move the slider; Enter, Escape and Done keep
the value shown.

## The mod

HDR output is a build-time mod, `mods/hdr/`, after the UI mod's model. The game folder turns it on with its pointer
`hdr.yml` (`path: mods/hdr`). Without the pointer the mod registers nothing, and with it and the HDR setting off the
player draws as without it, byte for byte. The mod's Dart package `mods/hdr/packages/mcsm_hdr_mod` holds the display
state and its calls to the runner, the output pass's block and the curve, the Display tab's rows, the setup screen and
the HDR captures. It registers with two extension points of the core that do nothing without a mod:

- `FrameOutputs` in mcsm_look_scene, the renderer's last pass. A registered `FrameOutput` gives the render options of
  the plan makers (`Render - Extended Range`), one `FrameOutputRenderer` per renderer with the `PresentProgram` of
  each frame, and the files of a captured frame. The player's brightness filter is off while the output draws.
- `UiSettingsExtensions` in mcsm_ui, the player's settings. A registered `UiSettingsExtension` adds rows to a tab of
  the settings, pages of its own to the main menu and receives the player's render options as they change.

The renderer's part is generic: `RenderPrefs.extendedRange` keeps the range above 1 after the grading in half floats
(S2's FinalResolve then draws through our `Frame/final_resolve.frag`, which keeps the levels' range above 1), and
prismarine_render's `PresentProgram` draws a program into the presentation copy in place of the copy. The output
program `Frame/output.frag` is in our frame programs, as the player's build cooks one program set. The runners hold a
display bridge, the channel `mcsm/display`, which any mod may use: `range` answers the display's range (macOS: the
potential and current EDR headroom; Windows: HDR on in the system, the SDR white level and the peak; Linux: a
Wayland session on an engine with the call) and `setRange` switches the view's surfaces through the engine's calls.

An offscreen run keeps SDR unless `MCSM_HDR_CAPTURE` gives a peak over paper white. Each captured frame then also
goes into an OpenEXR file of half floats beside its PNG, linear light after the curve, and the log names its share of
pixels above paper white and its largest value. `MCSM_HDR_CAPTURE=0` leaves out the curve, for the census.

## Checks

- **SDR unchanged.** With HDR off, D1 is byte-identical to its reference and the gate passes. Every capture and check
  tool runs with HDR off, whatever the prefs say.
- **HDR at P = 1 equals SDR.** With HDR on and the peak at paper white, the output encoded to 8 bits matches the SDR
  capture within one level, on D1's 24 frames and on S2's treasure room capture set, at brightness 0.5, 1 and 1.5.
  This runs on any machine from step 2 on, as the output pass's result needs no HDR display.
- **The curve's maths.** Unit tests of h, of the curves' continuation past W (value and slope equal at W) and of the
  extended sRGB curve both ways.
- **HDR captures.** `--hdr-capture` writes each captured frame as an OpenEXR file of half floats: the linear values
  after the curve, 1.0 at paper white, at the peak that `--hdr-peak` gives (4 by default), with the share of pixels
  above 1.0 and the largest value in the capture's log. The Flutter UI is not in them; its values stay at 1.0 and below.
- **Range census.** Over D1 and the S2 dump routes, the share of pixels above 1.0 and the largest value before the
  curve, per scene, into [look](../../areas/look.md).
- **On the device.** On the Mac's EDR display and on a Windows HDR display at the workstation: S2's treasure room
  (filmic, W 0.85) and Beacon Town's sky (linear, W 0.8); Ep204's recap at 8.7–11.0 s, where the exposure keys reach
  3.3 and 12 stops; S1's command-block flash in Ep104 and the treehouse torches' glow; the UI's white beside a white
  window of a native app; the display's brightness changed in play; the window moved between an SDR and an HDR
  display.
- **Cost.** GPU time per frame with HDR on and off on the Mac and on the RTX at the owner's window size. The
  footprint goes into [perf](../../areas/perf.md).

## Steps

Each step is merged on its own with the gate and D1.

1. The census and the curve, with no visible change: a debug read of the grading's input for the census, h and the
   curves' continuation in Dart with their tests, an EXR writer. Check: the census in look.md.
2. The renderer's HDR mode on today's engine: float targets, the grading without its clip, edges from the clamped
   picture, the output pass through prismarine_render's present draw, HDR captures. Without the engine patch the
   surface clips at 1.0 and the picture equals SDR. Check: SDR unchanged, HDR at P = 1 equals SDR, the cost.
3. macOS: the engine patch, the runner's headroom query and mode switch, the settings. The owner releases the engine.
   Check: on the device.
4. The HDR setup screen. Check: widget tests and an unattended run of the menu.
5. Windows: the engine patch, the runner's DXGI and DisplayConfig queries, paper white. Check: on the device at the
   workstation.
6. Linux: the engine patch, the runner's call. Check: on the workstation under a Wayland compositor with colour
   management.

## Open questions for the owner

- HDR stays off by default, with the switch shown where the display can show HDR. Recommendation: yes, until the
  owner has played an episode with it on. The exe's look is the SDR picture. HDR extends it.
- On macOS, paper white follows the system's brightness, with no setting of its own. Recommendation: yes. EDR is
  relative to the system's SDR white. A setting would only dim or brighten the 3D picture against the UI.
- Large bright areas reach the peak over the whole screen in HDR, such as Ep204's recap white-out or S1's
  command-block flash. Recommendation: no limit in the first version. The on-device check at those moments decides,
  and a limit on the frame's average light follows only if they hurt.
- The on-device checks need an EDR display for the Mac and an HDR display at the workstation. Recommendation: the
  owner picks the displays; without a Windows HDR display, step 5 stops after its automatic checks.
