// The main menu's settings as tabs: the game's own settings pages' items
// with their labels and tooltips [SRC Menu_Options.lua of both seasons:
// Menu_Controls, Menu_AudioDisplay (S1's Menu_AV), Menu_Gameplay,
// Menu_Graphics] with the player's own options, the input device and the
// graphics options. The game's prefs are written as its Options menus
// write them (SettingsHost.setPref).
import 'package:flutter/widgets.dart';
import 'package:mcsm_game/mcsm_game.dart' show keepVerbGapsPref;
import 'package:mcsm_paths/mcsm_paths.dart' show PlayerMods;
import 'package:mcsm_ui/mcsm_ui.dart';

import '../brightness.dart';
import '../developer_options.dart';
import '../launch/args.dart' show InputKind;
import '../launch/graphics_options.dart' show graphicsOptions;
import '../launch/launcher.dart' show inputChoices, selectedInput;
import '../mods/mods_rows.dart';
import '../platform/bindings.dart';
import '../platform/fight_bindings.dart';
import '../platform/frame_delivery.dart';
import '../platform/frame_rate_limit.dart';
import '../platform/mod_actions.dart';
import '../platform/ui_msaa.dart';
import '../platform/window_mode.dart' show WindowModes;
import '../setup/game_tab.dart';
import '../update/updater.dart' show updateCheckKey, updateCheckOn;
import 'audio_rows.dart';
import 'game_catalog.dart' show CatalogEntry;
import 'game_menu.dart';
import 'menu_look.dart';
import 'menu_volumes.dart';
import 'player_rows.dart';
import 'prompts_row.dart';
import 'window_mode_row.dart';

/// The text nodes of the settings beside the main menu's, the tooltips the
/// game's settings rows show and the labels of its pages.
const settingsTextNodes = [
  'label_gameplay',
  'label_mainmenu',
  'label_hbaoQuality',
  'label_dofQuality',
  'label_bokehQuality',
  'tooltip_volumeMaster',
  'tooltip_volumeMusic',
  'tooltip_subtitles',
  'tooltip_subtitleSize',
  'tooltip_invertY',
  'tooltip_displayStyle',
  'tooltip_hbaoQuality',
  'tooltip_dofQuality',
  'tooltip_bokehQuality',
];

/// The tab ids in their order, which `--menu-press` also takes.
const settingsTabIds = [
  'controls',
  'audio',
  'display',
  'graphics',
  'gameplay',
  modsTabId,
  'game',
];

/// What the tabs of Settings read and set, in the main menu and in play.
abstract interface class SettingsHost {
  /// The text of the game's [node], else [fallback].
  String text(String node, String fallback);

  /// The game's pref [key].
  Object? pref(String key);

  /// Sets the game's pref [key] as its Options menu sets it.
  void setPref(String key, Object value);

  /// The player's own options.
  PlayerOptions get options;

  /// The game folder's episodes by season, for the main menu's look.
  Map<int, List<CatalogEntry>> get catalog;

  /// The seasons whose main menu shows from their menu's files.
  Set<int> get earlySeasons;

  /// The still picture of the main page, for the brightness's example.
  String get stillArt;

  /// The changes since Settings opened or since the last Apply.
  UiSettingsChanges get settingsChanges;

  /// The player's mods.
  ModsView get mods;

  void open(String page);
  void back();
}

/// The tabs that Settings shows in the main menu and in play, in their
/// order, each with Reset to Defaults and its changes kept for Restore.
List<UiSettingsTab> settingsTabs(SettingsHost m) {
  final c = m.settingsChanges
    ..header = m.text('popup_settingsconfirm_header', 'Apply Changes')
    ..applyLabel = m.text('label_apply', 'Apply')
    ..restoreLabel = m.text('label_restore', 'Restore');
  final b = m.options.bindings;
  return [
    c.track(
      _controls(m),
      kept: [
        UiKeptValue(
          'bindings',
          'Key Bindings',
          owns: (id) =>
              id == 'resetBindings' ||
              id.startsWith('key:') ||
              id.startsWith('pad:') ||
              id.startsWith('dev:') ||
              id.startsWith('mod:'),
          capture: () => InputBindings.fromJson(b.toJson()),
          put: (v) => m.options.onBindings(v as InputBindings),
          reset: () => m.options.onBindings(InputBindings.defaults()),
        ),
      ],
    ),
    c.track(_audio(m)),
    c.track(_display(m)),
    c.track(_graphics(m)),
    c.track(_gameplay(m)),
    c.track(modsTab(m.mods)),
  ];
}

