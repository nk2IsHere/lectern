import 'package:lectern_mod/lectern_mod.dart';

/// The HDR option, `1` for on. Off by default.
const hdrOption = 'Player - HDR';

/// The peak, in percent of the display's headroom from 25 to 100 or in nits
/// from 400 to 10,000 where the display is in nits. The default is the peak of
/// the display.
const peakOptionName = 'Player - HDR Peak';

/// The paper white in nits from 80 to 500. The default is the system's
/// brightness of content that is not HDR.
const whiteOption = 'Player - Paper White';

/// The black level from -100 to 100, 0 by default.
const blackOption = 'Player - HDR Black';

/// The factor on the colour of flames, sparks and glows in percent, from 100
/// to 800.
const particlesOption = 'Player - HDR Particles';

const particlesDefault = 400;

/// The mod's options and the values that follow from them and the display.
mixin HdrOptions on Player {
  /// Opens the setup page at its first step.
  void openSetup();

  /// The HDR option.
  bool get on => options[hdrOption] == '1';

  /// The peak over white that a capture asks for, or null outside of one.
  double? get capturePeak => display.offscreen ? display.capturePeak : null;

  /// Whether the mod draws the frames.
  bool get active =>
      display.offscreen ? capturePeak != null : display.canShowHdr && on;

  /// The peak option as a share of the display's headroom, or in nits.
  double get peakOption {
    final v = double.tryParse(options[peakOptionName] ?? '');
    return display.nits
        ? (v ?? display.peak).clamp(400, 10000)
        : (v ?? 100).clamp(25, 100) / 100;
  }

  /// The paper white in nits.
  double get white =>
      (double.tryParse(options[whiteOption] ?? '') ?? display.paperWhite).clamp(
        80,
        500,
      );

  /// The black level from -1 to 1.
  double get black =>
      (double.tryParse(options[blackOption] ?? '') ?? 0).clamp(-100, 100) / 100;

  /// The factor on the colour of glowing particles, from 1 to 8.
  double get particleGain =>
      (double.tryParse(options[particlesOption] ?? '') ?? particlesDefault)
          .clamp(100, 800) /
      100;

  /// The peak over white that the last pass maps the highlights to. 0 leaves
  /// out the curve.
  double get peak {
    if (capturePeak case final p?) return p;
    if (display.nits) return peakOption / white;
    final top = 1 + (display.headroom - 1) * peakOption;
    return display.headroomNow < top ? display.headroomNow : top;
  }
}
