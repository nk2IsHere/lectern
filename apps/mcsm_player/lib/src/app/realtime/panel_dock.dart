part of 'realtime_mode.dart';

// The dock on the right of the game with its handle. It holds the F1 panel or
// the tools of mods.
extension _PanelDock on _PlayerAppState {
  /// Whether something stands beside the game.
  bool get _docked => _panel || _tool.view != null;

  /// Whether the mouse belongs to the developer's tools.
  bool get _aside => _docked || _free.on;

  /// Whether the platform's pointer shows over the game.
  bool get _osPointer => _uiPointer || _dev.open || _pause.shown || _free.on;

  Widget _dock(Session session) {
    if (_tool.view case final view?) {
      _tool.follow(session);
      return view;
    }
    return _panelView(session);
  }

  Widget _panelHandle(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeLeftRight,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (d) => _dragPanel(context, d),
        child: Container(width: 6, color: const Color(0xFF2A2D33)),
      ),
    );
  }
}

/// The tools of mods beside the game, such as the look's editor,
/// and the game as they see it.
class _LookTool implements UiToolHost, UiOptions, JumpHost {
  _LookTool(this._app);
  final _PlayerAppState _app;

  /// The open tool. It stays the same widget, so that the frames of the game
  /// do not build it again.
  Widget? view;

  /// The layer of [view], for the shots of an unattended run.
  final layer = GlobalKey();

  /// The number of the tool that a run opens by itself, counted from 1
  /// (`MCSM_TOOL`), or null.
  int? _asked = int.tryParse(Platform.environment['MCSM_TOOL'] ?? '');

  @override
  final ValueNotifier<String?> scene = ValueNotifier(null);

  @override
  final ValueNotifier<UiShot?> shot = ValueNotifier(null);

  @override
  final ValueNotifier<String?> lookEntry = ValueNotifier(null);
  final _cut = CameraCut();
  String? _cutScene;

  /// Takes the game's [camera] of the frame that shows next. It follows the
  /// cuts from the start, so that a tool that opens within a shot has its
  /// start.
  void watch(Session session, ViewCamera? camera) {
    lookEntry.value = session.renderer?.lookEntry;
    final agent = session.view.shownCamera?.agent;
    if (camera == null || agent == null) return;
    if (LookJumps.reopens || _asked != null) _reopen();
    // The view's camera is mirrored in z.
    final p = camera.position, f = camera.forward;
    final cut = _cut.nextAt(agent, p.x, p.y, -p.z, f.x, f.y, -f.z);
    final scene = session.view.bottomScene;
    if (!cut && scene == _cutScene) return;
    _cutScene = scene;
    _start(agent);
  }

  // alloc-cold: once per cut
  void _start(String agent) {
    jumps.cut(_session.runtime.time);
    final at = _cut.place;
    shot.value = (
      camera: agent,
      at: at.sublist(0, 3),
      toward: at.sublist(3, 6),
    );
  }

  Session get _session => _app.widget.session;

  @override
  late final LookJumps jumps = LookJumps(this);

  /// Opens the tool again after a start that it asked for.
  void _reopen() {
    jumps.opened();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_app.mounted && view == null) toggle();
    });
  }

  @override
  List<DebugMenuEntry>? points(VoidCallback onRead) =>
      gamePointsOf(_session.view.slice.root, onRead, log: _app.widget.log);

  @override
  String? get shownScene => _shown(_session);

  @override
  Future<FastForwardResult> runTo(FastForwardTarget target) =>
      _app._runTo(target);

  @override
  Future<String?> recording() => _session.sim.routeLines();

  /// The simulation is a frame ahead of the screen, and the look's air and
  /// light settle over a few.
  static const _held = 6;

  @override
  void showHeld() {
    if (_app.widget.debug.paused) _app.widget.debug.step(_held);
  }

  @override
  Future<void> startAt(DebugMenuEntry point) async {
    // The point has choices that the person did not make. It plays in the test
    // run's slot, which takes the playthrough's choices up to that scene.
    final start = gamePointStart(
      point,
      slice: _session.view.slice.root,
      testRun: true,
    );
    try {
      await _session.sim.branch(start['slot']! as String, point.script!);
    } catch (e) {
      _app.widget.log?.call('look editor: no choices for the test run: $e');
    }
    if (!_app.mounted) return;
    // The scene plays from its start. A game held at its first frame would
    // show nothing.
    _app._setPaused(false);
    _app.widget.onRestart?.call(null, (
      replay: null,
      script: null,
      start: start,
      fallback: null,
    ));
  }

  @override
  void replayTo(String recording, double time) =>
      _app.widget.onRestart?.call('t:$time', (
        replay: InputReplay.parse(recording),
        script: null,
        start: null,
        fallback: null,
      ));

  /// The keys of the way through the game while the tool is open. Returns
  /// whether [e] is one.
  bool key(KeyEvent e) {
    final step = LookJumps.stepOf(
      e.physicalKey,
      shift: HardwareKeyboard.instance.isShiftPressed,
    );
    if (step == null) return false;
    if (e is KeyDownEvent) jumps.jump(step);
    return true;
  }

  /// The scene on the screen as the look's files name it.
  static String? _shown(Session s) {
    const end = '.scene';
    final name = s.view.bottomScene;
    return name != null && name.endsWith(end)
        ? name.substring(0, name.length - end.length)
        : name;
  }

  void toggle() {
    if (view != null) return close();
    scene.value = _shown(_session);
    held.value = _app.widget.debug.paused;
    final tools = UiSettingsExtensions.toolsOf(this);
    if (tools.isEmpty) {
      _app.widget.log?.call('look editor: no mod of this game has one');
      return;
    }
    _app
      .._panelSet(() {
        _app._panel = false;
        view = RepaintBoundary(
          key: layer,
          child: tools.length == 1
              ? tools.single.view
              : ToolTabs(tools, at: (_asked ?? 1) - 1),
        );
        _asked = null;
      })
      .._letGo();
  }

  @override
  void close() {
    if (view == null) return;
    _app
      .._panelSet(() => view = null)
      .._gameFocus.requestFocus();
  }

  /// Gives the tool the scene of [session]'s frame after the build that finds
  /// another one.
  void follow(Session session) {
    if (_shown(session) == scene.value) return;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => scene.value = _shown(_session),
    );
  }

  @override
  bool get displayValues => _session.displayValues;

  @override
  UiOptions get options => this;

  @override
  Map<String, String> get prefs => _session.renderPrefs;

  @override
  void setPref(String key, String? value) {
    _session.setRenderPref(key, value);
    UiSettingsExtensions.optionsChanged(_session.renderPrefs);
  }

  @override
  final ValueNotifier<bool> held = ValueNotifier(false);
  @override
  void hold(bool on) => _app._setPaused(on);

  @override
  void refreshLook() => _session.refreshLook();

  // The tool has no pages of the menu.
  @override
  void open(String page) {}
  @override
  void back() {}
}