/// The settings screen of [m] with the tab [m.settingsTab] shown.
UiSettingsPage settingsPage(GameMenuState m) => UiSettingsPage(
  path: [
    m.text('label_mainmenu', 'Main Menu'),
    m.text('label_settings', 'Settings'),
  ],
  changes: m.settingsChanges,
  tabs: [
    ...settingsTabs(m),
    gameTab(
      m.widget.catalog,
      open: m.openSetup,
      setup: m.setup,
      confirm: m.confirm,
      updater: m.updater,
      checkOn: updateCheckOn(m.widget.options.renderPrefs),
      onCheckOn: (on) =>
          m.widget.options.onRenderPref(updateCheckKey, on ? null : '0'),
      quit: m.widget.onExit,
    ),
  ],
  // The way back from a mod's page returns to its row.
  focus: m.focusOf['settings'],
  tab: m.settingsTab,
  onTab: m.setSettingsTab,
  onBack: m.back,
);

double _num(Object? v, double fallback) => v is num ? v.toDouble() : fallback;

bool _flag(SettingsHost m, String key, bool fallback) =>
    m.pref(key) is bool ? m.pref(key)! as bool : fallback;

UiSettingCheck _check(
  SettingsHost m,
  String id,
  String label,
  String key,
  bool fallback, {
  String tooltip = '',
}) => UiSettingCheck(
  id,
  label,
  value: _flag(m, key, fallback),
  defaultValue: fallback,
  onChanged: (v) => m.setPref(key, v),
  description: tooltip.isEmpty ? '' : m.text(tooltip, ''),
);

UiSettingsTab _controls(SettingsHost m) {
  final o = m.options;
  final inputs = inputChoices(o.inputDevice, o.pads);
  final input = selectedInput(o.inputDevice, o.pads);
  final index = inputs.indexWhere((e) => e.$1 == input);
  return UiSettingsTab('controls', m.text('label_controls', 'Controls'), [
    UiSettingChoice(
      'input',
      'Input',
      values: [
        for (final (device, label) in inputs)
          device.kind == InputKind.auto ? 'Auto' : label,
      ],
      index: index < 0 ? 0 : index,
      defaultIndex: switch (inputs.indexWhere(
        (e) => e.$1.kind == InputKind.auto,
      )) {
        final i when i >= 0 => i,
        _ => null,
      },
      onChanged: (i) => o.onInputDevice(inputs[i].$1),
      description:
          'The device that you play with. The game shows its button '
          'prompts for it. Auto uses a controller while one is connected '
          'and the keyboard and mouse otherwise.',
    ),
    promptsRow(o),
    mouseSensitivityRow(MenuOptions(m)),
    // The controls diagram of S2's Controls page [SRC Menu_Controls.lua].
    UiSettingButton(
      'diagram',
      m.text('label_controls', 'Controls'),
      action: 'Show',
      onPressed: () => m.open('settings:diagram'),
      description: 'Shows a picture of the controls for the device in use.',
    ),
    ...bindingRows(m),
    ...UiSettingsExtensions.rowsOf('controls', MenuOptions(m)),
  ]);
}

/// The rows of the game's volume prefs of [m], as the Game Setup's Conversion
/// tab shows them and, with [all], Settings, Audio.
List<UiSetting> menuVolumeRows(SettingsHost m, {bool all = false}) =>
    volumeRows(
      value: (v) => _num(m.pref(v.pref), 1),
      onChanged: (v, x) => m.setPref(v.pref, x),
      text: m.text,
      all: all,
    );

UiSettingsTab _audio(SettingsHost m) => UiSettingsTab('audio', 'Audio', [
  ...menuVolumeRows(m, all: true),
  if (m.options.onAudio case final on?)
    ...audioOutputRows(
      choice: m.options.audio,
      devices: m.options.audioDevices,
      opened: m.options.audioOpened,
      onChanged: on,
    ),
  ...UiSettingsExtensions.rowsOf('audio', MenuOptions(m)),
]);

/// Subtitle Size's values [SRC Menu_Options.lua Menu_AudioDisplay: {0, 0.5,
/// 1}, small, medium, large].
const _sizes = [0.0, 0.5, 1.0];

