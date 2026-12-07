// The window's mode: a framed window, a window without a frame over its
// screen or the OS's fullscreen. The choice and the windowed place are kept
// with the launcher's settings. Alt+Enter switches between the window and
// the last of the other two on Windows and Linux. macOS has its own key for
// its fullscreen in the View menu.
import 'dart:async';
import 'dart:io';
import 'dart:ui' show FlutterView;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../launch/launcher_settings.dart';
import 'window_host.dart';

/// The modes of the window, saved as their [id].
enum WindowMode {
  windowed('windowed', 'Windowed'),
  borderless('borderless', 'Borderless'),
  fullscreen('fullscreen', 'Fullscreen');

  const WindowMode(this.id, this.label);

  final String id;
  final String label;

  /// The mode saved as [id], [windowed] for none.
  static WindowMode fromId(Object? id) =>
      values.where((m) => m.id == id).firstOrNull ?? windowed;
}

/// The player's window mode, applied to the window as it changes.
final class WindowModes extends ChangeNotifier {
  WindowModes([WindowHost? host]) : _host = host ?? PluginWindowHost();

  /// The modes of the player's own window.
  static final shared = WindowModes();

  final WindowHost _host;
  LauncherSettings? _settings;
  void Function(String)? _log;
  WindowMode _mode = WindowMode.windowed;

  /// The target of Alt+Enter from the window, the last of the other two
  /// modes in use.
  WindowMode _full = WindowMode.fullscreen;

  /// A change of the window that the player made runs.
  bool _changing = false;
  Future<void> _queue = Future.value();
  Timer? _keep;

  WindowMode get mode => _mode;

  /// The modes apply to the window. An unattended run keeps its window as
  /// the runner placed it.
  bool get active => _settings != null;

  /// Applies the saved mode and the saved windowed place to the window and
  /// keeps the changes in [settings] from then on. [altEnter] takes Alt+Enter
  /// as the switch, by default off macOS.
  Future<void> start(
    LauncherSettings settings, {
    void Function(String)? log,
    bool? altEnter,
  }) {
    _settings = settings;
    _log = log;
    _mode = WindowMode.fromId(settings.windowMode);
    if (_mode != WindowMode.windowed) _full = _mode;
    if (altEnter ?? !Platform.isMacOS) _takeAltEnter();
    return _run(() async {
      await _host.start(onFullScreen: _osFullScreen, onMoved: _moved);
      await _enter(_mode);
    });
  }

  /// Applies [m] and keeps it.
  Future<void> set(WindowMode m) {
    if (!active || m == _mode) return _queue;
    final from = _mode;
    _choose(m);
    return _run(() async {
      await _leave(from);
      await _enter(m);
    });
  }

  /// Switches between the window and the last of the other two modes.
  Future<void> toggle() =>
      set(_mode == WindowMode.windowed ? _full : WindowMode.windowed);

  void _choose(WindowMode m) {
    _mode = m;
    if (m != WindowMode.windowed) _full = m;
    _settings?.windowMode = m.id;
    notifyListeners();
  }

  Future<void> _run(Future<void> Function() step) =>
      _queue = _queue.then((_) async {
        _changing = true;
        try {
          await step();
          _report();
        } on Object catch (e) {
          _log?.call('window: the change to ${_mode.id} failed: $e');
        } finally {
          _changing = false;
        }
      });

  /// Logs the mode with the window's place and the sizes of its view and
  /// its display once the change has settled.
  void _report() {
    final log = _log;
    if (log == null) return;
    final mode = _mode;
    Timer(const Duration(milliseconds: 1500), () async {
      final b = await _host.bounds();
      final view = WidgetsBinding.instance.platformDispatcher.views.firstOrNull;
      String px(Size? s) =>
          s == null ? 'none' : '${s.width.round()}x${s.height.round()}';
      log(
        'window: ${mode.id} at ${b.left.round()},${b.top.round()} '
        '${px(b.size)}, view ${px(view?.physicalSize)} px, display '
        '${px(view?.display.size)} px, OS fullscreen '
        '${await _host.isFullScreen()}${await _surfaces(view)}',
      );
    });
  }

  /// With MCSM_WINDOW_PROBE, the bytes a pixel of each surface of the
  /// window at the view's centre, 8 for the half floats of HDR. Empty
  /// without it or where the runner cannot read its surfaces.
  static Future<String> _surfaces(FlutterView? view) async {
    if (view == null || Platform.environment['MCSM_WINDOW_PROBE'] == null) {
      return '';
    }
    final c = view.physicalSize / view.devicePixelRatio / 2;
    try {
      final r = await const MethodChannel('mcsm/display')
          .invokeMethod<List<Object?>>('samples', [
            [c.width, c.height],
          ]);
      final v = [for (final x in r?.firstOrNull as List? ?? const []) x];
      return ', surfaces ${[for (var i = 0; i + 5 < v.length; i += 6) '${v[i + 1]} B'].join(' ')}';
    } on Object {
      return '';
    }
  }

  Future<void> _leave(WindowMode m) async {
    switch (m) {
      case WindowMode.windowed:
        _keepBounds(await _host.bounds());
      case WindowMode.borderless:
        await _host.cover(false);
        await _host.setFramed(true);
      case WindowMode.fullscreen:
        await _fullScreen(false);
    }
  }

  Future<void> _enter(WindowMode m) async {
    switch (m) {
      case WindowMode.windowed:
        if (_savedBounds case final r?) await _place(r);
      case WindowMode.borderless:
        await _host.setFramed(false);
        await _host.cover(true);
      case WindowMode.fullscreen:
        await _fullScreen(true);
    }
  }

