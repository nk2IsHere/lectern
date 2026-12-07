// The calls on the player's OS window that its modes make, through the
// window_manager plugin. A window covers its screen without the fullscreen
// state on macOS with the menu bar and the Dock hidden, on Windows over the
// whole monitor and on Linux as a maximized window, the most that a
// Wayland compositor gives a window that is not fullscreen.
import 'dart:ffi';
import 'dart:io';
import 'dart:ui' show Rect;

import 'package:ffi/ffi.dart' show Utf8, StringUtf8Pointer, using;
import 'package:win32/win32.dart' as w;
import 'package:window_manager/window_manager.dart';

/// The OS window as the modes change it.
abstract interface class WindowHost {
  /// Starts the calls and sends the fullscreen changes that the OS makes to
  /// [onFullScreen] and each end of a move or a resize to [onMoved].
  Future<void> start({
    required void Function(bool fullScreen) onFullScreen,
    required void Function() onMoved,
  });

  Future<Rect> bounds();

  /// Puts the window at [r], or only gives it the size of [r] when [r] is
  /// on none of the screens.
  Future<void> setBounds(Rect r);

  Future<bool> isFullScreen();
  Future<void> setFullScreen(bool on);

  /// Shows or hides the window's title bar and frame.
  Future<void> setFramed(bool framed);

  /// Covers the screen that the window is on, or ends that.
  Future<void> cover(bool on);
}

/// The [WindowHost] of the player's own window.
final class PluginWindowHost with WindowListener implements WindowHost {
  void Function(bool)? _onFullScreen;
  void Function()? _onMoved;

  @override
  Future<void> start({
    required void Function(bool fullScreen) onFullScreen,
    required void Function() onMoved,
  }) async {
    _onFullScreen = onFullScreen;
    _onMoved = onMoved;
    await windowManager.ensureInitialized();
    windowManager.addListener(this);
  }

  @override
  void onWindowEnterFullScreen() => _onFullScreen?.call(true);

  @override
  void onWindowLeaveFullScreen() => _onFullScreen?.call(false);

  @override
  void onWindowResized() => _onMoved?.call();

  @override
  void onWindowMoved() => _onMoved?.call();

  // Linux sends only these, once per step of a drag.
  @override
  void onWindowResize() => _onMoved?.call();

  @override
  void onWindowMove() => _onMoved?.call();

  @override
  Future<Rect> bounds() => windowManager.getBounds();

  @override
  Future<void> setBounds(Rect r) async {
    if (Platform.isWindows && !_onAMonitor(await windowManager.getId(), r)) {
      return windowManager.setSize(r.size);
    }
    return windowManager.setBounds(r);
  }

  @override
  Future<bool> isFullScreen() => windowManager.isFullScreen();

  @override
  Future<void> setFullScreen(bool on) => windowManager.setFullScreen(on);

  @override
  Future<void> setFramed(bool framed) async {
    // On Linux this hides only the header bar. A GTK window whose
    // decorations went off and on again came back 14 pixels larger.
    if (!Platform.isWindows) {
      await windowManager.setTitleBarStyle(
        framed ? TitleBarStyle.normal : TitleBarStyle.hidden,
        windowButtonVisibility: framed,
      );
      // The plugin leaves the window transparent, which the compositor
      // then blends.
      if (Platform.isMacOS) {
        final id = await windowManager.getId();
        await _ownTask(() => _AppKit.send('setOpaque:', 1, window: id));
      }
      return;
    }
    // The plugin's normal title bar also puts the frame back.
    return framed
        ? windowManager.setTitleBarStyle(TitleBarStyle.normal)
        : windowManager.setAsFrameless();
  }

  @override
  Future<void> cover(bool on) async {
    if (Platform.isWindows) {
      if (!on) return;
      final r = _monitorOf(await windowManager.getId());
      if (r != null) await windowManager.setBounds(r);
      return;
    }
    if (Platform.isMacOS) await _ownTask(() => _hideMenuBar(on));
    return on ? windowManager.maximize() : windowManager.unmaximize();
  }
}

