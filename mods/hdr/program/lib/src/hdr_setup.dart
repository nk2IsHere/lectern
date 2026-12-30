import 'package:lectern_mod/lectern_mod.dart';

import 'extended_srgb.dart';
import 'hdr_options.dart';

/// The encoded value of the black step's logo before the black level.
const _blackLogo = 3 / 255;

/// The state of the page screens/setup.rfwtxt, which sets the HDR output in
/// three steps.
///
/// The peak step shows a logo at the chosen peak over a field at the display's
/// top. The slider rises until the logo just disappears. The step of paper
/// white shows key art beside a panel of the menus with a slider, or says that
/// white follows the system where the display is not in nits. The black step
/// shows the logo near black on black. The slider moves the black level until
/// the logo is barely visible.
final class HdrSetup {
  HdrSetup(this._mod);

  static const _peakStep = 0, _whiteStep = 1, _blackStep = 2;

  final HdrOptions _mod;
  int _step = _peakStep;

  bool get _nits => _mod.display.nits;
  bool get _hasSlider => _step != _whiteStep || _nits;

  double get _slider => switch (_step) {
    _peakStep =>
      _nits ? (_mod.peakOption - 400) / 9600 : (_mod.peakOption - 0.25) / 0.75,
    _whiteStep => (_mod.white - 80) / 420,
    _ => (_mod.black + 1) / 2,
  };

  /// The encoded values of the logo and the field around it.
  (double, double) get _levels {
    if (_step == _blackStep) {
      return (blackLevel(_blackLogo, _mod.black), blackLevel(0, _mod.black));
    }
    final top = _nits ? 10000 / _mod.white : _mod.display.headroom;
    final peak = _nits
        ? _mod.peakOption / _mod.white
        : 1 + (_mod.display.headroom - 1) * _mod.peakOption;
    return (srgbEncode(peak), srgbEncode(top));
  }

  String get _text => switch (_step) {
    _peakStep =>
      'Raise the slider until the logo just disappears into the background.',
    _whiteStep when !_nits =>
      'On this Mac, white follows the display brightness in System '
          'Settings. Choose Next.',
    _whiteStep =>
      'Set the slider so the white of the menu looks like the white of other '
          'windows, bright but not glaring.',
    _ => 'Lower the slider until the logo is barely visible.',
  };

  Map<String, Map<String, Object>> get values {
    final (logo, field) = _levels;
    return {
      'step': {
        'white': _step == _whiteStep,
        'text': _text,
        'next': _step == _blackStep ? 'Done' : 'Next',
      },
      'slider': {'shown': _hasSlider, 'value': _slider, 'step': _step},
      'logo': {'mask': logo, 'field': field},
    };
  }

  /// Takes the slider, Next, Back and Escape.
  void take(PageInput input) {
    switch (input.action) {
      case 'slide':
        _slide((input.value! as num).toDouble());
      case 'next':
        if (_step == _blackStep) return _mod.closePage();
        _step++;
      case PageInput.back:
        if (_step == _peakStep) return _mod.closePage();
        _step--;
    }
  }

  void _slide(double v) {
    final options = _mod.options;
    switch (_step) {
      case _peakStep:
        options.set(
          peakOptionName,
          _nits ? '${(400 + v * 9600).round()}' : '${(25 + v * 75).round()}',
        );
      case _whiteStep:
        options.set(whiteOption, '${(80 + v * 420).round()}');
      default:
        final b = ((v * 2 - 1) * 100).round();
        options.set(blackOption, b == 0 ? null : '$b');
    }
  }
}