UiSettingsTab _display(SettingsHost m) {
  final size = _num(m.pref('Subtitle Size'), 0);
  var sizeIndex = 0;
  for (var i = 1; i < _sizes.length; i++) {
    if ((_sizes[i] - size).abs() < (_sizes[sizeIndex] - size).abs()) {
      sizeIndex = i;
    }
  }
  final on = _flag(m, 'Enable Subtitles', true);
  return UiSettingsTab('display', 'Display', [
    _check(
      m,
      'subtitles',
      m.text('label_subtitles', 'Subtitles'),
      'Enable Subtitles',
      true,
      tooltip: 'tooltip_subtitles',
    ),
    UiSettingChoice(
      'subtitleSize',
      m.text('label_subtitleSize', 'Subtitle Size'),
      values: [
        m.text('label_small', 'Small'),
        m.text('label_medium', 'Medium'),
        m.text('label_large', 'Large'),
      ],
      index: sizeIndex,
      // The game's default size is 0 [LOCAL S1 and S2 Assets.lua].
      defaultIndex: 0,
      onChanged: (i) => m.setPref('Subtitle Size', _sizes[i]),
      description: m.text('tooltip_subtitleSize', ''),
      disabled: on ? null : 'Turn on Subtitles to change their size.',
      example: (_) => _SubtitleExample(_sizes[sizeIndex]),
    ),
    windowModeRow(WindowModes.shared),
    ...brightnessRows(m),
    menuLookRow(
      m.catalog,
      m.options.menuLook ?? MenuLook.kit,
      (l) => m.options.onMenuLook?.call(l),
      early: m.earlySeasons,
    ),
    ...UiSettingsExtensions.rowsOf('display', MenuOptions(m)),
  ]);
}

UiSettingsTab _gameplay(SettingsHost m) =>
    UiSettingsTab('gameplay', m.text('label_gameplay', 'Gameplay'), [
      _check(
        m,
        'invertY',
        m.text('label_inverty', 'Invert Y Axis'),
        'Invert Joystick',
        false,
        tooltip: 'tooltip_invertY',
      ),
      UiSettingChoice(
        'showDots',
        m.text('label_displayStyle', 'Reticle Hint Dots'),
        values: [
          m.text('label_standard', 'Standard'),
          m.text('label_minimal', 'Minimal'),
        ],
        index: m.pref('Enable Reticle Hint Dots') == false ? 1 : 0,
        // Standard, the dots on [LOCAL S1 and S2 Assets.lua].
        defaultIndex: 0,
        onChanged: (i) => m.setPref('Enable Reticle Hint Dots', i == 0),
        description: m.text('tooltip_displayStyle', ''),
      ),
      UiSettingCheck(
        'verbGaps',
        'Keep Action Selection',
        value: switch (m.pref(keepVerbGapsPref)) {
          final num v => v != 0,
          final bool b => b,
          _ => false,
        },
        defaultValue: false,
        onChanged: (v) => m.setPref(keepVerbGapsPref, v ? 1 : 0),
        description:
            'Some objects show several actions in a column, such as Swan Dive '
            'and Double Twist. The original game loses the selection while '
            'the cursor is in the gap between two of them. With this on, the '
            'selection stays and a click picks the nearer action. Off by '
            'default.',
      ),
      UiSettingCheck(
        'developer',
        'Enable Developer Options',
        value: developerOptionsOn(m.options.renderPrefs),
        onChanged: (v) => m.options.onRenderPref(developerKey, v ? '1' : null),
        description:
            'Adds tools for testing the game: a Developer page in the pause '
            'menu, a Debug tab in each episode\'s More Options and debug keys '
            'while you play, such as F1 for the debug panel and F3 for the '
            'log. Off by default. While it is on, each episode that you start '
            'also records your play in the data folder and keeps about 300 MB '
            'of recent frames for the review.',
      ),
      ...UiSettingsExtensions.rowsOf('gameplay', MenuOptions(m)),
    ]);

/// The game's tooltips and labels of the graphics options that its own
/// Graphics page has, by pref key.
const _graphicsTexts = {
  'Render - HBAO Platform Preset': ('label_hbaoQuality', 'tooltip_hbaoQuality'),
  'Render - DOF Quality': ('label_dofQuality', 'tooltip_dofQuality'),
  'Render - Bokeh Quality': ('label_bokehQuality', 'tooltip_bokehQuality'),
};

