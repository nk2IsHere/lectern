import 'package:lectern_mod/lectern_mod.dart';

import 'hdr_options.dart';

/// The mod's setup page.
const setupPage = 'setup';

const _peakLeast = 400.0, _peakMost = 10000.0;

/// The rows of [m] in the Display tab. With HDR off there is only its switch.
List<SettingRow> hdrRows(HdrOptions m) {
  final nits = m.display.nits, options = m.options;
  final peak = m.peakOption, white = m.white;
  return [
    ChoiceRow(
      'hdr',
      'HDR',
      values: const ['Off', 'On'],
      index: m.on ? 1 : 0,
      onChanged: (i) => options.set(hdrOption, i == 1 ? '1' : null),
      description:
          'Shows the bright parts of the picture, such as skies, torches '
          'and flashes, brighter than white on this display. Off by '
          'default.',
    ),
    if (m.on) ...[
      SliderRow(
        'hdrPeak',
        'Peak Brightness',
        value: nits
            ? (peak - _peakLeast) / (_peakMost - _peakLeast)
            : (peak - 0.25) / 0.75,
        step: nits ? 0.01 : 0.05,
        text: nits ? '${peak.round()} nits' : '${(peak * 100).round()} %',
        onChanged: (v) => options.set(
          peakOptionName,
          nits
              ? '${(_peakLeast + v * (_peakMost - _peakLeast)).round()}'
              : '${(25 + v * 75).round()}',
        ),
        description: nits
            ? 'The brightness of the brightest highlights in nits. The '
                  'default is the display\'s highest brightness.'
            : 'The brightness of the brightest highlights, in percent of '
                  'what the display can show. The default is 100 %.',
      ),
      if (nits)
        SliderRow(
          'paperWhite',
          'Paper White',
          value: (white - 80) / 420,
          step: 0.02,
          text: '${white.round()} nits',
          onChanged: (v) =>
              options.set(whiteOption, '${(80 + v * 420).round()}'),
          description:
              'The brightness of white in the menus and in the game\'s '
              'picture. The default is the brightness that the system uses '
              'for content that is not HDR.',
        ),
      SliderRow(
        'hdrBlack',
        'Black Level',
        value: (m.black + 1) / 2,
        step: 0.02,
        text: '${(m.black * 100).round()}',
        onChanged: (v) {
          final b = ((v * 2 - 1) * 100).round();
          options.set(blackOption, b == 0 ? null : '$b');
        },
        description:
            'Raises or lowers the darkest parts of the picture. The '
            'default, 0, leaves the picture as it is.',
      ),
      SliderRow(
        'hdrParticles',
        'Glowing Particles',
        value: (m.particleGain - 1) / 7,
        step: 0.25 / 7,
        text: '${(m.particleGain * 100).round()} %',
        onChanged: (v) {
          final p = (100 + v * 700).round();
          options.set(particlesOption, p == particlesDefault ? null : '$p');
        },
        description:
            'Makes flames, sparks and glows shine brighter than in the '
            'original game. The default is $particlesDefault %.',
      ),
      ButtonRow(
        'hdrSetup',
        'HDR Setup',
        action: 'Set Up',
        onPressed: () => m.openPage(setupPage),
        description:
            'Opens a screen that helps you set Peak Brightness, Paper '
            'White and Black Level in three steps.',
      ),
    ],
  ];
}
