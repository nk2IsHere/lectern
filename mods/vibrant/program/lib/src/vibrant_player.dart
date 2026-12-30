// The look's options in the settings, and the pipeline states that Lectern makes
// as soon as the look is on.
import 'dart:io' show Platform;

import 'package:lectern_mod/lectern_mod.dart';

import 'editor/look_edits.dart';
import 'editor/look_tool.dart';
import 'vibrant_bounce.dart';
import 'vibrant_fog.dart';
import 'vibrant_look.dart';
import 'vibrant_presets.dart';

/// The mod beside the game: its rows in the Graphics tab and its editor. Without the option the
/// game keeps its original look.
class VibrantPlayer extends Player {
  VibrantPlayer({bool? startsLow}) : _startsLow = startsLow ?? Platform.isMacOS;

  /// Whether the look starts with the Low preset. No Mac plays the frames of High
  /// as smoothly as a desktop computer does.
  final bool _startsLow;

  /// The bloom's strength in percent at the end of its slider.
  static const _most = 200;

  /// The options that a preset sets, as the player has them.
  Map<String, String> get _own => {
    for (final k in VibrantPreset.keys) k: ?options[k],
  };

  /// The options that choose programs, those of `look/states.json`.
  static const switches = [
    vibrantBounceKey,
    vibrantShaftsKey,
    vibrantReflectionsKey,
  ];

  @override
  PipelineStates? get pipelineStates => options[lookKey] != vibrantId
      ? null
      : PipelineStates(
          'look/states.json',
          off: {
            for (final o in switches)
              if (options[o] == 'off' ||
                  o == vibrantShaftsKey && options[noVolumesKey] == '1')
                o,
          },
          reflections: switch (options[vibrantReflectionsKey]) {
            'off' => 0,
            'high' => 2,
            _ => 1,
          },
        );

  LookTool? _editor;

  @override
  String get toolTitle => 'Look Editor';

  @override
  ToolPanel tool(ToolView view) => (_editor ??= LookTool(
    folder: '${folders.own}/look',
    file: '${folders.data}/edits.yml',
    show: (on) => options.set(lookKey, on ? vibrantId : null),
    changed: refreshLook,
    later: () => wakeAfter(LookEdits.delay),
    copy: copyText,
  )).panel(view, on: options[lookKey] == vibrantId);

  @override
  void toolClosed() {
    _editor?.close();
    _editor = null;
  }

  @override
  void woken() => _editor?.edits.flush();

  void _choosePreset() {
    if (!_startsLow) return;
    if (VibrantPreset.keys.any((k) => options[k] != null)) return;
    _setPreset(VibrantPreset.low);
  }

  void _setPreset(VibrantPreset preset) {
    final lines = display.lines;
    for (final key in VibrantPreset.keys) {
      options.set(key, preset.valueOf(key, lines));
    }
  }

  /// The row of the presets. A mix of values that no preset has reads Custom.
  SettingRow _presetRow() {
    final lines = display.lines;
    final now = VibrantPreset.of(_own, lines);
    return ChoiceRow(
      'vibrantPreset',
      'Quality',
      values: [
        for (final p in VibrantPreset.values) p.label,
        if (now == null) 'Custom',
      ],
      index: now?.index ?? VibrantPreset.values.length,
      defaultIndex: VibrantPreset.high.index,
      onChanged: (i) {
        if (i < VibrantPreset.values.length) {
          _setPreset(VibrantPreset.values[i]);
        }
      },
      description:
          'Sets Render Scale and the options below for the speed of your '
          'graphics card. Low suits laptops and Ultra fast desktop cards. On a '
          'large screen all but Ultra draw the 3D scenes at a lower resolution '
          'and scale them up. Menus and text stay sharp.',
    );
  }

