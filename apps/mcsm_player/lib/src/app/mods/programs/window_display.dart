// The display behind the window and the range that the window shows. The
// runner's display bridge answers on the channel `mcsm/display` with the
// display's range and switches the window's surfaces. On macOS the range is
// relative to the system's SDR white. On Windows and Linux it is in nits with a
// paper white of its own (the HDR output's design in docs/superpowers/specs).
import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:lectern_mod/host.dart' show Display, DisplayRange;
import 'package:mcsm_look_scene/mcsm_look_scene.dart' show FrameOutputs;

/// Follows the display and switches the window's range, for all mods.
final class WindowDisplay {
  /// [offscreen] is a run that draws into files. Its window stays as it is.
  WindowDisplay({required this.offscreen, double? capturePeak})
    : _display = Display(
        lines: _lines(),
        nits: !Platform.isMacOS,
        offscreen: offscreen,
        capturePeak: offscreen ? capturePeak : null,
      );

  static const _channel = MethodChannel('mcsm/display');

  final bool offscreen;

  /// The window of this run.
  static final shared = WindowDisplay(
    offscreen: FrameOutputs.offscreen,
    capturePeak: double.tryParse(
      Platform.environment['MCSM_HDR_CAPTURE'] ?? '',
    ),
  );

  static int _lines() {
    final views = PlatformDispatcher.instance.views;
    final height = views.isEmpty ? 0 : views.first.display.size.height.round();
    return height > 0 ? height : 1080;
  }

  final _displayed = <Object, void Function(Display display)>{};
  final _shown = <Object, void Function()>{};

  /// Calls [onDisplay] of the mod [by] after each change of [display], and
  /// [onShown] when the window shows the range that was asked for last, or has
  /// given it up.
  void listen(
    Object by, {
    required void Function(Display display) onDisplay,
    required void Function() onShown,
  }) {
    _displayed[by] = onDisplay;
    _shown[by] = onShown;
  }

  /// Forgets the mod [by] and gives its range back.
  void leave(Object by) {
    _displayed.remove(by);
    _shown.remove(by);
    final had = _range?.hdr ?? false;
    if (_ranges.remove(by) != null && had) unawaited(_showRange());
  }

  Display _display;
  Display get display => _display;

  /// The range that each mod asked for, the last one at the end.
  final _ranges = <Object, DisplayRange>{};

  /// The range of the window, which is the last one beyond white, else the last
  /// one.
  DisplayRange? get _range {
    DisplayRange? out;
    for (final r in _ranges.values) {
      if (r.hdr || !(out?.hdr ?? false)) out = r;
    }
    return out;
  }

  bool _started = false;

  /// Asks the runner for the display and follows its changes.
  void start() {
    if (_started) return;
    _started = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') _take(call.arguments);
      return null;
    });
    _channel.invokeMethod<Object?>('range').then(_take, onError: (_) {});
  }

  void _take(Object? answer) {
    if (answer is! Map) return;
    double d(String k, double v) => (answer[k] as num?)?.toDouble() ?? v;
    _set(
      canShowHdr: answer['supported'] == true,
      headroom: d('potential', _display.headroom),
      headroomNow: d('current', _display.headroomNow),
      paperWhite: d('paperWhite', _display.paperWhite),
      peak: d('peak', _display.peak),
    );
  }

  void _set({
    required bool canShowHdr,
    double? headroom,
    double? headroomNow,
    double? paperWhite,
    double? peak,
  }) {
    _display = Display(
      lines: _lines(),
      nits: _display.nits,
      canShowHdr: canShowHdr,
      headroom: headroom ?? _display.headroom,
      headroomNow: headroomNow ?? _display.headroomNow,
      paperWhite: paperWhite ?? _display.paperWhite,
      peak: peak ?? _display.peak,
      offscreen: _display.offscreen,
      capturePeak: _display.capturePeak,
    );
    for (final f in [..._displayed.values]) {
      f(_display);
    }
  }

  /// Switches the window's surfaces to [range] for the mod [by].
  Future<void> show(Object by, DisplayRange range) {
    _ranges
      ..remove(by)
      ..[by] = range;
    return _showRange();
  }

  /// Switches the window's surfaces to [_range]. A window without its swapchain
  /// yet is asked again a few times. A display that cannot show HDR then
  /// counts as SDR.
  Future<void> _showRange() async {
    if (!offscreen) {
      for (var attempt = 0; ; attempt++) {
        final hdr = _display.canShowHdr && (_range?.hdr ?? false);
        final shown = await _switch(hdr);
        if (shown >= 0 || !hdr) break;
        if (attempt == 5) {
          debugPrint('hdr: the display cannot show HDR; the picture stays SDR');
          _set(canShowHdr: false);
          await _switch(false);
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
    for (final f in [..._shown.values]) {
      f();
    }
  }

  Future<int> _switch(bool hdr) async {
    try {
      final r = await _channel.invokeMethod<Object?>('setRange', {
        'hdr': hdr,
        'headroom': hdr ? _display.headroom : 0.0,
        'paperWhite': _range?.paperWhite ?? _display.paperWhite,
        'peak': _range?.peak ?? _display.peak,
      });
      return r is int ? r : 0;
    } on MissingPluginException {
      return 0;
    } on PlatformException {
      return 0;
    }
  }

  /// Returns, at each of [points] in the view's logical pixels, each window
  /// surface's width, bytes a pixel and RGBA there, for checks of the values
  /// that reach the compositor. Empty where the runner has no such call.
  Future<List<List<double>>> samples(List<Offset> points) async {
    try {
      final r = await _channel.invokeMethod<List<Object?>>('samples', [
        for (final p in points) [p.dx, p.dy],
      ]);
      return [
        for (final v in r ?? const <Object?>[])
          [for (final x in v as List) (x as num).toDouble()],
      ];
    } on Object {
      return const [];
    }
  }

  /// Logs the window's values inside a mask of a mod's page and beside it, once
  /// it is on the screen (MCSM_HDR_PROBE).
  Future<void> probe(Offset mask, Offset field, double at, double under) async {
    final s = await samples([mask, field]);
    String f(List<double> v) => v.map((x) => x.toStringAsFixed(4)).join(' ');
    debugPrint(
      'hdr probe: drawn mask ${at.toStringAsFixed(4)} '
      'field ${under.toStringAsFixed(4)}; '
      'surface mask ${s.isEmpty ? '-' : f(s[0])} '
      'field ${s.length < 2 ? '-' : f(s[1])}',
    );
  }
}
