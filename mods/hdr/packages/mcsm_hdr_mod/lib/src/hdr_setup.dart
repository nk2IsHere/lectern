// The HDR setup in three steps, in the layout of the brightness's
// calibration. The peak step shows S2's logo at the candidate peak over a
// field at the display's top, and the slider rises until the logo just
// disappears. The paper white step shows S2's key art beside a menu panel
// with a slider on Windows and Linux, and on macOS says that white follows
// the system. The black step shows the logo near black on black, and the
// slider moves the black level until the logo is barely visible. The patterns
// of the first and last steps go through the window's surface as the
// renderer's picture does.
import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'hdr_curve.dart';
import 'hdr_display.dart';
import 'hdr_pattern.dart';

/// The setup of [display]. Left and right move the slider, Enter and Next go
/// to the next step, Escape and Back to the step before, Done closes it.
class HdrSetup extends StatefulWidget {
  const HdrSetup({super.key, required this.display, required this.options});

  final HdrDisplay display;
  final UiOptions options;

  @override
  State<HdrSetup> createState() => _HdrSetupState();
}

/// S2's logo of its recaps, 1024 texels square with an alpha of 8 bits, and
/// the band of it that the logo fills, its alpha above 8 from texel 21 to
/// 1002 and from row 367 to 657 [LOCAL S2 ui_previouslyOn_titleLogo.d3dtx].
const _logo = 'ui_previouslyOn_titleLogo';
const _logoBand = Rect.fromLTRB(16 / 1024, 362 / 1024, 1008 / 1024, 662 / 1024);

/// The encoded value of the black step's logo before the black level.
const _blackLogo = 3 / 255;

class _HdrSetupState extends State<HdrSetup> {
  static const _step = 0.02;

  /// The step shown: 0 the peak, 1 paper white, 2 the black level.
  int _page = 0;
  PatternMask? _mask;
  ui.Image? _picture, _field;
  (int, double, double)? _drawn;
  final _patternKey = GlobalKey();
  static final _probe = Platform.environment['MCSM_HDR_PROBE'] != null;

  HdrDisplay get _d => widget.display;
  bool get _relative => HdrDisplay.relative;
  bool get _hasSlider => _page != 1 || !_relative;

  double get _value => switch (_page) {
    0 =>
      _relative
          ? (_d.peakSetting - 0.25) / 0.75
          : (_d.peakSetting - 400) / 9600,
    1 => (_d.paperWhite - 80) / 420,
    _ => (_d.black + 1) / 2,
  };