  @override
  List<SettingRow> settings(String tab) {
    if (tab != 'graphics') return const [];
    final on = options[lookKey] == vibrantId;
    final bloom = (num.tryParse(options[vibrantBloomKey] ?? '') ?? 100)
        .clamp(0, _most)
        .toDouble();
    return [
      ChoiceRow(
        'vibrant',
        'Vibrant Visuals',
        values: const ['Off', 'On'],
        index: on ? 1 : 0,
        defaultIndex: 0,
        onChanged: (i) {
          options.set(lookKey, i == 1 ? vibrantId : null);
          if (i == 1) _choosePreset();
        },
        description: switch (preparing) {
          (:final done, :final all)? =>
            'Preparing ${done * 100 ~/ all} %. The graphics driver compiles '
                'the shaders of the look, which it does once. Scenes may open '
                'more slowly until then.',
          null =>
            'Changes the light and the colours of the game\'s 3D scenes in '
                'the style of Minecraft\'s Vibrant Visuals. Off by default, '
                'which keeps the look of the original game.',
        },
      ),
      if (on) ...[
        _presetRow(),
        SliderRow(
          'vibrantBloom',
          'Bloom',
          value: bloom / _most,
          defaultValue: 100 / _most,
          step: 0.05,
          text: '${bloom.round()} %',
          onChanged: (v) {
            final p = (v * _most).round();
            options.set(vibrantBloomKey, p == 100 ? null : '$p');
          },
          description:
              'The strength of the light around lamps, glowing blocks and '
              'very bright places. The default is 100 %.',
        ),
        ChoiceRow(
          'vibrantShafts',
          'Light Shafts',
          values: const ['Off', 'Medium', 'High'],
          index: switch (options[vibrantShaftsKey]) {
            'off' => 0,
            'high' => 2,
            _ => 1,
          },
          defaultIndex: 1,
          onChanged: (i) =>
              options.set(vibrantShaftsKey, const ['off', null, 'high'][i]),
          description:
              'Shows beams of sunlight, haze and the glow of lamps in the '
              'air. High has finer beams and takes more of the GPU. The '
              'default is Medium.',
        ),
        ChoiceRow(
          'vibrantBlocks',
          'Block Lights',
          values: const ['Off', 'Medium', 'High'],
          index: switch (options[vibrantBlocksKey]) {
            'off' => 0,
            'high' => 2,
            _ => 1,
          },
          defaultIndex: 1,
          onChanged: (i) =>
              options.set(vibrantBlocksKey, const ['off', null, 'high'][i]),
          description:
              'Glowstone, lamps, torches and lava light their surroundings in '
              'their own colour. High has more lights and more shadows and '
              'takes more of the GPU. The default is Medium.',
        ),
        ChoiceRow(
          'vibrantReflections',
          'Reflections',
          values: const ['Off', 'Medium', 'High'],
          index: switch (options[vibrantReflectionsKey]) {
            'off' => 0,
            'high' => 2,
            _ => 1,
          },
          defaultIndex: 1,
          onChanged: (i) => options.set(
            vibrantReflectionsKey,
            const ['off', null, 'high'][i],
          ),
          description:
              'Water, glass, metal and polished stone show what is on the '
              'screen around them. Off leaves them the colours of the sky. '
              'High finds thin things too and takes more of the GPU. The '
              'default is Medium.',
        ),
        ChoiceRow(
          'vibrantBounce',
          'Bounce Light',
          values: const ['Off', 'Medium', 'High'],
          index: switch (options[vibrantBounceKey]) {
            'off' => 0,
            'high' => 2,
            _ => 1,
          },
          defaultIndex: 1,
          onChanged: (i) =>
              options.set(vibrantBounceKey, const ['off', null, 'high'][i]),
          description:
              'Computes the light that blocks throw on each other from the '
              'sun, the sky and the lamps, in the scenes that gain by it. Off '
              'keeps the light that the original game stores for the shade. '
              'High follows the light faster and takes more of the GPU. '
              'Medium by default.',
        ),
        ChoiceRow(
          'vibrantContact',
          'Contact Shadows',
          values: const ['Off', 'On'],
          index: options[vibrantContactKey] == 'off' ? 0 : 1,
          defaultIndex: 1,
          onChanged: (i) =>
              options.set(vibrantContactKey, i == 0 ? 'off' : null),
          description:
              'Darkens corners, seams and the ground under feet and grass, '
              'which gives a scene its depth. On by default.',
        ),
        ChoiceRow(
          'vibrantAdaptation',
          'Eye Adaptation',
          values: const ['Off', 'On'],
          index: options[vibrantAdaptationKey] == '0' ? 0 : 1,
          defaultIndex: 1,
          onChanged: (i) =>
              options.set(vibrantAdaptationKey, i == 0 ? '0' : null),
          description:
              'Makes dark scenes a little brighter and bright scenes a little '
              'darker, over about a second. On by default.',
        ),
      ],
    ];
  }
}
