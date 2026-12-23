// The rows of the look in the Graphics tab.
import 'package:mcsm_look/mcsm_look.dart' show FrameLooks;
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';

/// The settings of the look. Its options show while it is on.
class VibrantSettings extends UiSettingsExtension {
  static const _most = 200;

  @override
  List<UiSetting> rows(String tab, UiOptions options) {
    if (tab != 'graphics') return const [];
    final prefs = options.prefs;
    final on = prefs[FrameLooks.key] == vibrantId;
    final bloom = (num.tryParse(prefs[vibrantBloomKey] ?? '') ?? 100)
        .clamp(0, _most)
        .toDouble();
    return [
      UiSettingChoice(
        'vibrant',
        'Vibrant Visuals',
        values: const ['Off', 'On'],
        index: on ? 1 : 0,
        defaultIndex: 0,
        onChanged: (i) =>
            options.setPref(FrameLooks.key, i == 1 ? vibrantId : null),
        description:
            'Changes the light and the colours of the game\'s 3D scenes in '
            'the style of Minecraft\'s Vibrant Visuals. Off by default, which '
            'keeps the look of the original game.',
      ),
      if (on) ...[
        UiSettingSlider(
          'vibrantBloom',
          'Bloom',
          value: bloom / _most,
          defaultValue: 100 / _most,
          step: 0.05,
          text: '${bloom.round()} %',
          onChanged: (v) {
            final p = (v * _most).round();
            options.setPref(vibrantBloomKey, p == 100 ? null : '$p');
          },
          description:
              'The strength of the light around lamps, glowing blocks and '
              'very bright places. The default is 100 %.',
        ),
        UiSettingChoice(
          'vibrantShafts',
          'Light Shafts',
          values: const ['Off', 'Medium', 'High'],
          index: switch (prefs[vibrantShaftsKey]) {
            'off' => 0,
            'high' => 2,
            _ => 1,
          },
          defaultIndex: 1,
          onChanged: (i) =>
              options.setPref(vibrantShaftsKey, const ['off', null, 'high'][i]),
          description:
              'Shows beams of sunlight, haze and the glow of lamps in the '
              'air. High has finer beams and takes more of the GPU. The '
              'default is Medium.',
        ),
        UiSettingChoice(
          'vibrantBlocks',
          'Block Lights',
          values: const ['Off', 'Medium', 'High'],
          index: switch (prefs[vibrantBlocksKey]) {
            'off' => 0,
            'high' => 2,
            _ => 1,
          },
          defaultIndex: 1,
          onChanged: (i) =>
              options.setPref(vibrantBlocksKey, const ['off', null, 'high'][i]),
          description:
              'Glowstone, lamps, torches and lava light their surroundings in '
              'their own colour. High has more lights and more shadows and '
              'takes more of the GPU. The default is Medium.',
        ),
        UiSettingChoice(
          'vibrantReflections',
          'Reflections',
          values: const ['Off', 'Medium', 'High'],
          index: switch (prefs[vibrantReflectionsKey]) {
            'off' => 0,
            'high' => 2,
            _ => 1,
          },
          defaultIndex: 1,
          onChanged: (i) => options.setPref(
            vibrantReflectionsKey,
            const ['off', null, 'high'][i],
          ),
          description:
              'Water, glass, metal and polished stone show what is on the '
              'screen around them. Off leaves them the colours of the sky. '
              'High finds thin things too and takes more of the GPU. The '
              'default is Medium.',
        ),
        UiSettingChoice(
          'vibrantBounce',
          'Bounce Light',
          values: const ['Off', 'Medium', 'High'],
          index: switch (prefs[vibrantBounceKey]) {
            'off' => 0,
            'high' => 2,
            _ => 1,
          },
          defaultIndex: 1,
          onChanged: (i) =>
              options.setPref(vibrantBounceKey, const ['off', null, 'high'][i]),
          description:
              'Computes the light that blocks throw on each other from the '
              'sun, the sky and the lamps, in the scenes that gain by it. Off '
              'keeps the light that the original game stores for the shade. '
              'High follows the light faster and takes more of the GPU. '
              'Medium by default.',
        ),
        UiSettingChoice(
          'vibrantAdaptation',
          'Eye Adaptation',
          values: const ['Off', 'On'],
          index: prefs[vibrantAdaptationKey] == '0' ? 0 : 1,
          defaultIndex: 1,
          onChanged: (i) =>
              options.setPref(vibrantAdaptationKey, i == 0 ? '0' : null),
          description:
              'Makes dark scenes a little brighter and bright scenes a little '
              'darker, over about a second. On by default.',
        ),
      ],
    ];
  }
}
