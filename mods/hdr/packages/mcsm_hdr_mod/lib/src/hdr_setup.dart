// The HDR setup screen in the layout of the brightness's calibration. Its
// first page shows S2's logo at the candidate peak over a field at 0.9 of
// it, and the slider moves the peak until the logo just disappears. Its
// second page, on Windows and Linux, shows S2's key art beside a menu panel,
// and the slider moves paper white.
import 'dart:ui' show ColorSpace;

import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'hdr_curve.dart';
import 'hdr_display.dart';

/// The setup screen of [display]. Left and right move the slider. Enter,
/// Escape and Done keep the value shown.
class HdrSetup extends StatefulWidget {
  const HdrSetup({super.key, required this.display, required this.options});

  final HdrDisplay display;
  final UiOptions options;

  @override
  State<HdrSetup> createState() => _HdrSetupState();
}

class _HdrSetupState extends State<HdrSetup> {
  static const _step = 0.02;

  /// The page shown: 0 the peak, 1 paper white.
  int _page = 0;

  HdrDisplay get _d => widget.display;

  double get _value => _page == 0
      ? (HdrDisplay.relative
            ? (_d.peakSetting - 0.25) / 0.75
            : (_d.peakSetting - 400) / 9600)
      : (_d.paperWhite - 80) / 420;

  void _set(double v) {
    final c = ((v / _step).round() * _step).clamp(0.0, 1.0);
    if ((c - _value).abs() < 1e-9) {
      if ((v < 0 || v > 1) && UiSliderPace.due()) {
        UiTheme.of(context).sounds.play(UiSound.locked);
      }
      return;
    }
    if (UiSliderPace.due()) {
      UiTheme.of(
        context,
      ).sounds.play(c > _value ? UiSound.sliderUp : UiSound.sliderDown);
    }
    final o = widget.options;
    if (_page == 1) {
      o.setPref(paperWhiteKey, '${(80 + c * 420).round()}');
    } else if (HdrDisplay.relative) {
      o.setPref(hdrPeakKey, '${(25 + c * 75).round()}');
    } else {
      o.setPref(hdrPeakKey, '${(400 + c * 9600).round()}');
    }
    setState(() {});
  }

  void _done() {
    if (_page == 0 && !HdrDisplay.relative) {
      setState(() => _page = 1);
      return;
    }
    widget.options.back();
  }

  /// The candidate peak as a linear value over paper white.
  double get _peakLinear => HdrDisplay.relative
      ? 1 + (_d.potential - 1) * _d.peakSetting
      : _d.peakSetting / _d.paperWhite;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final peakPage = _page == 0;
    return UiInputScope(
      onBack: widget.options.back,
      child: Stack(
        children: [
          const Positioned.fill(child: ColoredBox(color: Color(0xFF000000))),
          if (peakPage)
            Positioned(
              left: 460 * px,
              top: 280 * px,
              width: 1000 * px,
              height: 280 * px,
              child: _PeakField(peak: _peakLinear),
            )
          else
            Positioned(
              left: 260 * px,
              top: 180 * px,
              width: 1400 * px,
              height: 520 * px,
              child: const _PaperWhiteExample(),
            ),
          UiAt(
            left: 0,
            right: 0,
            top: 760,
            child: Center(
              child: Actions(
                actions: {
                  UiAdjustIntent: CallbackAction<UiAdjustIntent>(
                    onInvoke: (i) {
                      _set(_value + i.step * _step);
                      return null;
                    },
                  ),
                  ActivateIntent: CallbackAction<ActivateIntent>(
                    onInvoke: (_) {
                      UiTheme.of(context).sounds.play(UiSound.press);
                      _done();
                      return null;
                    },
                  ),
                },
                child: Focus(
                  autofocus: true,
                  child: UiSliderBar(
                    value: _value,
                    selected: true,
                    width: 540,
                    onSet: _set,
                  ),
                ),
              ),
            ),
          ),
          UiAt(
            left: 0,
            right: 0,
            top: 830,
            child: Center(
              child: UiText(
                peakPage
                    ? 'Adjust the slider so the logo just disappears.'
                    : 'Adjust the slider so the white of the menu looks '
                          'like the white of other windows.',
                style: UiStyles.rowLabel,
                width: 1200,
              ),
            ),
          ),
          UiAt(
            left: 0,
            right: 0,
            top: 940,
            child: Center(
              child: UiControl(
                onPressed: _done,
                stateBuilder: (context, selected, pressed) => UiStoneButton(
                  label: peakPage && !HdrDisplay.relative ? 'Next' : 'Done',
                  hover: selected,
                  pressed: pressed,
                  height: UiMetrics.button,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Returns the colour of the linear value [v] over paper white in extended
/// sRGB, the space of the window's surfaces while HDR is on.
Color extendedGrey(double v) {
  final e = srgbEncode(v);
  return Color.from(
    alpha: 1,
    red: e,
    green: e,
    blue: e,
    colorSpace: ColorSpace.extendedSRGB,
  );
}

/// S2's logo of its gamma screen at [peak] over a field at 0.9 of it. The
/// logo's dark texels become its mask.
class _PeakField extends StatelessWidget {
  const _PeakField({required this.peak});

  final double peak;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: extendedGrey(peak * 0.9),
    child: ColorFiltered(
      colorFilter: ColorFilter.mode(extendedGrey(peak), BlendMode.srcIn),
      child: const ColorFiltered(
        // The logo is near black (5, 7, 5) on black: its green, scaled up,
        // becomes the alpha of the mask [LOCAL S2 ui_gamma_image.d3dtx].
        colorFilter: ColorFilter.matrix([
          0, 0, 0, 0, 0, //
          0, 0, 0, 0, 0,
          0, 0, 0, 0, 0,
          0, 40, 0, 0, 0,
        ]),
        child: UiImage(
          'ui_gamma_image',
          region: Rect.fromLTRB(0, 0.36, 1, 0.64),
          fallback: Color(0x00000000),
        ),
      ),
    ),
  );
}

/// S2's key art beside a panel of the menus, in the SDR range.
class _PaperWhiteExample extends StatelessWidget {
  const _PaperWhiteExample();

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Expanded(
        flex: 3,
        child: UiImage('ui_carouselDisplay_imageEpisode1', cover: true),
      ),
      Expanded(
        flex: 2,
        child: ColoredBox(
          color: const Color(0xE0101010),
          child: Center(
            child: UiText('Paper White', style: UiStyles.rowLabel, width: 500),
          ),
        ),
      ),
    ],
  );
}