  /// The pattern's logo and field as encoded values.
  (double, double) get _levels {
    if (_page == 2) {
      return (blackLevel(_blackLogo, _d.black), blackLevel(0, _d.black));
    }
    final top = _relative ? _d.potential : 10000 / _d.paperWhite;
    final peak = _relative
        ? 1 + (_d.potential - 1) * _d.peakSetting
        : _d.peakSetting / _d.paperWhite;
    return (srgbEncode(peak), srgbEncode(top));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_mask == null) {
      UiTheme.of(context).assets.loadImage(_logo).then((i) async {
        if (i == null) return;
        final m = await PatternMask.of(i, _logoBand);
        if (mounted) setState(() => _mask = m);
      });
    }
  }

  @override
  void dispose() {
    _picture?.dispose();
    _field?.dispose();
    super.dispose();
  }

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
    switch (_page) {
      case 0:
        o.setPref(
          hdrPeakKey,
          _relative
              ? '${(25 + c * 75).round()}'
              : '${(400 + c * 9600).round()}',
        );
      case 1:
        o.setPref(paperWhiteKey, '${(80 + c * 420).round()}');
      default:
        final b = ((c * 2 - 1) * 100).round();
        o.setPref(blackKey, b == 0 ? null : '$b');
    }
    setState(() {});
  }

  void _next() {
    if (_page == 2) {
      widget.options.back();
      return;
    }
    setState(() => _page++);
  }

  void _back() {
    if (_page == 0) {
      widget.options.back();
      return;
    }
    setState(() => _page--);
  }

  /// The pattern of the step shown, made again when its levels change.
  ui.Image? _pattern() {
    final m = _mask;
    if (m == null || _page == 1) return null;
    final (logo, field) = _levels;
    final key = (_page, logo, field);
    if (_drawn != key) {
      _drawn = key;
      _picture?.dispose();
      _field?.dispose();
      _picture = m.picture(logo, field);
      _field = solidPicture(field);
      if (_probe) _probeLater(m, logo, field);
    }
    return _picture;
  }

  /// Logs the window surface's values at the logo and the field once the
  /// pattern is on screen (MCSM_HDR_PROBE).
  void _probeLater(PatternMask m, double logo, double field) {
    final page = _page, value = _value;
    Timer(const Duration(milliseconds: 400), () async {
      if (!mounted) return;
      final box = _patternKey.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) return;
      final (inLogo, inField) = m.probes();
      final r = patternRect(
        box.size,
        MediaQuery.devicePixelRatioOf(context),
        m.width,
        m.height,
      );
      Offset at(Offset share) => box.localToGlobal(
        r.topLeft + Offset(share.dx * r.width, share.dy * r.height),
      );
      final s = await _d.samples([at(inLogo), at(inField)]);
      String f(List<double> v) => v.map((x) => x.toStringAsFixed(4)).join(' ');
      debugPrint(
        'hdr probe: step $page slider ${value.toStringAsFixed(2)} '
        'drawn logo ${logo.toStringAsFixed(4)} field ${field.toStringAsFixed(4)}; '
        'surface logo ${s.isEmpty ? '-' : f(s[0])} '
        'field ${s.length < 2 ? '-' : f(s[1])}',
      );
    });
  }

  String get _text => switch (_page) {
    0 =>
      'Raise the slider until the logo just disappears into the '
          'background.',
    1 when _relative =>
      'On this Mac, white follows the display brightness in System '
          'Settings. Choose Next.',
    1 =>
      'Set the slider so the white of the menu looks like the white of other '
          'windows, bright but not glaring.',
    _ => 'Lower the slider until the logo is barely visible.',
  };

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final picture = _pattern();
    return UiInputScope(
      onBack: _back,
      child: Stack(
        children: [
          const Positioned.fill(child: ColoredBox(color: Color(0xFF000000))),
          if (_page == 1)
            Positioned(
              left: 260 * px,
              top: 180 * px,
              width: 1400 * px,
              height: 520 * px,
              child: const _PaperWhiteExample(),
            )
          else
            Positioned(
              left: 460 * px,
              top: 280 * px,
              width: 1000 * px,
              height: 280 * px,
              child: PatternView(
                key: _patternKey,
                image: picture,
                field: picture == null ? null : _field,
              ),
            ),
          if (_hasSlider)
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
                        _next();
                        return null;
                      },
                    ),
                  },
                  child: Focus(
                    key: ValueKey(_page),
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
              child: UiText(_text, style: UiStyles.rowLabel, width: 1200),
            ),
          ),
          UiAt(
            left: 0,
            right: 0,
            top: 940,
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _Button(label: 'Back', onPressed: _back),
                  SizedBox(width: 40 * px),
                  _Button(
                    label: _page == 2 ? 'Done' : 'Next',
                    onPressed: _next,
                    autofocus: !_hasSlider,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Button extends StatelessWidget {
  const _Button({
    required this.label,
    required this.onPressed,
    this.autofocus = false,
  });

  final String label;
  final VoidCallback onPressed;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => UiControl(
    onPressed: onPressed,
    autofocus: autofocus,
    stateBuilder: (context, selected, pressed) => UiStoneButton(
      label: label,
      hover: selected,
      pressed: pressed,
      height: UiMetrics.button,
    ),
  );
}

/// S2's key art beside a panel of the menus with its greys and white text,
/// in the range up to paper white.
class _PaperWhiteExample extends StatelessWidget {
  const _PaperWhiteExample();

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    return Row(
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
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                UiText('Paper White', style: UiStyles.rowLabel, width: 500),
                const SizedBox(height: 24),
                // The swatches keep inside the panel at any window size.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final g in const [0x40, 0x80, 0xC0, 0xFF])
                        Container(
                          width: 60 * px,
                          height: 60 * px,
                          color: Color.fromARGB(255, g, g, g),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
