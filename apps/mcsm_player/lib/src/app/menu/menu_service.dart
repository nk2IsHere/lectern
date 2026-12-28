// What the main menu shows of a season, read by the game's own Lua in a
// session that is thrown away. It reads the menus' texts by Menu_Text over
// the season's ui_menu.dlog, the store's saves by SaveLoad_GetSaves and each
// save's metadata, and the prefs the settings show. Writes of prefs go
// through such a session and the store's own save of prefs.prop.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show gameDeclarations;
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart' show UiMenuTexts, UiSceneMirror;
import 'package:prismarine_ui/prismarine_ui.dart' show UiModel;
import '../../mods.dart';

/// One game save of a season's store.
final class MenuSave {
  const MenuSave({
    required this.bundle,
    required this.episode,
    required this.date,
    required this.project,
    required this.serial,
    this.slot = 'saveslot1.bundle',
    this.mods = const [],
  });

  final String bundle;

  /// The save slot of the playthrough it belongs to, such as
  /// `saveslot2.bundle` (Saved Game Bundle).
  final String slot;

  /// The episode's number in its season (Saved Game Episode).
  final int episode;
  final String date;

  /// The episode's set, such as `Minecraft201` (Saved Game Project).
  final String project;
  final int serial;

  /// The titles of the player's mods that ran as the game made it.
  final List<String> mods;
}

/// One choice of a playthrough as the game's Stats page shows it: its
/// episode, the choice and the option the playthrough's event log holds,
/// the share of players who took it and its picture.
final class MenuChoice {
  const MenuChoice({
    required this.slot,
    required this.episode,
    required this.choice,
    required this.option,
    required this.percent,
    required this.image,
  });

  final String slot;
  final int episode;
  final String choice, option, image;
  final double percent;
}

/// A season as the menu shows it.
final class MenuSeasonData {
  const MenuSeasonData({
    required this.texts,
    required this.saves,
    required this.prefs,
    this.diagrams,
    this.choices = const [],
    this.hasChoiceData = false,
    this.finished = const {},
    this.jesse = const {},
  });

  /// The menus' texts by dialog node name. A node the season lacks is not
  /// there.
  final Map<String, String> texts;

  /// The store's saves, oldest first.
  final List<MenuSave> saves;

  /// The prefs of [prefKeys] the store holds, a bool or a double each.
  final Map<String, Object> prefs;

  /// The controls diagrams of the season's ui_diagram scene as a delta of a
  /// UI model, the screen `diagram:kbm` (keyboard and mouse) and
  /// `diagram:pad` (a controller), each agent an item of the scene mirror's
  /// keys. Null when the season has no diagram.
  final Uint8List? diagrams;

  /// The choices of each playthrough, in the order of the season's choice
  /// data. Empty without it.
  final List<MenuChoice> choices;

  /// The store holds the choice data (`choice.prop`) that the game's Stats
  /// page reads. The game downloads it from its server and locks its Stats
  /// without it, as the installs hold none [SRC Menu_Extras.lua,
  /// Menu_Stats.lua of both seasons].
  final bool hasChoiceData;

  /// The episodes each playthrough finished by save slot, the numbers that
  /// its event log's "End Episode" events hold.
  final Map<String, Set<int>> finished;

  /// The Jesse of each playthrough by save slot, its slot's Player Choice
  /// (`PlayerChoice_Get`, [JesseChoice]).
  final Map<String, int> jesse;

  static const empty = MenuSeasonData(texts: {}, saves: [], prefs: {});

  /// The season without the save [bundle], or without the playthrough
  /// [slot] when [bundle] is null.
  MenuSeasonData without(String slot, {String? bundle}) => MenuSeasonData(
    texts: texts,
    saves: [
      for (final s in saves)
        if (bundle == null ? s.slot != slot : s.bundle != bundle) s,
    ],
    prefs: prefs,
    diagrams: diagrams,
    choices: [
      for (final c in choices)
        if (bundle != null || c.slot != slot) c,
    ],
    hasChoiceData: hasChoiceData,
    finished: {
      for (final e in finished.entries)
        if (bundle != null || e.key != slot) e.key: e.value,
    },
    jesse: {
      for (final e in jesse.entries)
        if (bundle != null || e.key != slot) e.key: e.value,
    },
  );
}

