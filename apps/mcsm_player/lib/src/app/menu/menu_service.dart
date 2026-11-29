// What the main menu shows of a season, read by the game's own Lua in a
// session that is thrown away. It reads the menus' texts by Menu_Text over
// the season's ui_menu.dlog, the store's saves by SaveLoad_GetSaves and each
// save's metadata, and the prefs the settings show. Writes of prefs go
// through such a session and the store's own save of prefs.prop.
import 'dart:convert';
import 'dart:isolate';

import 'package:mcsm_game/mcsm_game.dart';

/// One game save of a season's store.
final class MenuSave {
  const MenuSave({
    required this.bundle,
    required this.episode,
    required this.date,
    required this.project,
    required this.serial,
  });

  final String bundle;

  /// The episode's number in its season (Saved Game Episode).
  final int episode;
  final String date;

  /// The episode's set, such as `Minecraft201` (Saved Game Project).
  final String project;
  final int serial;
}

/// A season as the menu shows it.
final class MenuSeasonData {
  const MenuSeasonData({
    required this.texts,
    required this.saves,
    required this.prefs,
  });

  /// The menus' texts by dialog node name. A node the season lacks is not
  /// there.
  final Map<String, String> texts;

  /// The store's saves, oldest first.
  final List<MenuSave> saves;

  /// The prefs of [prefKeys] the store holds, a bool or a double each.
  final Map<String, Object> prefs;

  static const empty = MenuSeasonData(texts: {}, saves: [], prefs: {});
}

/// The prefs the settings show, as both seasons' Options menus name them
/// [SRC Menu_Options.lua of both seasons].
const prefKeys = [
  'Volume Master',
  'Volume Music',
  'Enable Subtitles',
  'Subtitle Size',
  'Invert Joystick',
  'Enable Reticle Hint Dots',
  'Brightness',
  'FX anti-aliasing',
];

/// Reads [nodes] of the menus' texts, the saves and the prefs of the
/// season whose episode [slice] is, with [store] read-only. Runs on a
/// worker isolate.
Future<MenuSeasonData> readMenuSeason(
  String slice,
  String? store,
  List<String> nodes,
) => Isolate.run(() => _read(slice, store, nodes));

/// Sets [prefs], a bool or a number by key, in [store]'s prefs of the
/// season whose episode [slice] is, as the season's Options menu sets them
/// with PropertySet on the prefs and the store's save of prefs.prop. Runs
/// on a worker isolate.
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
    g.lua.sm.doString('PropertySet(GetPreferences(), ${_lua(key)}, $value)');
  }
  UserStore(store).save(g, 'prefs.prop', index: false);
});

GameSession _session(String slice, String? store, {bool system = true}) {
  final g = GameSession(
    slice,
    timeSeed: fixedTimeSeed,
    store: store == null ? null : UserStore(store, writable: false),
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

MenuSeasonData _read(String slice, String? store, List<String> nodes) {
  final g = _session(slice, store);
  final menu = g.slice.season == 's1' ? 'Menu.lua' : 'MenuUtils.lua';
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
    local ok, saves = pcall(SaveLoad_GetSaves, nil, nil, true)
    if ok and saves then
      for _, name in ipairs(saves) do
        local m = BundleGetResource(name, "metadata_save.prop")
        if m then
          table.insert(out, "s\\t" .. name .. "\\t" ..
            tostring(PropertyGet(m, "Saved Game Episode") or 0) .. "\\t" ..
            esc(PropertyGet(m, "Saved Game Date") or "") .. "\\t" ..
            tostring(PropertyGet(m, "Saved Game Project") or "") .. "\\t" ..
            tostring(PropertyGet(m, "Saved Game Serial") or 0))
        end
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
  for (final line in (r.isEmpty ? '' : _utf8(r.first)).split('\n')) {
    final f = line.split('\t');
    switch (f) {
      case ['t', final node, final text]:
        texts[node] = text.replaceAll(r'\n', '\n');
      case ['s', final b, final ep, final date, final proj, final serial]:
        saves.add(
          MenuSave(
            bundle: b,
            episode: num.tryParse(ep)?.toInt() ?? 0,
            date: date,
            project: proj,
            serial: num.tryParse(serial)?.toInt() ?? 0,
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
  return MenuSeasonData(texts: texts, saves: saves, prefs: prefs);
}