/// The player's own graphics options, which the game has no text for.
const _ownDescriptions = {
  'Render - HBAO Work Size':
      'The detail of the soft shadows in corners and creases. Half Size '
      'runs faster. Default uses Half Size on screens that are 1800 pixels '
      'tall or more and Full Size on smaller ones.',
  'Render - Scale':
      'Draws the game\'s picture at a lower resolution and scales it up to '
      'fill the screen. Menus and text stay sharp. Lower values run faster. '
      'The default is full resolution.',
  'Render - Shadow Edges':
      'The edges of the shadows in Season 1. Smooth blends them evenly. '
      'Original uses the original game\'s filter, which leaves a fine comb and '
      'small steps along the edges on large screens. The default is Smooth.',
  'Render - Distant Textures':
      'Floors, leaves and vines in the distance. Detailed keeps their pattern, '
      'where Original turns it into a blur with a visible edge. Close by, both '
      'look the same. Default is Detailed with Vibrant Visuals and Original '
      'without.',
};

UiSettingsTab _graphics(SettingsHost m) {
  final o = m.options;
  // The game's label of its Graphics page is Advanced Display, which reads
  // as a part of Display beside it.
  return UiSettingsTab('graphics', 'Graphics', [
    for (final g in graphicsOptions) ...[
      UiSettingChoice(
        g.key,
        m.text(_graphicsTexts[g.key]?.$1 ?? '', g.label),
        values: [for (final (_, label) in g.choices) label],
        index: switch (g.choices.indexWhere(
          (c) => '${c.$1}' == '${int.tryParse(o.renderPrefs[g.key] ?? '')}',
        )) {
          final i when i >= 0 => i,
          _ => 0,
        },
        defaultIndex: switch (g.choices.indexWhere((c) => c.$1 == null)) {
          final i when i >= 0 => i,
          _ => null,
        },
        onChanged: (i) => o.onRenderPref(g.key, g.choices[i].$1?.toString()),
        description: switch (_graphicsTexts[g.key]) {
          (_, final tooltip) => m.text(tooltip, ''),
          null => _ownDescriptions[g.key] ?? '',
        },
      ),
      // The anti-aliasing rows follow Shadow Edges, the other option of
      // edges.
      if (g.key == 'Render - Shadow Edges') ...[
        UiSettingCheck(
          'antialiasing',
          'Game Anti-Aliasing',
          value: _flag(m, 'FX anti-aliasing', true),
          onChanged: (v) => m.setPref('FX anti-aliasing', v),
          description:
              'Smooths the jagged edges of the game\'s 3D picture, with the '
              'game\'s own anti-aliasing pass. Interface Anti-Aliasing smooths '
              'the menus and the screens in play. On by default.',
        ),
        uiMsaaRow(MenuOptions(m)),
      ],
    ],
    frameRateLimitRow(MenuOptions(m)),
    frameDeliveryRow(MenuOptions(m)),
    ...UiSettingsExtensions.rowsOf('graphics', MenuOptions(m)),
  ]);
}

/// A sample subtitle line over S2's first key art at the glyph scale of [size].
/// The scale of the game's `ui_subtitle_textScale` chore is not traced; the
/// sizes run from the font's own size to one and a half times it.
class _SubtitleExample extends StatelessWidget {
  const _SubtitleExample(this.size);