  /// Puts the window at [r]. A GTK window that started maximized or
  /// fullscreen comes back with its frame's margins added to the size, which
  /// a second resize by the difference takes off. The size settles within a
  /// second.
  Future<void> _place(Rect r) async {
    _placed = r;
    final was = (await _host.bounds()).size;
    await _host.setBounds(r);
    var got = await _host.bounds();
    for (var i = 0; i < 10 && got.size == was && was != r.size; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      got = await _host.bounds();
    }
    final dw = got.width - r.width, dh = got.height - r.height;
    if ((dw != 0 || dh != 0) && dw.abs() <= 64 && dh.abs() <= 64) {
      await _host.setBounds(
        Rect.fromLTWH(got.left, got.top, r.width - dw, r.height - dh),
      );
    }
  }

  /// The OS's report of the fullscreen state that a change of ours awaits.
  Completer<void>? _reported;

  /// Sets the OS's fullscreen state and waits for at most two seconds until
  /// the window has it, then asks once more. macOS animates the change,
  /// reports its end and ignores a request during another animation of the
  /// window, such as the end of a zoom.
  Future<void> _fullScreen(bool on) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      final reported = _reported = Completer<void>();
      await _host.setFullScreen(on);
      final end = DateTime.now().add(const Duration(seconds: 2));
      while (await _host.isFullScreen() != on && DateTime.now().isBefore(end)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      if (Platform.isMacOS) {
        await reported.future.timeout(
          end.difference(DateTime.now()),
          onTimeout: () {},
        );
      }
      _reported = null;
      if (await _host.isFullScreen() == on) return;
    }
    _log?.call(
      'window: the OS kept the window ${on ? 'out of' : 'in'} its '
      'fullscreen. The mode stays ${_mode.id} for the next start.',
    );
  }

  Rect? get _savedBounds => switch (_settings?.windowBounds) {
    [final num l, final num t, final num w, final num h] when w > 0 && h > 0 =>
      Rect.fromLTWH(l.toDouble(), t.toDouble(), w.toDouble(), h.toDouble()),
    _ => null,
  };

  /// Keeps [r] as the windowed place unless it is the place that the window
  /// was put at, give or take its frame's margins. A GTK window lands a few
  /// pixels off the place that it was given, which kept again would move the
  /// window a little at each change.
  void _keepBounds(Rect r) {
    if (r.isEmpty) return;
    if (_placed case final p?) {
      final d = [
        r.left - p.left,
        r.top - p.top,
        r.width - p.width,
        r.height - p.height,
      ];
      if (d.every((x) => x.abs() <= 16)) return;
    }
    _settings?.windowBounds = [r.left, r.top, r.width, r.height];
  }

  /// The place that the window was last put at in Windowed.
  Rect? _placed;

  /// Keeps the windowed place a moment after the player moved or resized
  /// the window.
  void _moved() {
    if (_changing || _mode != WindowMode.windowed) return;
    _keep?.cancel();
    _keep = Timer(const Duration(milliseconds: 500), () async {
      if (_changing || _mode != WindowMode.windowed) return;
      if (await _host.isFullScreen()) return;
      _keepBounds(await _host.bounds());
    });
  }

  /// The OS changed the fullscreen state outside the player, such as the
  /// green button or Control-Command-F on macOS.
  void _osFullScreen(bool on) {
    if (_reported case final r? when !r.isCompleted) r.complete();
    if (_changing) return;
    if (on && _mode != WindowMode.fullscreen) {
      final from = _mode;
      _choose(WindowMode.fullscreen);
      if (from == WindowMode.borderless) _run(() => _host.cover(false));
    } else if (!on && _mode == WindowMode.fullscreen) {
      _choose(WindowMode.windowed);
      _run(() async {
        await _host.setFramed(true);
        await _enter(WindowMode.windowed);
      });
    }
  }

  void _takeAltEnter() => FocusManager.instance.addEarlyKeyEventHandler(
    (e) => altEnter(e) ? KeyEventResult.handled : KeyEventResult.ignored,
  );

  /// The physical key of an Enter whose press switched the mode, until its
  /// release.
  PhysicalKeyboardKey? _held;

  /// Switches the mode on Alt+Enter. Returns whether [e] is that press or
  /// the rest of it, which the game and the menus then do not receive.
  @visibleForTesting
  bool altEnter(KeyEvent e) {
    if (e.physicalKey == _held) {
      if (e is KeyUpEvent) _held = null;
      return true;
    }
    final enter =
        e.logicalKey == LogicalKeyboardKey.enter ||
        e.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (e is! KeyDownEvent ||
        !enter ||
        !HardwareKeyboard.instance.isAltPressed) {
      return false;
    }
    _held = e.physicalKey;
    unawaited(toggle());
    return true;
  }

  /// Follows the game's own Windowed pref of an episode, which [read] gives,
  /// until it is called with null. Both seasons' Options pages switch the
  /// pref. The first value that [read] gives is the start and each later
  /// change is a choice. On is Windowed and off is the last of the other two
  /// modes.
  void watchGame(bool? Function()? read) {
    _watch?.cancel();
    _watch = null;
    if (read == null || !active) return;
    bool? last;
    _watch = Timer.periodic(const Duration(milliseconds: 250), (_) {
      final now = read();
      if (now == null || now == last) return;
      final was = last;
      last = now;
      if (was == null) return;
      if (now && _mode != WindowMode.windowed) {
        unawaited(set(WindowMode.windowed));
      } else if (!now && _mode == WindowMode.windowed) {
        unawaited(set(_full));
      }
    });
  }

  Timer? _watch;
}
