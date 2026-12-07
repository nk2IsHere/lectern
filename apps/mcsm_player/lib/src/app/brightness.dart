// The player's own brightness: a gamma curve over the 3D picture, not over
// the UI, kept with the player's options, and its calibration screen in
// the menus' look after S2's own (Menu_Gamma.lua and ui_popupGamma.scene:
// a logo that should be barely visible, a slider and the way out).
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

/// The option of the brightness in the player's render options, in percent
/// from 50 to 150. Without it the picture is as the renderer draws it.
const brightnessKey = 'Player - Brightness';

/// The brightness of [prefs] as a share of the slider, 0.5 by default.
double brightnessOf(Map<String, String> prefs) =>
    ((int.tryParse(prefs[brightnessKey] ?? '') ?? 100).clamp(50, 150) - 50) /
    100;

/// The option's value for the slider's share [v].
String brightnessValue(double v) => '${(50 + v.clamp(0.0, 1.0) * 100).round()}';

/// The exponent of the gamma curve for the slider's share [v]: 1 at the
/// middle, under 1 above it (brighter), over 1 below it.
double brightnessExponent(double v) => 1 / (0.5 + v.clamp(0.0, 1.0));

/// Whether [prefs] hold a brightness, which the calibration sets.
bool brightnessSet(Map<String, String> prefs) =>
    prefs.containsKey(brightnessKey);

/// [child] with the brightness [v] (a slider's share) applied as a gamma
/// curve. At the middle, or where the engine has no shader filters (the
/// tests' engine), the child draws as it is.
class UiBrightness extends StatefulWidget {
  const UiBrightness({super.key, required this.value, required this.child});

  final double value;
  final Widget child;

  @override
  State<UiBrightness> createState() => _UiBrightnessState();
}

class _UiBrightnessState extends State<UiBrightness> {
  static Future<ui.FragmentProgram?>? _loading;
  static ui.FragmentProgram? _program;
  ui.FragmentShader? _shader;

  @override
  void initState() {
    super.initState();
    if (_program == null && ui.ImageFilter.isShaderFilterSupported) {
      _loading ??= ui.FragmentProgram.fromAsset(
        'shaders/brightness.frag',
      ).then<ui.FragmentProgram?>((p) => p, onError: (_) => null);
      _loading!.then((p) {
        _program = p;
        if (mounted && p != null) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = brightnessExponent(widget.value);
    final program = _program;
    if ((e - 1).abs() < 1e-6 || program == null) return widget.child;
    final shader = _shader ??= program.fragmentShader();
    shader.setFloat(2, e);
    return ImageFiltered(
      imageFilter: ui.ImageFilter.shader(shader),
      child: widget.child,
    );
  }
}

/// The calibration screen with the game's logo dark on black under the
/// brightness, the game's description, the slider and Done. Left and right
/// (or a pad's d-pad) move the slider, Enter, Escape and the button finish
/// with the value shown.
class BrightnessSetup extends StatefulWidget {
  const BrightnessSetup({
    super.key,
    required this.value,
    required this.onChanged,
    required this.onDone,
    this.description = 'Adjust the slider so the logo is barely visible.',
    this.done = 'Done',
  });

  final double value;
  final ValueChanged<double> onChanged;
  final VoidCallback onDone;
  final String description, done;

  @override
  State<BrightnessSetup> createState() => _BrightnessSetupState();
}

class _BrightnessSetupState extends State<BrightnessSetup> {
  static const _step = 0.05;

  void _set(double v) {
    final c = ((v / _step).round() * _step).clamp(0.0, 1.0);
    if ((c - widget.value).abs() < 1e-9) {
      // A step past an end is refused. A drag that stays on the value is
      // silent.
      if ((v < 0 || v > 1) && UiSliderPace.due()) {
        UiTheme.of(context).sounds.play(UiSound.locked);
      }
      return;
    }
    if (UiSliderPace.due()) {
      UiTheme.of(
        context,
      ).sounds.play(c > widget.value ? UiSound.sliderUp : UiSound.sliderDown);
    }
    widget.onChanged(c);
  }

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    return UiInputScope(
      onBack: widget.onDone,
      child: Stack(
        children: [
          const Positioned.fill(child: ColoredBox(color: Color(0xFF000000))),
          Positioned(
            left: 460 * px,
            top: 280 * px,
            width: 1000 * px,
            height: 280 * px,
            child: UiBrightness(value: widget.value, child: const _GammaLogo()),
          ),
          UiAt(
            left: 0,
            right: 0,
            top: 760,
            child: Center(
              // The actions above the focus, where the keys look them up.
              child: Actions(
                actions: {
                  UiAdjustIntent: CallbackAction<UiAdjustIntent>(
                    onInvoke: (i) {
                      _set(widget.value + i.step * _step);
                      return null;
                    },
                  ),
                  ActivateIntent: CallbackAction<ActivateIntent>(
                    onInvoke: (_) {
                      UiTheme.of(context).sounds.play(UiSound.press);
                      widget.onDone();
                      return null;
                    },
                  ),
                },
                child: Focus(
                  autofocus: true,
                  child: UiSliderBar(
                    value: widget.value,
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
                widget.description,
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
              child: _DoneButton(label: widget.done, onPressed: widget.onDone),
            ),
          ),
        ],
      ),
    );
  }
}

/// The logo that the curve brings out or sinks. S2's gamma picture is its
/// logo in a near black (5, 7, 5) over black [LOCAL S2 ui_gamma_image.d3dtx,
/// ui_popupGamma.scene]. A game folder without S2 draws S1's title at the
/// same level.
class _GammaLogo extends StatelessWidget {
  const _GammaLogo();

  static const _clear = Color(0x00000000);

  /// S1's title scaled down to the gamma picture's level, its white near
  /// (7, 7, 7), its letters kept apart by their shading.
  static const _nearBlack = ColorFilter.matrix([
    0.03, 0, 0, 0, 0, //
    0, 0.03, 0, 0, 0, //
    0, 0, 0.03, 0, 0, //
    0, 0, 0, 1, 0, //
  ]);

  @override
  Widget build(BuildContext context) {
    final assets = UiTheme.of(context).assets;
    if (assets.image('ui_gamma_image') != null ||
        assets.image('ui_menu_title') == null) {
      return const UiImage(
        'ui_gamma_image',
        region: Rect.fromLTRB(0, 0.36, 1, 0.64),
        fallback: _clear,
      );
    }
    // S1's title mesh is 5.12 by 1.65 units over the texture's rows from
    // 0.206 to 0.767 [SRC S1 ui_menu_title.d3dmesh].
    return const Center(
      child: AspectRatio(
        aspectRatio: 5.12 / 1.651,
        child: ColorFiltered(
          colorFilter: _nearBlack,
          child: UiImage(
            'ui_menu_title',
            region: Rect.fromLTRB(0, 0.2059, 1, 0.7666),
            fallback: _clear,
          ),
        ),
      ),
    );
  }
}

class _DoneButton extends StatelessWidget {
  const _DoneButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => UiControl(
    onPressed: onPressed,
    // The slider keeps the keys' focus. The mouse selects the button.
    stateBuilder: (context, selected, pressed) => UiStoneButton(
      label: label,
      hover: selected,
      pressed: pressed,
      height: UiMetrics.button,
    ),
  );
}