/// The prefs the settings show, as both seasons' Options menus name them
/// [SRC Menu_Options.lua of both seasons] and the player's own reticle
/// option.
const prefKeys = [
  'Volume Master',
  'Volume Music',
  'Volume Voice',
  'Volume Sound',
  'Volume Ambient',
  'Enable Subtitles',
  'Subtitle Size',
  'Invert Joystick',
  'Enable Reticle Hint Dots',
  'Brightness',
  'FX anti-aliasing',
  keepVerbGapsPref,
];

/// Reads [nodes] of the menus' texts, the saves and the prefs of the
/// season whose episode or menu's files [slice] is, with [store] read-only.
/// A save of an episode set in [otherSeasons] is left out. A store made
/// from the one that both seasons shared holds the other season's saves.
/// The texts of the UI mod [mod] of the season stand in for a slice without
/// mods on top, such as the menu's files. Runs on a worker isolate.
Future<MenuSeasonData> readMenuSeason(
  String slice,
  String? store,
  List<String> nodes, {
  Set<String> otherSeasons = const {},
  String? mod,
}) => Isolate.run(() {
  final g = _session(slice, store);
  try {
    return _read(g, slice, store, nodes, otherSeasons, mod);
  } finally {
    // The diagrams' ticks open the Enlighten solvers of the menu's scenes.
    g.dispose();
  }
});

/// Sets [prefs], a bool or a number by key, in [store]'s prefs of the
/// season whose episode [slice] is, as the season's Options menu sets them
/// with PropertySet on the prefs and the store's save of prefs.prop. A key
/// the prefs lack, such as the player's own reticle option, is created with
/// the value's type. Runs on a worker isolate.
Future<void> writeMenuPrefs(
  String slice,
  String store,
  Map<String, Object> prefs,
) => Isolate.run(() {
  // The session reads the store without writing, since its boot scripts
  // save the prefs with the store's index. Only prefs.prop is written,
  // after the changes.
  final g = _session(slice, store, system: false);
  for (final MapEntry(:key, :value) in prefs.entries) {
    final type = switch (value) {
      bool() => 'bool',
      int() => 'int',
      _ => 'float',
    };
    g.lua.sm.doString('''
      local p, k = GetPreferences(), ${_lua(key)}
      if PropertyExists(p, k) then
        PropertySet(p, k, $value)
      else
        PropertyCreate(p, k, "$type", $value)
      end
    ''');
  }
  UserStore(store).save(g, 'prefs.prop', index: false);
});

/// Deletes the save bundle [save] of the save slot [slot] from [store], or
/// the whole slot with its saves and event log when [save] is null, by the
/// season's own SaveLoad_Delete and SaveLoad_DeleteSlot [SRC SaveLoad.lua,
/// Menu_Saves.lua of both seasons]. The files of the resources they delete
/// go. The bundles they save are written. Runs on a worker isolate.
Future<void> deleteMenuSaves(
  String slice,
  String store, {
  required String slot,
  String? save,
}) => Isolate.run(() {
  final held = _HeldStore(store);
  final g = _session(slice, store, user: held);
  Set<String> names() => {
    ...g.resources.bundles.keys,
    ...g.resources.createdResources,
    ...g.resources.resourceLocations.keys,
  };
  final before = names();
  held.saved.clear();
  final call = save == null
      ? 'SaveLoad_DeleteSlot(${_lua(slot)})'
      : 'SaveLoad_Delete(${_lua(save)}, ${_lua(slot)})';
  // SaveLoad_DeleteSlot and EventLog_Delete yield between their deletes,
  // which only a thread may do.
  g.lua.sm.doString('''
    pcall(require, "SaveLoad.lua")
    pcall(require, "EventLog.lua")
    mcsmMenuDeleted = false
    ThreadStart(function() $call; mcsmMenuDeleted = true end)
  ''');
  for (var i = 0; i < 300; i++) {
    final r = g.lua.sm.doString('return tostring(mcsmMenuDeleted)');
    if (r.firstOrNull == 'true') break;
    g.tick(1 / 30);
  }
  final r = g.lua.sm.doString('return tostring(mcsmMenuDeleted)');
  if (r.firstOrNull != 'true') {
    throw StateError('menu: the deletion of $call did not end');
  }
  final gone = before.difference(names());
  final out = UserStore(store);
  for (final name in held.saved) {
    if (before.contains(name) && g.resources.bundles.containsKey(name)) {
      out.save(g, name, index: false);
    }
  }
  out.remove(gone);
  if (save == null) forgetKept(store, slot);
});

