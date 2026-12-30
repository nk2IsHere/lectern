// The display's dynamic range and the HDR output that follows from it and
// the player's settings. The runner's display bridge answers on the channel
// `mcsm/display` with the display's range and switches the window's
// surfaces. On macOS the range is relative to the system's SDR white. On
// Windows and Linux it is in nits with a paper white of its own (the HDR
// output's design in docs/superpowers/specs).
import 'dart:io' show File, Platform;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mcsm_look/mcsm_look.dart' show RenderPrefs;
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import 'exr.dart';
import 'hdr_curve.dart';
import 'hdr_renderer.dart';

/// The HDR setting in the player's render options, `1` for on. Off by
/// default.
const hdrKey = 'Player - HDR';

/// The peak setting: on macOS in percent of the display's headroom, from 25
/// to 100, else in nits from 400 to 10,000. By default the display's peak.
const hdrPeakKey = 'Player - HDR Peak';

/// The paper white setting on Windows and Linux in nits, from 80 to 500. By
/// default the system's SDR content brightness.
const paperWhiteKey = 'Player - Paper White';

/// The black level setting from -100 to 100, 0 by default: the output
/// pass's exponent near black (hdr_curve.dart blackLevel).
const blackKey = 'Player - HDR Black';

/// The glowing particles' setting in percent, from 100 to 800. It is the
/// factor on the colour of S2's flames, sparks and glows
/// (RenderPrefs.particleGain).
const particlesKey = 'Player - HDR Particles';

/// The glowing particles' factor in percent by default.
const particlesDefault = 400;

/// The display's dynamic range as the runner reports it and the HDR output
/// that follows from it and the settings.
class HdrDisplay extends ChangeNotifier implements FrameOutput {
  HdrDisplay({bool? enabled, Map<String, String>? environment})
    : enabled = enabled ?? _pointed(),
      _env = environment ?? Platform.environment;

  static const _channel = MethodChannel('mcsm/display');

  /// The headroom of macOS displays is relative, the rest is in nits. A test
  /// sets it to run the values of both.
  static bool relative = Platform.isMacOS;

  /// True when the game folder points to the mod (its `hdr.yml`).
  final bool enabled;

  final Map<String, String> _env;

  /// True when the display can show HDR: on macOS a potential headroom above
  /// 1, on Windows HDR on in the system, on Linux a Wayland session with the
  /// engine's call.
  bool supported = false;

  /// macOS: the headroom over SDR white that the display could show, and the
  /// one that the system grants now. Both are 1 on an SDR display.
  double potential = 1, current = 1;

  /// Windows and Linux: the system's SDR content brightness and the
  /// display's peak, in nits.
  double systemPaperWhite = 203, systemPeak = 1000;

  /// The swapchain's colour space after the last switch: 0 SDR, 1 scRGB or
  /// the surfaces of macOS, 2 HDR10.
  int shown = 0;

  Map<String, String> _settings = const {};
  bool _asked = false;

  static bool _pointed() =>
      SliceOverlays.pointedFolder('${gameDir()}/hdr.yml') != null;

  /// The peak over paper white of `MCSM_HDR_CAPTURE` in an offscreen run,
  /// or null when the run keeps SDR. 0 asks for the values before the curve.
  double? get capturePeak => FrameOutputs.offscreen
      ? double.tryParse(_env['MCSM_HDR_CAPTURE'] ?? '')
      : null;

  @override
  bool get active =>
      enabled &&
      (FrameOutputs.offscreen ? capturePeak != null : supported && on);

  /// The HDR setting.
  bool get on => _settings[hdrKey] == '1';

  /// The player's render options as last given.
  Map<String, String> get settingsGiven => _settings;

  /// The peak setting as a share of the display's headroom on macOS, else in
  /// nits.
  double get peakSetting {
    final v = double.tryParse(_settings[hdrPeakKey] ?? '');
    return relative
        ? (v ?? 100).clamp(25, 100) / 100
        : (v ?? systemPeak).clamp(400, 10000);
  }

  /// The black level from -1 to 1.
  double get black =>
      (double.tryParse(_settings[blackKey] ?? '') ?? 0).clamp(-100, 100) / 100;

  /// The factor on the colour of glowing particles, from 1 to 8.
  double get particleGain =>
      (double.tryParse(_settings[particlesKey] ?? '') ?? particlesDefault)
          .clamp(100, 800) /
      100;

