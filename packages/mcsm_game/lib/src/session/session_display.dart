part of 'session.dart';

/// What the session draws on and how: Render Quality, the device and the
/// screen inside it, and the render features Lua set.
class SessionDisplay {
  /// The exe's render quality level (`[0xdec370]+0x68`, 0x46d100): 0 is
  /// PC's top level (the first one its platform mask allows, 0x46d2d0), 1
  /// the lower one. Project.lua sets it once per process from the prefs'
  /// "Render Quality" (1–9, default 7 in project_settings.prop) through
  /// `RenderSetCurQualityLevel`: values below 7 give 1. The player's look
  /// applies it (docs/formats/visual.md "Render Quality").
  int renderQuality = 0;

  /// A prefs-scale Render Quality that `RenderSetCurQualityLevel` uses in
  /// place of the value Lua passes (`--render-quality`, so tests and
  /// captures pin it without touching the prefs).
  num? renderQualityPin;

  /// The device: the window's back buffer in pixels (`RenderGetDevice-
  /// Resolution`, [0xdd3d60]). The host sets it ([setDevice]); 1920×1080
  /// until then (headless runs, and routes recorded before it was known).
  int deviceWidth = 1920, deviceHeight = 1080;

  /// `RenderSetAspectRatio`'s value ([0xdd90b8]; 16:9 at start, 0xc0b100).
  double renderAspect = f32(16 / 9);

  /// `RenderForce_16_by_9_AspectRatio` was called ([0xdd3d8c]): the screen
  /// keeps [renderAspect] inside the device.
  bool forceAspect = false;

  /// The screen inside the device ([exeScreen], 0x489720): what the 3D and
  /// UI scenes draw on, and what `RenderGetScreenResolution`,
  /// `GetDeviceDimensions` and `RenderGetAspectRatio` report. S1's menus
  /// fill the window; its episodes keep 16:9.
  ({int width, int height}) get screen =>
      exeScreen(deviceWidth, deviceHeight, renderAspect, forceAspect);
  int get renderWidth => screen.width;
  int get renderHeight => screen.height;

  /// The render features Lua set (api/engine_misc.dart).
  final renderFeatureMap = <String, bool>{};
}

/// RenderDelay's hold on the frame's draw, and whether the last frame was
/// drawn.
class RenderGate {
  /// `RenderDelay` frames left (render bookkeeping).
  int delay = 0;

  /// The same hold in game seconds, at the exe's 60 frames a second: what
  /// [hold] asked for, less each frame's dt since.
  double delayTime = 0;

  /// Raises the render-skip counter (`[0xdd3d80]`) to at least [n] frames:
  /// `RenderDelay(n)`, `CameraActivate` (1), a popped "Chore" layer (1),
  /// LoadGame (3). The exe consumes one per frame, so a hold is n frames of
  /// whatever rate it runs at. Its holds were made for 60: a dialog's camera
  /// cut hides an 82 ms master-cut gap there under CameraCutDetector's
  /// RenderDelay(4) and the cache's RenderDelay(1) [ORACLE 2026-10-26: Ep105
  /// `amb_killZombieOlivia_1` at 1/60 s, both phases: no gap frame drawn],
  /// while at the port's 90–120 frames a second the same five frames ended
  /// mid-gap and two frames of the reverted visibility and the stale
  /// `cam_cutsceneChore` were drawn (run 20261025-104612 dump 4). So a hold
  /// also lasts at least n/60 s of game time; at 60 or fewer frames a
  /// second the frame count alone decides, as in the exe.
  void hold(int n) {
    if (n > delay) delay = n;
    final t = n / 60;
    if (t > delayTime) delayTime = t;
  }

  /// `RenderIsRendering` is false: this frame's draw is skipped.
  bool get held => delay > 0 || delayTime > 1e-4;

  /// This frame was drawn: false while RenderDelay holds it, e.g. the frame
  /// a "Chore" layer holding the current camera went (0x49b7c3: the skip
  /// counter `[0xdd3d80]` = max(1, …); 0x655a90 skips the draw).
  bool drawn = true;
}