/// A store that reads [dir] and notes the resources the game saves in place
/// of writing them.
final class _HeldStore extends UserStore {
  _HeldStore(super.dir) : super(writable: false);

  final saved = <String>{};

  @override
  bool save(GameSession s, String name, {bool index = true}) {
    saved.add(name.toLowerCase());
    return false;
  }
}

GameSession _session(
  String slice,
  String? store, {
  bool system = true,
  UserStore? user,
}) {
  registerBuildMods();
  final g = GameSession(
    slice,
    timeSeed: fixedTimeSeed,
    store: user ?? (store == null ? null : UserStore(store, writable: false)),
  );
  // The engine's scripts, and for reading the system file as the menu's
  // script state has it (Callback, the SaveLoad and Menu modules' needs).
  g.initEngine();
  if (system) g.lua.sm.doString('pcall(ttDoSystemFile, "_system.lua")');
  return g;
}

String _lua(String s) =>
    '"${s.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

/// A Lua string as the VM gives it, its bytes as code units, decoded as the
/// game's UTF-8 texts.
String _utf8(String s) {
  if (s.codeUnits.every((c) => c < 0x80)) return s;
  return utf8.decode(latin1.encode(s), allowMalformed: true);
}

MenuSeasonData _read(
  GameSession g,
  String slice,
  String? store,
  List<String> nodes,
  Set<String> otherSeasons,
  String? mod,
) {
  final slots = store == null ? const <String>[] : storeSlots(store);
  final menu = g.season.menuTextScript;
  final texts = <String, String>{};
  // One line a value, with tab-separated fields and newlines escaped.
  final r = g.lua.sm.doString('''
    pcall(require, "$menu")
    pcall(require, "SaveLoad.lua")
    local out = {}
    local function esc(v) return (string.gsub(tostring(v), "\\n", "\\\\n")) end
    for _, node in ipairs({${nodes.map(_lua).join(', ')}}) do
      local ok, text = pcall(Menu_Text, node)
      if ok and text and text ~= node and text ~= "NIL VALUE" then
        table.insert(out, "t\\t" .. node .. "\\t" .. esc(text))
      end
    end
    for _, slot in ipairs({${slots.map(_lua).join(', ')}}) do
      local ok, saves = pcall(SaveLoad_GetSaves, slot, nil, true)
      if ok and saves then
        for _, name in ipairs(saves) do
          local m = BundleGetResource(name, "metadata_save.prop")
          if m then
            table.insert(out, "s\\t" .. name .. "\\t" ..
              tostring(PropertyGet(m, "Saved Game Episode") or 0) .. "\\t" ..
              esc(PropertyGet(m, "Saved Game Date") or "") .. "\\t" ..
              tostring(PropertyGet(m, "Saved Game Project") or "") .. "\\t" ..
              tostring(PropertyGet(m, "Saved Game Serial") or 0) .. "\\t" ..
              slot)
          end
        end
      end
    end
    -- The episodes each slot finished, as Episode Select reads them.
    pcall(require, "EventLog.lua")
    for _, slot in ipairs({${slots.map(_lua).join(', ')}}) do
      pcall(function()
        local ended = QueryEventLog(EventLog_GetLogName(slot), {{tag = "End Episode"}})
        for _, v in ipairs(ended or {}) do
          table.insert(out, "f\\t" .. slot .. "\\t" .. tostring(v.data))
        end
      end)
    end
    -- The Jesse of each slot, as PlayerChoice_Get reads it.
    for _, slot in ipairs({${slots.map(_lua).join(', ')}}) do
      local ok, choice = pcall(SaveLoad_GetSlotValue, "Player Choice", slot)
      if ok and choice then
        table.insert(out, "j\\t" .. slot .. "\\t" .. tostring(choice))
      end
    end
    -- The Stats page's choices of each slot: ChoiceStats over the slot's
    -- event log, the first option the log's nodes satisfy.
    pcall(require, "ChoiceStats.lua")
    pcall(require, "EventLog.lua")
    if ResourceExists("choice.prop") then
      table.insert(out, "d\\t1")
      for _, slot in ipairs({${slots.map(_lua).join(', ')}}) do
        pcall(function()
          ChoiceStats_Init(EventLog_GetLogName(slot))
          local choices = PropertyGet("choice.prop", "Choices")
          local i = 0
          while PropertyExists(choices, i) do
            local choice = PropertyGet(choices, i)
            local template = PropertyGet(choice, "Template")
            local option = ChoiceStats_GetFirstOption(choice)
            if (template == nil or template == "") and option then
              table.insert(out, "c\\t" .. slot .. "\\t" ..
                tostring(string.sub(tostring(PropertyGet(choice, "Episode")), -1)) .. "\\t" ..
                esc(ChoiceStats_LocalizeText(PropertyGet(choice, "description"))) .. "\\t" ..
                esc(ChoiceStats_LocalizeText(PropertyGet(option, "Description"))) .. "\\t" ..
                tostring(PropertyGet(option, "percent") or 0) .. "\\t" ..
                tostring(ChoiceStats_GetImage(choice) or ""))
            end
            i = i + 1
          end
        end)
      end
    end
    for _, key in ipairs({${prefKeys.map(_lua).join(', ')}}) do
      local v = PropertyGet(GetPreferences(), key)
      if type(v) == "boolean" or type(v) == "number" then
        table.insert(out, "p\\t" .. key .. "\\t" .. tostring(v))
      end
    end
    return table.concat(out, "\\n")
  ''');
  final saves = <MenuSave>[];
  final prefs = <String, Object>{};
  final choices = <MenuChoice>[];
  final finished = <String, Set<int>>{};
  final jesse = <String, int>{};
  // A slot's Player Choice that is none of the season's looks, such as an
  // S2 value in a store that both seasons once shared, is no Jesse of this
  // season: the menu would find no option for it.
  final looks = <int>{
    for (final e in gameDeclarations().effects)
      if (e.season == g.season.name && e.property == 'Player Choice')
        ...e.values,
  };
  var hasChoiceData = false;
  for (final line in (r.isEmpty ? '' : _utf8(r.first)).split('\n')) {
    final f = line.split('\t');
    switch (f) {
      case ['t', final node, final text]:
        texts[node] = text.replaceAll(r'\n', '\n');
      case [
            's',
            final b,
            final ep,
            final date,
            final proj,
            final serial,
            final slot,
          ]
          when !otherSeasons.contains(proj.toLowerCase()):
        saves.add(
          MenuSave(
            bundle: b,
            episode: num.tryParse(ep)?.toInt() ?? 0,
            date: date,
            project: proj,
            serial: num.tryParse(serial)?.toInt() ?? 0,
            slot: slot,
            mods: store == null ? const [] : UserStore.modsOf(store, b),
          ),
        );
      case ['d', _]:
        hasChoiceData = true;
      case ['f', final slot, final ep]:
        // A number, or a set's name such as Minecraft108.
        final n =
            num.tryParse(ep)?.toInt() ??
            int.tryParse(RegExp(r'(\d)$').firstMatch(ep)?[1] ?? '');
        if (n != null) (finished[slot] ??= {}).add(n);
      case ['j', final slot, final choice]:
        if (num.tryParse(choice)?.toInt() case final n?
            when looks.contains(n)) {
          jesse[slot] = n;
        }
      case ['c', final slot, final ep, final c, final o, final pc, final img]:
        choices.add(
          MenuChoice(
            slot: slot,
            episode: int.tryParse(ep) ?? 0,
            choice: c.replaceAll(r'\n', '\n'),
            option: o.replaceAll(r'\n', '\n'),
            percent: double.tryParse(pc) ?? 0,
            image: img,
          ),
        );
      case ['p', final key, final v]:
        prefs[key] = v == 'true'
            ? true
            : v == 'false'
            ? false
            : double.tryParse(v) ?? 0.0;
    }
  }
  // The mod's texts stand in where the season has no node of that name.
  var modTexts = UiMenuTexts.of(slice);
  if (modTexts.isEmpty && mod != null) {
    modTexts = UiMenuTexts.of('$mod/${g.slice.season}');
  }
  for (final e in modTexts.entries) {
    texts.putIfAbsent(e.key, () => e.value);
  }
  return MenuSeasonData(
    texts: texts,
    saves: saves,
    prefs: prefs,
    diagrams: _diagrams(g),
    choices: choices,
    hasChoiceData: hasChoiceData,
    finished: finished,
    jesse: jesse,
  );
}

