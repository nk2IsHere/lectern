// The HDR rows of the Display tab and the page of the setup screen.
import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'hdr_display.dart';
import 'hdr_setup.dart';

/// The page of the HDR setup screen in the main menu.
const hdrSetupPage = 'settings:hdr';

/// The HDR settings of [display] in the Display tab and its setup page.
class HdrSettings extends UiSettingsExtension {
  HdrSettings(this.display);

  final HdrDisplay display;

  @override
  void optionsChanged(Map<String, String> prefs) => display.settings(prefs);

  @override
  List<UiSetting> rows(String tab, UiOptions options) {
    if (tab != 'display' || !display.enabled || !display.supported) {
      return const [];
    }
    final on = display.on;
    final relative = HdrDisplay.relative;
    final peak = display.peakSetting;
    final white = display.paperWhite;
    return [
      UiSettingChoice(
        'hdr',
        'HDR',
        values: const ['Off', 'On'],
        index: on ? 1 : 0,
        onChanged: (i) => options.setPref(hdrKey, i == 1 ? '1' : null),
        description:
            'Shows the bright parts of the picture, such as skies, torches '
            'and flashes, brighter than white on this display. Off by '
            'default.',
      ),
      if (on) ...[
        UiSettingSlider(
          'hdrPeak',
          'Peak Brightness',
          value: relative
              ? (peak - 0.25) / 0.75
              : (peak - _peakLeast) / (_peakMost - _peakLeast),
          step: relative ? 0.05 : 0.01,
          text: relative ? '${(peak * 100).round()} %' : '${peak.round()} nits',
          onChanged: (v) => options.setPref(
            hdrPeakKey,
            relative
                ? '${(25 + v * 75).round()}'
                : '${(_peakLeast + v * (_peakMost - _peakLeast)).round()}',
          ),
          description: relative
              ? 'The brightest highlight in percent of what the display can '
                    'show. Default 100 %.'
              : 'The brightest highlight in nits. Default the display\'s '
                    'peak.',
        ),
        if (!relative)
          UiSettingSlider(
            'paperWhite',
            'Paper White',
            value: (white - 80) / 420,
            step: 0.02,
            text: '${white.round()} nits',
            onChanged: (v) =>
                options.setPref(paperWhiteKey, '${(80 + v * 420).round()}'),
            description:
                'The brightness of white in the menus and of the picture up '
                'to white. Default the system\'s SDR content brightness.',
          ),
        UiSettingSlider(
          'hdrBlack',
          'Black Level',
          value: (display.black + 1) / 2,
          step: 0.02,
          text: '${(display.black * 100).round()}',
          onChanged: (v) {
            final b = ((v * 2 - 1) * 100).round();
            options.setPref(blackKey, b == 0 ? null : '$b');
          },
          description:
              'Lifts or sinks the darkest parts of the picture. Default 0, '
              'the picture as it is.',
        ),
        UiSettingSlider(
          'hdrParticles',
          'Glowing Particles',
          value: (display.particleGain - 1) / 7,
          step: 0.25 / 7,
          text: '${(display.particleGain * 100).round()} %',
          onChanged: (v) {
            final p = (100 + v * 700).round();
            options.setPref(particlesKey, p == particlesDefault ? null : '$p');
          },
          description:
              'Brightens flames, sparks and glows beside the light around '
              'them, beyond the game\'s own picture. Default '
              '$particlesDefault %.',
        ),
        UiSettingButton(
          'hdrSetup',
          'HDR Setup',
          action: 'Set up',
          onPressed: () => options.open(hdrSetupPage),
          description:
              'Opens the setup in three steps: the peak, paper white and the '
              'black level.',
        ),
      ],
    ];
  }

  @override
  Widget? page(String page, UiOptions options) {
    if (page != hdrSetupPage) return null;
    return UiView(
      fill: true,
      background: const ColoredBox(color: Color(0xFF000000)),
      child: FocusScope(
        autofocus: true,
        child: HdrSetup(display: display, options: options),
      ),
    );
  }
}

const _peakLeast = 400.0, _peakMost = 10000.0;