  final double size;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      // The example box shows the view at its own width over 1920.
      final s = c.maxWidth / uiReferenceWidth;
      return Stack(
        children: [
          Positioned.fill(child: UiImage(MenuLook.kit.ui.still, cover: true)),
          Positioned(
            left: 0,
            right: 0,
            bottom: c.maxHeight * 0.06,
            child: Center(
              child: UiScale(
                px: s,
                child: UiText(
                  'This is how subtitles look at this size.',
                  style: UiTextStyle(
                    font: 'GameplayBodyMedium',
                    shadowHeight: 3,
                    shadowColor: const Color(0xFF000000),
                    glyphScale: 1 + 0.5 * size,
                    background: const Color(0x99000000),
                  ),
                  width: 1500,
                  maxLines: 2,
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// The player's brightness and its calibration, for both seasons: S2's own
/// Adjust Brightness is locked on a PC and S1 has none there.
List<UiSetting> brightnessRows(SettingsHost m) {
  final o = m.options;
  final v = brightnessOf(o.renderPrefs);
  const what =
      'The brightness of the game\'s picture. Menus and text keep their '
      'own brightness. The default is the middle of the slider.';
  Widget example(BuildContext _) =>
      UiBrightness(value: v, child: UiImage(m.stillArt, cover: true));
  return [
    UiSettingSlider(
      'brightness',
      'Brightness',
      value: v,
      step: 0.05,
      text: brightnessValue(v),
      defaultValue: 0.5,
      onChanged: (x) => o.onRenderPref(
        brightnessKey,
        brightnessValue(x) == '100' ? null : brightnessValue(x),
      ),
      description: what,
      example: example,
    ),
    UiSettingButton(
      'brightnessSetup',
      'Brightness Setup',
      action: 'Set Up',
      onPressed: () => m.open(brightnessPage),
      description:
          'Opens a screen that helps you set the brightness. Move the '
          'slider until the logo is barely visible.',
      example: example,
    ),
  ];
}

/// The calibration screen's page of the main menu.
const brightnessPage = 'settings:brightness';

/// The player's options as the settings extensions' rows and pages read and
/// set them.
class MenuOptions implements UiOptions {
  MenuOptions(this._m);

  final SettingsHost _m;

  @override
  Map<String, String> get prefs => _m.options.renderPrefs;

  @override
  void setPref(String key, String? value) =>
      _m.options.onRenderPref(key, value);

  @override
  void open(String page) => _m.open(page);

  @override
  void back() => _m.back();
}

/// The remapping rows of the Controls tab. Reset to Defaults comes first,
/// then each action of the keyboard and mouse with its two inputs, each of
/// the game's pad buttons with the physical button bound to it and, with
/// the developer options on, each developer tool with its two keys. The
/// panel's example is the overview of the focused row's group.
List<UiSetting> bindingRows(SettingsHost m) {
  final o = m.options;
  final b = o.bindings;
  final developer = developerOptionsOn(o.renderPrefs);
  // The panel lights the row of the action that lost an input.
  String? rowOf(String? action, {bool pad = false}) => action == null
      ? null
      : pad
      ? 'pad:$action'
      : b.keys.containsKey(action)
      ? 'key:$action'
      : b.developer.containsKey(action)
      ? 'dev:$action'
      : 'mod:$action';
  UiBindResult answer(UiBindResult r, {bool pad = false}) {
    if (!r.refused) o.onBindings(b);
    return UiBindResult(
      r.note,
      moved: rowOf(r.moved, pad: pad),
      refused: r.refused,
    );
  }

  final own = InputBindings.defaults();
  String named(List<UiInput?> inputs) {
    final set = [for (final i in inputs) ?i];
    return set.isEmpty ? 'nothing' : set.map(uiInputLabel).join(' and ');
  }

  // A reset says what the action has again and lights the row whose input
  // it took back.
  UiBindResult reset(
    String label,
    List<UiInput?> to,
    UiBindResult? last, {
    bool pad = false,
  }) {
    o.onBindings(b);
    return UiBindResult(
      '$label is back to ${named(to)}.',
      moved: rowOf(last?.moved, pad: pad),
    );
  }

  final keys = <UiSettingBinding>[];
  final pads = <UiSettingBinding>[], fights = <UiSettingBinding>[];
  final fighting = PlayerMods.all().any((m) => m.id == fightMod && m.on);
  Widget overview(List<UiSettingBinding> rows, String id) =>
      UiBindingsOverview(rows, focus: id);
  for (final a in keyActions) {
    keys.add(
      UiSettingBinding(
        'key:${a.id}',
        a.label,
        slots: b.keys[a.id]!,
        onBind: (slot, input) =>
            answer(b.bindKey(a.id, slot, input, developerShown: developer)),
        defaults: own.keys[a.id],
        onReset: () {
          final to = own.keys[a.id]!;
          UiBindResult? last;
          for (var i = 0; i < to.length; i++) {
            if (b.keys[a.id]![i] != to[i]) {
              last = b.bindKey(a.id, i, to[i], developerShown: developer);
            }
          }
          return reset(a.label, to, last);
        },
        description: '${a.description}\nDefault: ${named(own.keys[a.id]!)}.',
        example: (_) => overview(keys, 'key:${a.id}'),
      ),
    );
  }
  for (final a in padActions) {
    pads.add(
      UiSettingBinding(
        'pad:${a.id}',
        a.label,
        slots: [UiInput.pad(b.pad[a.game.code])],
        pad: true,
        onBind: (_, input) => answer(b.bindPad(a.id, input), pad: true),
        defaults: [UiInput.pad(own.pad[a.game.code])],
        onReset: () {
          final to = UiInput.pad(own.pad[a.game.code]);
          return reset(a.label, [to], b.bindPad(a.id, to), pad: true);
        },
        description:
            '${a.description}'
            '${fighting && fightPad[a.id] != null ? ' ${fightPad[a.id]}' : ''}'
            '\nDefault: '
            '${uiInputLabel(UiInput.pad(own.pad[a.game.code]))}.',
        example: (_) => overview(pads, 'pad:${a.id}'),
      ),
    );
  }
  for (final a in fighting ? fightActions : const <GameAction>[]) {
    UiBindResult bind(int slot, UiInput? input) {
      final r = b.bindFight(a.id, slot, input);
      if (!r.refused) o.onBindings(b);
      return UiBindResult(
        r.note,
        moved: r.moved == null ? null : 'fight:${r.moved}',
        refused: r.refused,
      );
    }

    fights.add(
      UiSettingBinding(
        'fight:${a.id}',
        a.label,
        slots: b.fight.keys[a.id]!,
        onBind: bind,
        defaults: own.fight.keys[a.id],
        onReset: () {
          final to = own.fight.keys[a.id]!;
          UiBindResult? last;
          for (var i = 0; i < to.length; i++) {
            if (b.fight.keys[a.id]![i] != to[i]) last = bind(i, to[i]);
          }
          return UiBindResult(
            '${a.label} is back to ${named(to)}.',
            moved: last?.moved,
          );
        },
        description:
            '${a.description} It counts only while a free fight runs.\n'
            'Default: ${named(own.fight.keys[a.id]!)}.',
        example: (_) => overview(fights, 'fight:${a.id}'),
      ),
    );
  }
  final tools = <UiSettingBinding>[];
  for (final a in developer ? developerActions : const <GameAction>[]) {
    tools.add(
      UiSettingBinding(
        'dev:${a.id}',
        a.label,
        slots: b.developer[a.id]!,
        keysOnly: true,
        onBind: (slot, input) => answer(b.bindKey(a.id, slot, input)),
        defaults: [a.game, null],
        onReset: () => reset(a.label, [a.game, null], b.resetDeveloper(a.id)),
        description: '${a.description}\nDefault: ${uiInputLabel(a.game)}.',
        example: (_) => overview(tools, 'dev:${a.id}'),
      ),
    );
  }
  final modKeys = <UiSettingBinding>[], modPads = <UiSettingBinding>[];
  for (final a in ModActions.all) {
    final inputs = b.modInputs(a);
    // A key that the mod asks for and another action has is no change of
    // the player's.
    final own = b.mods.containsKey(a.name) ? [a.key, null, a.button] : inputs;
    for (final (rows, pad) in [(modKeys, false), (modPads, true)]) {
      final id = 'mod:${a.name}${pad ? ':pad' : ''}';
      rows.add(
        UiSettingBinding(
          id,
          a.label,
          slots: pad ? [inputs[2]] : inputs.sublist(0, 2),
          pad: pad,
          keysOnly: !pad,
          onBind: (slot, input) => answer(b.bindMod(a, pad ? 2 : slot, input)),
          defaults: pad ? [own[2]] : own.sublist(0, 2),
          onReset: () {
            b.resetMod(a);
            return reset(a.label, b.modInputs(a), null);
          },
          description:
              'An action of the mod ${a.modLabel}. The game does not get '
              'its inputs.\nDefault: ${named([pad ? a.button : a.key])}.',
          example: (_) => overview(rows, id),
        ),
      );
    }
  }
  return [
    UiSettingButton(
      'resetBindings',
      'Key Bindings',
      action: 'Reset to Defaults',
      onPressed: () => o.onBindings(InputBindings.defaults()),
      description:
          'Puts every key, mouse button and controller button back to the '
          'game\'s original controls.',
      example: (_) => overview(keys, ''),
    ),
    const UiSettingHeading('keysHeading', 'Keyboard and Mouse'),
    ...keys,
    if (fights.isNotEmpty) ...[
      const UiSettingHeading('fightHeading', 'Free Combat'),
      ...fights,
    ],
    const UiSettingHeading('padHeading', 'Controller'),
    ...pads,
    if (modKeys.isNotEmpty) ...[
      const UiSettingHeading('modKeysHeading', 'Mods, Keyboard'),
      ...modKeys,
      const UiSettingHeading('modPadHeading', 'Mods, Controller'),
      ...modPads,
    ],
    if (developer) ...[
      const UiSettingHeading('developerHeading', 'Developer'),
      ...tools,
      const UiSettingInfo(
        'speedKeys',
        'Speed',
        value: '1 to 8',
        description:
            'The number keys 1 to 8 set the game\'s speed from 1× to 8× '
            'while the F1 panel is open. These keys cannot be changed.',
      ),
    ],
  ];
}