/// Runs [call] in an event-loop task of its own. On macOS the engine's UI
/// and platform threads are one, and an AppKit call that resizes the window,
/// such as showing the menu bar over a window that covers the screen, draws
/// a whole frame within it. Made between a frame's begin and its draw, as a
/// change that a frame callback started is, that inner frame ends the outer
/// one's time stamp and the outer draw fails its null check
/// [SchedulerBinding.handleDrawFrame, engine PlatformConfiguration::BeginFrame
/// at deb287481e3c].
Future<void> _ownTask(void Function() call) => Future<void>(call);

/// The AppKit calls that the plugin lacks, through the Objective-C runtime.
abstract final class _AppKit {
  static final _objc = DynamicLibrary.open('/usr/lib/libobjc.A.dylib');
  static final _class = _objc
      .lookupFunction<
        Pointer<Void> Function(Pointer<Utf8>),
        Pointer<Void> Function(Pointer<Utf8>)
      >('objc_getClass');
  static final _sel = _objc
      .lookupFunction<
        Pointer<Void> Function(Pointer<Utf8>),
        Pointer<Void> Function(Pointer<Utf8>)
      >('sel_registerName');
  static final _send = _objc
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>, Pointer<Void>),
        Pointer<Void> Function(Pointer<Void>, Pointer<Void>)
      >('objc_msgSend');
  static final _sendWord = _objc
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>, Pointer<Void>, Int64),
        Pointer<Void> Function(Pointer<Void>, Pointer<Void>, int)
      >('objc_msgSend');

  /// Sends [selector] with the integer argument [arg] to NSApp, or to its
  /// window of the number [window]. Returns the answer.
  static Pointer<Void> send(String selector, int arg, {int? window}) =>
      using((a) {
        Pointer<Void> sel(String s) => _sel(s.toNativeUtf8(allocator: a));
        var to = _send(
          _class('NSApplication'.toNativeUtf8(allocator: a)),
          sel('sharedApplication'),
        );
        if (window != null) {
          to = _sendWord(to, sel('windowWithWindowNumber:'), window);
          if (to == nullptr) return nullptr;
        }
        return _sendWord(to, sel(selector), arg);
      });
}

/// Hides the menu bar and the Dock while the player is the active app, as
/// NSApplication's auto-hide presentation options do, or shows them again.
void _hideMenuBar(bool on) =>
    // NSApplicationPresentationAutoHideDock (1) and AutoHideMenuBar (4).
    _AppKit.send('setPresentationOptions:', on ? 1 | 4 : 0);

/// The monitor of the window [hwnd] in its logical pixels.
Rect? _monitorOf(int hwnd) => using((a) {
  final info = a<w.MONITORINFO>()..ref.cbSize = sizeOf<w.MONITORINFO>();
  final monitor = w.MonitorFromWindow(hwnd, w.MONITOR_DEFAULTTONEAREST);
  if (w.GetMonitorInfo(monitor, info) == 0) return null;
  final m = info.ref.rcMonitor;
  final scale = w.GetDpiForWindow(hwnd) / 96;
  return Rect.fromLTRB(
    m.left / scale,
    m.top / scale,
    m.right / scale,
    m.bottom / scale,
  );
});

/// [r], in the logical pixels of the window [hwnd], overlaps a monitor.
bool _onAMonitor(int hwnd, Rect r) => using((a) {
  final scale = w.GetDpiForWindow(hwnd) / 96;
  final rect = a<w.RECT>();
  rect.ref
    ..left = (r.left * scale).round()
    ..top = (r.top * scale).round()
    ..right = (r.right * scale).round()
    ..bottom = (r.bottom * scale).round();
  return w.MonitorFromRect(rect, w.MONITOR_DEFAULTTONULL) != 0;
});
