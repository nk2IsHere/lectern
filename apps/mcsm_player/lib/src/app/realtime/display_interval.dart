import 'dart:ui' as ui;

/// The interval of the frames of the display that has the window.
abstract final class DisplayInterval {
  /// The interval in seconds, unrounded, 0 where the rate is not known.
  static double seconds() {
    final hz = _rate();
    return hz >= 24 ? 1 / hz : 0;
  }

  /// The interval in microseconds, that of 60 Hz where the rate is not known.
  static int micros() {
    final hz = _rate();
    return hz >= 24 ? (1e6 / hz).round() : 16667;
  }

  /// The display's refresh rate, 0 without a view and when the embedder names no
  /// display for it (Linux's GTK embedder under a headless Wayland compositor,
  /// where `FlutterView.display` fails its null check).
  static double _rate() {
    final views = ui.PlatformDispatcher.instance.views;
    if (views.isEmpty) return 0;
    try {
      return views.first.display.refreshRate;
    } on TypeError {
      return 0;
    }
  }
}
