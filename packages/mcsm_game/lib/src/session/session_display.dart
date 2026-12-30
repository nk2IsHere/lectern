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
    // A hold that follows another one goes on as that one does.
    if (!held && drawn) quick = sameScene;
    // Another number hides more than a cut, such as a step through a door.
    if (n != 1 && n != cutFrames) quick = false;
    if (quick && n > asked) asked = n;
    final frames = quick && n > quickFrames ? quickFrames : n;
    if (frames > delay) delay = frames;
    // alloc: boxed doubles at a camera cut, a few in a minute
    final t = quick ? lateSwitch!(hides - waited) : n / 60;
    if (t > delayTime) delayTime = t;
  }

  /// Whether a mod moves the camera now, which then stays where it is as a chore
  /// ends. No frame is held for the camera of that chore.
  bool ownCamera = false;

  /// The frames that the game's script holds at a cut to another camera
  /// (CameraCutDetector.lua). The engine holds one when a chore's camera goes.
  static const cutFrames = 4;

  /// The game seconds for which the game's own hold hides the new shot. A cut to
  /// another camera takes five frames with the one of the old camera's end, one
  /// within a camera takes three. A quick hold never waits longer than this.
  double get hides => (asked < cutFrames ? 3 : 5) / 60;

  /// With the mod Original Game Fixes and its option for quick cuts, gives the
  /// game seconds until the last switch within the given seconds of the chores
  /// that have a camera or began with the cut, 0 for none. The frame is held
  /// until then.
  double Function(double within)? lateSwitch;

  /// The game seconds since the frame that began the hold. 0 without quick
  /// cuts.
  double waited = 0;

  /// The most frames that a call asked for in a quick hold, 0 without one.
  int asked = 0;

  /// Whether the scene that shows is the one of the last frame. False without
  /// quick cuts.
  bool sameScene = false;

  /// Begins a frame of [dt] seconds of the game.
  void begun(double dt) {
    if (lateSwitch == null) return;
    sameScene = true;
    if (drawn) return;
    waited += dt;
    if (quick) _less(dt);
  }

  /// Ends the bookkeeping of a frame of [dt] seconds. A quick hold lasts until a
  /// time and not for some frames, so its frames count as they begin.
  void passed(double dt) {
    if (delay > 0) delay--;
    if (!quick) _less(dt);
  }

  void _less(double dt) => delayTime = delayTime > dt ? delayTime - dt : 0;

  /// Goes on with a quick hold that would end in this frame until the last late
  /// switch. A chore can begin in the frame of the cut after the call for the
  /// hold, such as the one of a group of agents. The hold ends a frame after
  /// [hides] at the latest, as chores that loop begin again and again.
  void lengthen() {
    if (!quick || held || drawn) return;
    final left = hides + 1 / 60 - waited;
    if (left <= 0) return;
    // alloc: boxed doubles at a camera cut, a few in a minute
    final t = lateSwitch!(hides - waited);
    if (t > delayTime) delayTime = t < left ? t : left;
  }

  /// Lets a quick hold begin anew at a cut within it. The game's scripts switch
  /// the poses in which the characters stand in the frame after the cut.
  void again() {
    if (!quick || drawn) return;
    waited = 0;
    if (delay < 1) delay = 1;
  }

  /// Whether the hold counts frames alone. The player then runs these frames at
  /// once ([quickStep]), and the new shot shows after one frame at any rate.
  bool quick = false;

  /// The most frames that a quick hold asks for. The game's four are there for
  /// its scripts, which need one to find the cut and one for the lights.
  static int quickFrames = 2;

  /// Ends a frame of the game, whose bottom scene is the one of the frame
  /// before with [same]. A quick hold that goes on in another scene becomes one
  /// as long as the game's.
  void ended({required bool same}) {
    drawn = !held;
    if (drawn) waited = 0;
    sameScene = lateSwitch != null && same;
    if (quick && !same && !drawn) {
      quick = false;
      hold(asked);
    }
    if (drawn || !same) {
      quick = false;
      asked = 0;
    }
  }

  /// Whether the next frame of the hold may follow at once. A script can hold
  /// the frame for as long as it waits for something, up to 0.7 s in Ep101. The
  /// game's clock would run away from the sounds, which play on in real time.
  bool get hurries =>
      quick &&
      sameScene &&
      !drawn &&
      delayTime <= 1e-4 &&
      waited < (mostQuick - 0.5) * quickStep;

  /// The length of a frame that follows at once, in seconds.
  static const quickStep = 0.001;

  /// The most frames of a hold that follow at once.
  static const mostQuick = 12;

  /// The seconds of the frames that are a part of one that the player shows.
  double _part = 0;
  bool _parts = false;

  /// The seconds for which the player shows the frame that ends with one of [dt]
  /// seconds of the game, 0 for a part of it. A frame up to a cut ([toCut]) and
  /// those that follow at once are parts, until they are nearly as long as the
  /// [usual] one. The game's scripts take a fast camera for a cut by the average
  /// of these, and look for the focus and the lights of the characters anew.
  double shown(double dt, {required bool toCut, required double usual}) {
    if (lateSwitch == null) return dt;
    _part += dt;
    _parts = (_parts || toCut) && _part < usual * 0.9;
    if (_parts || dt < quickStep * 1.5) return 0;
    final all = _part;
    _part = 0;
    return all;
  }

  /// `RenderIsRendering` is false: this frame's draw is skipped.
  bool get held => delay > 0 || delayTime > 1e-4;

  /// This frame was drawn: false while RenderDelay holds it, e.g. the frame
  /// a "Chore" layer holding the current camera went (see formats/telltale/
  /// engine-api/scenes.md, "The Chore camera layer").
  bool drawn = true;
}
