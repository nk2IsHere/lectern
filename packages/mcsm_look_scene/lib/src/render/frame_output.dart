// The extension point of the renderer's last pass. A mod
// registers a FrameOutput, which may draw each finished frame into its
// presentation copy with a program of its own in place of the copy of the
// back buffer. Without a registered output the renderer copies the back
// buffer as it is.
import 'package:flutter/foundation.dart';
import 'package:prismarine_render/prismarine_render.dart' show PresentProgram;

/// A build-time mod's last pass of the renderer's picture. It notifies its
/// listeners when [renderPrefs] would give another answer.
abstract class FrameOutput implements Listenable {
  /// True while the output draws the frames. The player's own brightness
  /// filter is then off and [FrameOutputRenderer.next] applies it.
  bool get active;

  /// Returns the player's render options [prefs] as the plan makers take
  /// them while the output draws, such as with RenderPrefs.extendedRangeKey.
  Map<String, String> renderPrefs(Map<String, String> prefs);

  /// The output's state in one renderer. [displayValues] tells that the back
  /// buffer holds display values, as S1's does, rather than linear light.
  FrameOutputRenderer open({required bool displayValues});

  /// The brightest value over white that the output draws, for the log of a
  /// captured frame.
  double get peak;
}

/// A [FrameOutput]'s state in one renderer.
abstract class FrameOutputRenderer {
  /// Returns the program for the next frame, or null for the copy of the
  /// back buffer. [brightness] is the exponent of the player's brightness on
  /// display values, 1 for none.
  PresentProgram? next(double brightness);

  /// Ends the state with its renderer.
  void close() {}
}

/// The outputs registered in this isolate. The one registered last draws, as
/// long as it is active, else the one before it.
abstract final class FrameOutputs {
  static final _joined = _Joined();

  /// True for runs that render offscreen, such as captures. An output keeps
  /// the plain copy then unless the run asks for its own pictures.
  static bool offscreen = false;

  /// Notifies of a change of the outputs, also of the first one that comes.
  static Listenable get changes => _joined;

  /// The registered outputs as one, or null without any.
  static FrameOutput? get output => _joined.all.isEmpty ? null : _joined;

  /// True while a registered output draws the frames.
  static bool get active => _joined.active;

  /// Registers [o] in this isolate over those registered before.
  static void register(FrameOutput o) => _joined.add(o);

  /// Takes [o] away again.
  static void unregister(FrameOutput o) => _joined.remove(o);

  /// Returns [prefs] as the output that draws gives them to the plan makers.
  static Map<String, String> renderPrefs(Map<String, String> prefs) =>
      _joined.renderPrefs(prefs);

  /// Removes the outputs, for a test that runs without them.
  static void clear() => [..._joined.all].forEach(unregister);
}

/// All registered outputs as one.
final class _Joined extends ChangeNotifier implements FrameOutput {
  final all = <FrameOutput>[];

  // alloc-cold: a change of the mods
  void add(FrameOutput o) {
    if (all.contains(o)) return;
    all.add(o..addListener(notifyListeners));
    notifyListeners();
  }

  // alloc-cold: a change of the mods
  void remove(FrameOutput o) {
    if (!all.remove(o)) return;
    o.removeListener(notifyListeners);
    notifyListeners();
  }

  /// The one that draws, or null.
  FrameOutput? get top {
    for (var i = all.length - 1; i >= 0; i--) {
      if (all[i].active) return all[i];
    }
    return null;
  }

  @override
  bool get active => top != null;

  @override
  double get peak => top?.peak ?? 1;

  @override
  Map<String, String> renderPrefs(Map<String, String> prefs) =>
      top?.renderPrefs(prefs) ?? prefs;

  @override
  FrameOutputRenderer open({required bool displayValues}) =>
      _JoinedRenderer(this, displayValues: displayValues);
}

/// The outputs' states in one renderer, each made at its first frame.
final class _JoinedRenderer extends FrameOutputRenderer {
  _JoinedRenderer(this._outputs, {required this.displayValues});

  final _Joined _outputs;
  final bool displayValues;
  final _open = <FrameOutput, FrameOutputRenderer>{};

  @override
  PresentProgram? next(double brightness) {
    final top = _outputs.top;
    if (top == null) return null;
    return (_open[top] ?? _make(top)).next(brightness);
  }

  // alloc-cold: an output's first frame in this renderer
  FrameOutputRenderer _make(FrameOutput o) =>
      _open[o] = o.open(displayValues: displayValues);

  @override
  void close() {
    for (final r in _open.values) {
      r.close();
    }
    _open.clear();
  }
}
