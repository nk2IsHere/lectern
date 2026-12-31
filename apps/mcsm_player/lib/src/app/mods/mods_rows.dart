// The rows of the player's mods in Settings, the tab Mods with a row for
// each mod and the page of one mod with its options and its actions. The
// main menu and the pause menu in play show the same rows. In play only the
// options change.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:mcsm_game/mcsm_game.dart' show playerBuildVersion;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'program_state.dart';
import 'programs/mod_programs.dart';
import 'scripts/player_scripts.dart' show PlayerScripts;
import 'scripts/script_screens.dart' show ScriptScreens;

/// The data and the steps of the mods' rows. The steps that change the mods
/// themselves do nothing by default, as in play.
abstract class ModsView {
  /// The reason that only the options change, or null in the main menu.
  String? get fixed;

  /// The reason that no mod can be added now, or null.
  String? get busy => null;

  /// True when the converted game has a season or an episode of [m].
  bool fits(PlayerMod m);

  /// The errors of [m] in this session, or in the last one outside a
  /// session.
  ModErrors? errorsOf(PlayerMod m);

  /// The count of the textures of [m] done and of all while they are
  /// prepared, both 0 while they wait. Null when nothing is to do.
  ({int done, int all})? texturesOf(PlayerMod m) => null;

  /// The reason that the textures of [m] could not be prepared, or null.
  String? textureFailure(PlayerMod m) => null;

  /// The images of [m] that replace no texture, each with its reason.
  Map<String, String> leftOut(PlayerMod m) => const {};

  /// The state of the program of [m], which has one.
  ProgramState programOf(PlayerMod m) => (
    stage: m.isConfirmed ? ProgramStage.ready : ProgramStage.waits,
    reason: '',
  );

  /// Whether [m] draws a look that has no setting of its own.
  bool looksAlone(PlayerMod m) =>
      ModPrograms.running[m.id]?.hasLookAlone ?? false;

  /// Whether the player may mark a folder as own work, with Developer Options.
  bool get developer => false;

  /// Marks the folder of [m] as the player's own work, or takes the mark away.
  void setOwn(PlayerMod m, bool on) {}

  /// The session of the errors, in words.
  String get session => 'the last session';

  /// Opens the page of [m].
  void open(PlayerMod m);

  void setOption(PlayerMod m, ModOption o, Object value);

  void setOn(PlayerMod m, bool on) {}
  void addZip() {}
  void addFolder() {}
  void help() {}
  void move(PlayerMod m, int by) {}
  void openModFolder(PlayerMod m) {}

  void remove(PlayerMod m) {}

  /// The id of the mod whose error was copied last.
  String? copied;

  /// Copies the error of [m] with the versions that its author asks for.
  void copyError(PlayerMod m) {
    final version = m.version.isEmpty ? '' : ' ${m.version}';
    unawaited(
      Clipboard.setData(
        ClipboardData(
          text:
              '${m.name}$version (${m.id})\nLectern $playerBuildVersion, '
              '${Platform.operatingSystem}\n${modError(this, m) ?? ''}\n',
        ),
      ),
    );
    copied = m.id;
    changed();
  }

  /// Called when the rows changed.
  void changed();
}

/// The id of the tab Mods and the page of the mod [id] in the menu.
const modsTabId = 'mods';
String modPageOf(String id) => 'settings:mod:$id';

/// The mod of the page [page], or null for another page or a mod that is
/// gone.
PlayerMod? modOfPage(String page) {
  const start = 'settings:mod:';
  if (!page.startsWith(start)) return null;
  final id = page.substring(start.length);
  return PlayerMods.all().where((m) => m.id == id).firstOrNull;
}

/// The row of the mod [id] in the tab Mods.
String modRowId(String id) => 'mod:$id';

/// The title of [m], with the characters of the game's markup plain and at
/// most 40 characters long.
String modName(PlayerMod m) => _short(m.name, 40);

