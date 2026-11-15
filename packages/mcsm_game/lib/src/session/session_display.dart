part of 'session.dart';

/// What the session draws on and how: Render Quality, the device and the
/// screen inside it, and the render features Lua set.
class SessionDisplay {
  /// The exe's render quality level: 0 is PC's top level (the first one its
  /// platform mask allows), 1 the lower one. Project.lua sets it once per
  /// process from the prefs' "Render Quality" (1–9, default 7 in
  /// project_settings.prop) through `RenderSetCurQualityLevel`: values below
  /// 7 give 1. The player's look applies it (see formats/telltale/visual/
  /// post.md, "Render Quality").
  int renderQuality = 0;

  /// A prefs-scale Render Quality that `RenderSetCurQualityLevel` uses in
  /// place of the value Lua passes (`--render-quality`, so tests and
  /// captures pin it without touching the prefs).
  num? renderQualityPin;

  /// The device: the window's back buffer in pixels
  /// (`RenderGetDeviceResolution`). The host sets it ([setDevice]); 1920×1080
  /// until then (headless runs, and routes recorded before it was known).
  int deviceWidth = 1920, deviceHeight = 1080;

  /// `RenderSetAspectRatio`'s value; 16:9 at start (see formats/telltale/
  /// visual/post.md, "Render area").
  double renderAspect = f32(16 / 9);

  /// `RenderForce_16_by_9_AspectRatio` was called: the screen keeps
  /// [renderAspect] inside the device.
  bool forceAspect = false;

  /// The screen inside the device ([exeScreen]): what the 3D and
  /// UI scenes draw on, and what `RenderGetScreenResolution`,
  /// `GetDeviceDimensions` and `RenderGetAspectRatio` report. S1's menus
  /// fill the window; its episodes keep 16:9.
  ({int width, int height}) get screen {
    // Again only when its inputs change (perf: Lua asks several times a
    // frame, a record and conversions each).
    if (_screen == null ||
        _screenFor.$1 != deviceWidth ||
        _screenFor.$2 != deviceHeight ||
        _screenAspect != renderAspect ||
        _screenForce != forceAspect) {
      _screen = exeScreen(deviceWidth, deviceHeight, renderAspect, forceAspect);
      _screenFor = (deviceWidth, deviceHeight);
      _screenAspect = renderAspect;
      _screenForce = forceAspect;
    }
    return _screen!;
  }

  ({int width, int height})? _screen;
  (int, int) _screenFor = (0, 0);
  double _screenAspect = 0;
  bool _screenForce = false;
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

  /// Raises the render-skip counter to at least [n] frames (RenderDelay(n);
  /// CameraActivate and a popped "Chore" layer 1; LoadGame 3; see
  /// formats/telltale/engine-api/saves.md, "The render-skip counter").
  /// The exe's holds assume 60 fps, so a hold also lasts n/60 s of game
  /// time; above 60 fps a master-cut gap would show [ORACLE ep105
  /// amb_killZombieOlivia_1]. At 60 fps or less the frame count decides.
  void hold(int n) {
    if (n > delay) delay = n;
    final t = n / 60;
    if (t > delayTime) delayTime = t;
  }

  /// `RenderIsRendering` is false: this frame's draw is skipped.
  bool get held => delay > 0 || delayTime > 1e-4;

  /// This frame was drawn: false while RenderDelay holds it, e.g. the frame
  /// a "Chore" layer holding the current camera went (see formats/telltale/
  /// engine-api/scenes.md, "The Chore camera layer").
  bool drawn = true;
}
