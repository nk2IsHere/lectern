part of 'realtime_mode.dart';

// The dock on the right of the game with its handle. It holds the F1 panel or
// the tool of a build-time mod.
extension _PanelDock on _PlayerAppState {
  /// Whether something stands beside the game.
  bool get _docked => _panel || _tool.view != null;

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

/// The tool of a build-time mod beside the game, such as the look's editor,
/// and the game as the tool sees it.
class _LookTool implements UiToolHost, UiOptions {
  _LookTool(this._app);
  final _PlayerAppState _app;

  /// The open tool. It stays the same widget, so that the frames of the game
  /// do not build it again.
  Widget? view;

  @override
  final ValueNotifier<String?> scene = ValueNotifier(null);

  Session get _session => _app.widget.session;

  void toggle() {
    if (view != null) return close();
    scene.value = _session.view.bottomScene;
    final tool = UiSettingsExtensions.toolOf(this);
    if (tool == null) {
      _app.widget.log?.call('look editor: no mod of this game has one');
      return;
    }
    _app
      .._panelSet(() {
        _app._panel = false;
        view = RepaintBoundary(child: tool);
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
    if (session.view.bottomScene == scene.value) return;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => scene.value = _session.view.bottomScene,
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
  bool get paused => _app.widget.debug.paused;
  @override
  set paused(bool on) => _app._setPaused(on);

  @override
  void refreshLook() => _session.refreshLook();

  // The tool has no pages of the menu.
  @override
  void open(String page) {}
  @override
  void back() {}
}