String _short(String text, int most) {
  final t = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  final cut = t.length <= most
      ? t
      : '${String.fromCharCodes(t.runes.take(most - 1)).trimRight()}…';
  return plainMarkup(cut);
}

/// The parts of Lectern that the player script of [m] uses, in words.
String modParts(PlayerMod m) {
  final p = m.player;
  final head = p.take(p.length - 1).join(', ');
  return "Lectern's ${head.isEmpty ? '' : '$head and '}${p.last}";
}

/// The seasons and episodes that [m] is for, in words.
String modSeasons(PlayerMod m) {
  final Declarations d;
  try {
    d = gameDeclarations();
  } on Object {
    return m.dependencies.join(', ');
  }
  String name(String id) {
    for (final s in d.seasons) {
      if (s.id == id) return s.label;
    }
    for (final s in d.slices) {
      if (s.name != id) continue;
      final season = d.seasons
          .where((x) => x.id == s.season)
          .firstOrNull
          ?.label;
      final n = d.episodeNumber(s);
      return n == null ? s.label ?? id : '${season ?? s.season} Episode $n';
    }
    return plainMarkup(id);
  }

  final names = [for (final id in m.dependencies) name(id)];
  return names.length < 2
      ? names.join()
      : '${names.take(names.length - 1).join(', ')} and ${names.last}';
}

/// The state of a mod with its word for the row, which is empty while the
/// switch is enough, and the text of the panel's warning.
typedef ModState = ({String state, String status, String? warning});

ModState modState(ModsView v, PlayerMod m) {
  if (m.needsNewer) {
    return (
      state: 'Needs a newer Lectern',
      status: 'Needs a newer Lectern',
      warning:
          'This mod was made for a newer version of Lectern. Update Lectern '
          'in Settings, Game.',
    );
  }
  if (m.problem case final p?) {
    return (state: 'Stopped', status: 'Stopped', warning: _short(p, 400));
  }
  if (!v.fits(m)) {
    return (
      state: 'Not for the installed seasons',
      status: 'Not for your seasons',
      warning:
          'This mod is for ${modSeasons(m)}. Add the game in Settings, Game '
          'to use it.',
    );
  }
  if (m.program != null) {
    if (_program(v.programOf(m)) case final s?) return s;
  }
  if (!m.on) return (state: 'Off', status: '', warning: null);
  final e = v.errorsOf(m);
  if (e == null) return _textures(v, m);
  final first = _short(e.text, 400);
  if (e.stopped) {
    return (
      state: 'Stopped',
      status: 'Stopped',
      warning: 'The mod stopped in ${v.session}. $first',
    );
  }
  return (
    state: 'On',
    status: 'Errors',
    warning: 'Errors in ${v.session}. The first one is $first',
  );
}

/// The state of a mod by its program, or null when nothing keeps that from
/// running.
ModState? _program(ProgramState p) => switch (p.stage) {
  ProgramStage.ready => null,
  ProgramStage.waits => (
    state: 'Off until you confirm it',
    status: 'Confirm',
    warning:
        'This mod is a program and stays off until you confirm it. Turn it on '
        'to read what that means.',
  ),
  ProgramStage.changed => (
    state: 'Off until you confirm it again',
    status: 'Confirm again',
    warning:
        'The file of this mod has changed since you confirmed it, so it stays '
        'off. Turn it on to confirm it again.',
  ),
  ProgramStage.otherVersion => (
    state: 'Made for another version of Lectern',
    status: 'Other version',
    warning:
        '${p.reason} The author of the mod has to build it again for this '
        'version.',
  ),
  ProgramStage.compiles => (
    state: 'Compiling',
    status: 'Compiling',
    warning: 'Lectern is compiling this mod for your computer.',
  ),
  ProgramStage.broken => (
    state: 'Does not compile',
    status: 'Does not compile',
    warning:
        'The file of this mod is damaged or was made by another version. Ask '
        'its author for a new one, with the text of Copy Error on the page of '
        'this mod. The compiler says: ${_short(p.reason, 300)}',
  ),
  ProgramStage.held => (
    state: 'Not started',
    status: 'Not started',
    warning:
        'Lectern closed unexpectedly while mods were on. It starts no program '
        'until you answer its question about that. Turn this mod off and on to '
        'get the question again.',
  ),
  ProgramStage.stopped => (
    state: 'Stopped',
    status: 'Stopped',
    warning:
        'The program of this mod stopped. '
        '${_short(withoutStack(p.reason), 400)}',
  ),
};