  /// The paper white in nits on Windows and Linux.
  double get paperWhite =>
      (double.tryParse(_settings[paperWhiteKey] ?? '') ?? systemPaperWhite)
          .clamp(80, 500);

  /// The peak over paper white that the output pass maps the highlights to.
  /// 0 leaves out the curve.
  double get peak {
    if (capturePeak case final p?) return p;
    if (relative) {
      final top = 1 + (potential - 1) * peakSetting;
      return current < top ? current : top;
    }
    return peakSetting / paperWhite;
  }

  /// Takes the player's render options [settings] and switches the window's
  /// surfaces when the HDR output changes.
  void settings(Map<String, String> settings) {
    if (!enabled) return;
    final was = (active, on, peakSetting, paperWhite);
    _settings = settings;
    if (!_asked) {
      _asked = true;
      _channel.setMethodCallHandler(_heard);
      _channel.invokeMethod<Object?>('range').then(_take, onError: (_) {});
    }
    if (was != (active, on, peakSetting, paperWhite)) _apply();
  }

  @override
  Map<String, String> renderPrefs(Map<String, String> prefs) => active
      ? {
          ...prefs,
          RenderPrefs.extendedRangeKey: '1',
          RenderPrefs.particleGainKey: '$particleGain',
        }
      : prefs;

  @override
  FrameOutputRenderer open({required bool displayValues}) =>
      HdrRenderer(this, displayValues: displayValues);

  @override
  Future<void> captured(ui.Image picture, String path) async {
    final data = await picture.toByteData(
      format: ui.ImageByteFormat.rawUnmodified,
    );
    if (data == null) return;
    final rgba = readExtended(data, picture.width * picture.height);
    // The copy holds extended sRGB. The file holds linear light.
    for (var i = 0; i < rgba.length; i++) {
      if (i % 4 != 3) rgba[i] = srgbDecode(rgba[i]);
    }
    final exr = path.replaceFirst(RegExp(r'\.png$'), '.exr');
    File(exr).writeAsBytesSync(halfExr(rgba, picture.width, picture.height));
    final range = rangeAbove(rgba);
    debugPrint(
      'hdr: $exr at peak $peak, ${(range.share * 100).toStringAsFixed(2)} % '
      'of pixels above paper white, largest ${range.largest.toStringAsFixed(3)}',
    );
  }

  /// Returns, at each of [points] in the view's logical pixels, each window
  /// surface's width, bytes a pixel and RGBA there, for checks of what
  /// reaches the compositor. Empty where the runner has no such call.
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

  Future<Object?> _heard(MethodCall call) async {
    if (call.method == 'changed') _take(call.arguments);
    return null;
  }

  void _take(Object? answer) {
    if (answer is! Map) return;
    double d(String k, double v) => (answer[k] as num?)?.toDouble() ?? v;
    final was = (supported, potential, current, active);
    supported = answer['supported'] == true;
    potential = d('potential', potential);
    current = d('current', current);
    systemPaperWhite = d('paperWhite', systemPaperWhite);
    systemPeak = d('peak', systemPeak);
    // The renderers read the peak at each frame. A change of the output
    // itself switches the surfaces and tells the renderers.
    if (was.$4 != active) _apply();
  }

  /// Switches the window's surfaces to the output of the settings. A view
  /// without its swapchain yet is asked again a few times. A display that
  /// cannot show HDR then counts as SDR.
  Future<void> _apply() async {
    // An offscreen run leaves the window as it is.
    if (!FrameOutputs.offscreen) {
      for (var attempt = 0; ; attempt++) {
        final hdr = supported && on;
        shown = await _switch(hdr);
        if (shown >= 0 || !hdr) break;
        if (attempt == 5) {
          debugPrint('hdr: the display cannot show HDR; the picture stays SDR');
          supported = false;
          shown = await _switch(false);
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
    notifyListeners();
  }

  Future<int> _switch(bool hdr) async {
    try {
      final r = await _channel.invokeMethod<Object?>('setRange', {
        'hdr': hdr,
        'headroom': hdr ? potential : 0.0,
        'paperWhite': paperWhite,
        'peak': relative ? 0.0 : peakSetting,
      });
      return r is int ? r : 0;
    } on MissingPluginException {
      return 0;
    } on PlatformException {
      return 0;
    }
  }
}