/// The save slots that [store] holds saves of, `saveslot<n>.bundle` by
/// their number, slot 1 always (SaveLoad.lua's names of a slot's saves,
/// `_<slot>_<save>.bundle`).
List<String> storeSlots(String store) {
  final numbers = {1};
  final dir = Directory('$store/bundles');
  if (dir.existsSync()) {
    for (final f in dir.listSync()) {
      final name = f.uri.pathSegments.last;
      if (RegExp(r'^_saveslot(\d+)_').firstMatch(name) case final m?) {
        numbers.add(int.parse(m[1]!));
      }
    }
  }
  return [for (final n in numbers.toList()..sort()) 'saveslot$n.bundle'];
}

/// The diagram parents of ui_diagram and the screens they draw into
/// [SRC Menu_Controls.lua of both seasons].
const _diagramParents = {
  'diagram:kbm': 'ui_diagram_keyboardAndMouseParent',
  'diagram:pad': 'ui_diagram_controllerParent',
};

/// Adds ui_diagram to [g], shows one diagram at a time as Menu_Controls
/// does and mirrors the scene's shown agents into a screen each.
Uint8List? _diagrams(GameSession g) {
  if (g.scenes.scene('ui_diagram.scene') == null) return null;
  g.runMain('SceneAdd("ui_diagram.scene")');
  final scene = g.scenes.scene('ui_diagram.scene')!;
  for (var i = 0; i < 60 && !scene.active; i++) {
    g.tick(1 / 30);
  }
  final m = UiModel();
  for (final MapEntry(key: screen, value: parent) in _diagramParents.entries) {
    // The parent and everything under it shown, the other diagrams hidden.
    g.runMain('''
      for _, n in ipairs(SceneGetAgentNames("ui_diagram.scene")) do
        local a = AgentFind(n)
        if a and n ~= "cam_ui_diagram" then
          local p, shown = a, false
          while p and not shown do
            shown = AgentGetName(p) == "$parent"
            p = AgentGetParent(p)
          end
          AgentHide(a, not shown)
        end
      end''');
    g.tick(1 / 30);
    // Shown as Menu_Controls.lua's Show shows it, which this session does
    // not run, with the dialog texts the frame's layout resolves for a
    // shown scene.
    scene.hidden = false;
    for (final t in g.texts.values) {
      if (identical(t.agent.scene, scene)) t.resolve();
    }
    m.open(screen);
    UiSceneMirror('ui_diagram.scene').read(g, m, screen);
  }
  return m.takeDelta();
}