/// The state of a mod without errors, by its textures.
ModState _textures(ModsView v, PlayerMod m) {
  if (v.texturesOf(m) case (:final done, :final all)) {
    return (
      state: 'Preparing',
      status: all == 0 ? 'Preparing' : 'Preparing ${done * 100 ~/ all}%',
      warning:
          'Lectern is preparing the textures of this mod'
          '${all == 0 ? '' : ', $done of $all done'}. The game shows them '
          'once all are done. This stops while you play and goes on in the '
          'main menu.',
    );
  }
  if (v.textureFailure(m) case final f?) {
    return (
      state: 'On, without its textures',
      status: 'No textures',
      warning: 'Lectern could not prepare the textures. ${_short(f, 400)}',
    );
  }
  final left = v.leftOut(m);
  if (left.isEmpty) return _covered(m);
  final MapEntry(:key, :value) = left.entries.first;
  return (
    state: 'On',
    status: '',
    warning:
        '${left.length == 1 ? 'One picture is' : '${left.length} pictures are'}'
        ' left out. ${_short('$key: $value', 400)}',
  );
}

/// The state of a mod without errors, by the screens that it shares with
/// another mod.
ModState _covered(PlayerMod m) {
  final by = PlayerScripts.shared?.screens.coveredBy(m.id, ScriptScreens.order);
  if (by == null) return (state: 'On', status: '', warning: null);
  final (other, what) = by;
  final name = PlayerMods.all().firstWhere((o) => o.id == other);
  return (
    state: 'On',
    status: '',
    warning:
        '${modName(name)} is higher in the order and draws '
        '${_screenNames[what] ?? what} in its place.',
  );
}

/// The screens of `Player.Replace` in words.
const _screenNames = {
  'subtitle': 'the subtitles',
  'dialog': 'the choices',
  'notification': 'the notifications',
  'hud': 'the health bar',
  'prompt': 'the prompts',
  'reticle': 'the cursor',
  'popup': 'the popups',
  'death': 'the death screen',
  'inventory': 'the inventory',
  'crafting': 'the crafting pages',
  'menu': 'the pause menu',
};

String _about(ModsView v, PlayerMod m) => [
  [
    if (m.author.isNotEmpty) 'By ${_short(m.author, 60)}.',
    if (m.version.isNotEmpty) 'Version ${_short(m.version, 20)}.',
  ].join(' '),
  if (m.description.isNotEmpty) plainMarkup(m.description),
  if (v.looksAlone(m)) 'Changes the look of the whole game while it is on.',
  [
    if (m.dependencies.isNotEmpty) 'For ${modSeasons(m)}.',
    if (m.player.isNotEmpty) 'Uses ${modParts(m)}.',
    'State: ${modState(v, m).state}.',
  ].join('\n'),
].where((t) => t.isNotEmpty).join('\n\n');

