// The rows of the look in the Graphics tab, and its pipeline states, which the
// player makes as soon as the look is on.
import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart' show Widget;
import 'package:mcsm_look/mcsm_look.dart' show FrameLooks;
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';

import 'editor/look_editor.dart';

/// The settings of the look. Its options show while it is on.
class VibrantSettings extends UiSettingsExtension {
  VibrantSettings({int Function()? screenLines})
    : _screenLines = screenLines ?? _linesOfScreen;

  /// The lines of the screen that the window is on.
  final int Function() _screenLines;

  static int _linesOfScreen() {
    final views = PlatformDispatcher.instance.views;
    final height = views.isEmpty ? 0 : views.first.display.size.height.round();
    return height > 0 ? height : 1080;
  }

  static const _most = 200;

  VibrantStates? _states;
  Map<String, String>? _prefs;
  bool _loading = false;

  /// Starts the work on the look's states for the options [prefs], or ends it
  /// while the look is off.
  @override
  void optionsChanged(Map<String, String> prefs) {
    if (!StateMaker.supported) return;
    _prefs = {...prefs};
    if (prefs[FrameLooks.key] != vibrantId) return LookStates.shared.stop();
    unawaited(_start());
  }

  Future<void> _start() async {
    if (_loading) return;
    _loading = true;
    try {
      if (FramePrograms.loaded == null) {
        await FramePrograms.load(rootBundle.load, rootBundle.loadString);
      }
      final folder = vibrantFolder();
      if (folder == null) return;
      final wanted = (_states ??= VibrantStates.read(
        folder,
      ))?.statesFor(_prefs!);
      if (wanted == null) return LookStates.shared.stop();
      LookStates.shared.start(wanted.states, wanted.scenes);
    } on Object {
      // The frames make the states then, and the renderer reports the problem.
    } finally {
      _loading = false;
    }
  }

  @override
  Widget? tool(UiToolHost host) => switch (vibrantFolder()) {
    null => null,
    final folder => LookEditor(
      host: host,
      folder: '$folder/look',
      file: vibrantEditsFile(),
    ),
  };

  /// Gives a player who turns the look on for the first time the preset that
  /// suits a Mac, whose GPU is that of a laptop in most cases.
  void _choosePreset(UiOptions options) {
    if (defaultTargetPlatform != TargetPlatform.macOS) return;
    if (VibrantPreset.keys.any(options.prefs.containsKey)) return;
    _setPreset(options, VibrantPreset.low);
  }

  void _setPreset(UiOptions options, VibrantPreset preset) {
    final lines = _screenLines();
    for (final key in VibrantPreset.keys) {
      options.setPref(key, preset.valueOf(key, lines));
    }
  }

  /// The row of the presets. A mix of values that no preset has reads Custom.
  UiSetting _presetRow(UiOptions options) {
    final lines = _screenLines();
    final now = VibrantPreset.of(options.prefs, lines);
    return UiSettingChoice(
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
          _setPreset(options, VibrantPreset.values[i]);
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
        onChanged: (i) {
          options.setPref(FrameLooks.key, i == 1 ? vibrantId : null);
          if (i == 1) _choosePreset(options);
        },
        description: switch (LookStates.shared.progress) {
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
        _presetRow(options),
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
          'vibrantContact',
          'Contact Shadows',
          values: const ['Off', 'On'],
          index: prefs[vibrantContactKey] == 'off' ? 0 : 1,
          defaultIndex: 1,
          onChanged: (i) =>
              options.setPref(vibrantContactKey, i == 0 ? 'off' : null),
          description:
              'Darkens corners, seams and the ground under feet and grass, '
              'which gives a scene its depth. On by default.',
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