/// The tab Mods, with Add a Mod, Get Help and a row for each mod, those of the
/// player in the player's order and then those that come with Lectern.
UiSettingsTab modsTab(ModsView v) {
  final off = PlayerMods.root == null;
  final mods = [..._yours()];
  final ours = [
    for (final m in PlayerMods.all())
      if (m.shipped) m,
  ];
  final fixed = v.fixed;
  return UiSettingsTab(modsTabId, 'Mods', [
    UiSettingButton(
      'addMod',
      'Add a Mod',
      action: 'Choose Zip',
      onPressed: v.addZip,
      actions: [
        if (fixed == null && !off && v.busy == null)
          UiRowAction('Choose Folder', v.addFolder),
      ],
      description:
          'Adds a mod from a zip file or from a folder. Lectern checks its '
          'files first and asks you before it adds the mod.',
      disabled:
          fixed ??
          (off
              ? 'Mods are off in this run of Lectern. Start it without '
                    '--mods=off to use them.'
              : v.busy),
    ),
    UiSettingButton(
      'modHelp',
      'Get Help',
      action: 'Open',
      onPressed: v.help,
      description:
          'Opens the guide to mods in your browser. It shows how to make a '
          'mod.',
      disabled: fixed,
    ),
    UiSettingHeading('yourMods', mods.isEmpty ? 'No mods yet' : 'Your Mods'),
    for (final m in mods) _modRow(v, m),
    if (ours.isNotEmpty) ...[
      const UiSettingHeading('ourMods', 'Comes with Lectern'),
      for (final m in ours) _modRow(v, m),
    ],
  ]);
}

/// The mods that the player added.
Iterable<PlayerMod> _yours() => PlayerMods.all().where((m) => !m.shipped);

UiSetting _modRow(ModsView v, PlayerMod m) {
  final s = modState(v, m);
  return UiSettingCheck(
    modRowId(m.id),
    modName(m),
    value: m.runs,
    onChanged: (on) => v.setOn(m, on),
    onOpen: () => v.open(m),
    switchable:
        v.fixed == null && m.problem == null && (m.program?.fits ?? true),
    status: s.status,
    kind: m.shipped ? '' : (m.program != null ? 'Program' : 'Script'),
    warning: [?s.warning, ?v.fixed].join('\n\n').nullIfEmpty,
    description: _about(v, m),
  );
}

extension on String {
  String? get nullIfEmpty => isEmpty ? null : this;
}

/// The page of [m] with its options, their Reset to Defaults and its
/// actions. The changes of the options count in [changes], those of the
/// visit to Settings.
UiSettingsPage modPage(
  ModsView v,
  PlayerMod m, {
  required UiSettingsChanges changes,
  required List<String> path,
  required void Function() onBack,
}) {
  final options = changes.track(
    UiSettingsTab(modRowId(m.id), modName(m), [
      for (final o in m.declared) _optionRow(v, m, o),
    ]),
  );
  return UiSettingsPage(
    path: [...path, 'Mods'],
    tabs: [
      UiSettingsTab(options.id, options.label, [
        if (m.declared.isNotEmpty) ...[
          const UiSettingHeading('options', 'Options'),
          ...options.rows,
        ],
        const UiSettingHeading('mod', 'Mod'),
        ..._actions(v, m),
      ]),
    ],
    tab: 0,
    onTab: (_) {},
    onBack: onBack,
  );
}

/// [text] for the panel of a row on the page of [m]. A mod of the player with a
/// program has the first sentence of its warning under each.
String _noted(PlayerMod m, String text) => [
  if (text.isNotEmpty) text,
  if (m.program != null && !m.shipped) '$programTitle. $programCan',
].join('\n\n');

UiSetting _optionRow(ModsView v, PlayerMod m, ModOption o) {
  final id = 'option:${o.id}', label = _short(o.label, 40);
  final description = _noted(m, plainMarkup(o.description));
  final value = m.options[o.id] ?? o.defaultValue;
  void set(Object x) => v.setOption(m, o, x);
  switch (o.kind) {
    case ModOptionKind.toggle:
      return UiSettingCheck(
        id,
        label,
        value: value == true,
        defaultValue: o.defaultValue == true,
        onChanged: set,
        description: description,
      );
    case ModOptionKind.choice:
      return UiSettingChoice(
        id,
        label,
        values: [for (final x in o.values) _short(x, 40)],
        index: o.values.indexOf('$value'),
        defaultIndex: o.values.indexOf('${o.defaultValue}'),
        onChanged: (i) => set(o.values[i]),
        description: description,
      );
    case ModOptionKind.slider:
      final range = o.max - o.min;
      double share(Object? x) =>
          x is num && range > 0 ? (x.toDouble() - o.min) / range : 0;
      return UiSettingSlider(
        id,
        label,
        value: share(value),
        defaultValue: share(o.defaultValue),
        step: range > 0 && o.step > 0 ? o.step / range : 0.05,
        text: _number(value),
        onChanged: (x) => set(o.accept(o.min + x * range) ?? o.defaultValue),
        description: description,
      );
  }
}

/// [value] with at most two decimals, 3 for 3.0.
String _number(Object value) => value is! num
    ? '$value'
    : value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

List<UiSetting> _actions(ModsView v, PlayerMod m) {
  final ids = [for (final x in _yours()) x.id];
  final at = ids.indexOf(m.id), fixed = v.fixed;
  final place = _noted(
    m,
    [
      'When two mods change the same thing, the mod nearer to the top of the '
          'list wins.',
      if (!m.shipped) 'This mod is number ${at + 1} of ${ids.length}.',
    ].join(' '),
  );
  final under = m.shipped ? 'Your own mods always come first.' : null;
  return [
    if (v.developer && m.program != null && !m.shipped)
      UiSettingCheck(
        'ownWork',
        'My Own Work',
        value: ModTrust.isOwn(m.dir),
        onChanged: (on) => v.setOwn(m, on),
        description: _noted(
          m,
          'Lectern starts this mod again after each change of its program and '
          'does not ask you. Use it for the folder of a mod that you write '
          'yourself. It needs Developer Options.',
        ),
        disabled:
            fixed ??
            (m.isConfirmed ? null : 'Turn on and confirm the mod first.'),
      ),
    UiSettingButton(
      'moveUp',
      'Move Up',
      action: 'Move',
      onPressed: () => v.move(m, -1),
      description: place,
      disabled: fixed ?? under ?? (at <= 0 ? 'This mod is at the top.' : null),
    ),
    UiSettingButton(
      'moveDown',
      'Move Down',
      action: 'Move',
      onPressed: () => v.move(m, 1),
      description: place,
      disabled:
          fixed ??
          under ??
          (at >= ids.length - 1 ? 'This mod is at the bottom.' : null),
    ),
    UiSettingButton(
      'openFolder',
      'Open Folder',
      action: 'Open',
      onPressed: () => v.openModFolder(m),
      description: _noted(m, 'Shows the files of this mod.'),
      disabled: fixed,
    ),
    UiSettingButton(
      'copyError',
      'Copy Error',
      action: v.copied == m.id ? 'Copied' : 'Copy',
      onPressed: () => v.copyError(m),
      description: _noted(
        m,
        'Copies the error of this mod with the versions of the mod and of '
        'Lectern. Send it to the author of the mod.',
      ),
      disabled: modError(v, m) == null ? 'No errors so far.' : null,
    ),
    UiSettingButton(
      'removeMod',
      'Remove',
      action: 'Remove',
      onPressed: () => v.remove(m),
      description: _noted(
        m,
        'Deletes this mod and its options. Lectern asks first.',
      ),
      disabled:
          fixed ??
          (m.shipped
              ? 'This mod comes with Lectern. You can turn it off.'
              : null),
    ),
  ];
}

/// The line of a save made with the mods of [titles]. It has two titles at
/// most, as the panel has room for two lines under the save's picture.
String playedWith(List<String> titles) {
  final more = titles.length - 2;
  return plainMarkup(
    'Played with: ${titles.take(2).join(', ')}${more > 0 ? ' and $more more' : ''}',
  );
}

/// The error of [m] that Copy Error copies, or null.
String? modError(ModsView v, PlayerMod m) =>
    m.problem ??
    (m.program == null ? null : _programError(v.programOf(m))) ??
    switch (v.errorsOf(m)?.text) {
      final t? when t.isNotEmpty => t,
      _ => null,
    };

String? _programError(ProgramState p) =>
    p.reason.isEmpty || p.stage == ProgramStage.otherVersion ? null : p.reason;
