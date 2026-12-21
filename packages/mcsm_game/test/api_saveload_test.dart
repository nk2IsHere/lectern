// Save and load (api/saveload.dart): SaveGameToBundle's default.save and
// runtime-set copies, LoadGame's restart of the saved script with the logic,
// agent locations and resource sets restored (a death retry), NewGame, and
// the user-store calls of SaveLoad.lua / SaveBundles.lua.
import 'dart:io';

import 'package:mcsm_chore/testing.dart' show SliceFixture;
import 'package:mcsm_flow/mcsm_flow.dart' show SequenceElemState, SequenceState;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_game/src/scenes/resource_sets.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show PropSet, PropValue;
import 'package:test/test.dart';

import 'support/session_fixture.dart';

void main() {
  late SessionFixture f;

  void script(String path, String name, String src) =>
      File('$path/scripts/$name')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(src);

  void prepare(SliceFixture fx) {
    // The scene script: what Game.lua does with the restored logic —
    // "loaded" when the logic's current script is this one.
    script(fx.path, 'level.lua', '''
          rec("level", tostring(loaded), ScriptManagerGetCurrentScriptName())
          function a() rec("open a", AgentGetProperty("Hero", "Count")) end
          SceneOpen("a")
        ''');
    fx.json('resource_sets.json', [
      for (final (name, enabled) in [('Ep1', true), ('Ep2', false)])
        {
          'name': name,
          'priority': 100,
          'mode': 'bootable',
          'location': '<$name>',
          'enabled': enabled,
          'files': <String>[],
        },
    ]);
  }

  setUp(() => f = SessionFixture(prepare: prepare));
  tearDown(() => f.close());

  GameAgent agent(String name) => f.session.scenes.findAgent(name)!;
  ResourceSet set(String name) =>
      f.session.resourceSets.bySymbol(symbolOfLua(name))!;

  test('death retry: save, change, LoadGame → the checkpoint state and '
      'script again, loaded', () {
    final s = f.session;
    s.loadScript('level.lua');
    f.tick(2);
    expect(f.out, ['level false ', 'open a 1']);
    expect(s.currentScript, 'level.lua');
    // The checkpoint's state: logic, a moved agent, a hidden one.
    f.run('''
      AgentSetProperty("Hero", "Count", 5)
      AgentSetPos("Hero", Vector(4, 5, 6))
      AgentSetProperty("Other", "Runtime: Visible", false)
    ''');
    f.tick();
    expect(agent('Other').hidden, isTrue);
    // SaveBundle_Save's path: the bundle at the user location, saved into.
    f.run('''
      local name = "logical:<User>/_saveslot1_checkpoint1.bundle"
      rec(ResourceExists(name), Create(name, true), ResourceExists(name))
      local b = Load(name)
      rec(SaveGameToBundle(b), Save(b))
    ''');
    expect(f.out.skip(2), ['false true true', 'true true']);
    // Play on: other values, the agent elsewhere and shown, Ep2 mounted.
    f.run('''
      AgentSetProperty("Hero", "Count", 9)
      AgentSetPos("Hero", Vector(-1, -1, -1))
      AgentSetProperty("Other", "Runtime: Visible", true)
      ResourceSetEnable("Ep2")
    ''');
    f.tick();
    expect(agent('Other').hidden, isFalse);
    // Death → SaveLoad_AutoLoad → SaveBundle_Load → LoadGame.
    f.out.clear();
    f.run('''
      LoadGame(Load("logical:<User>/_saveslot1_checkpoint1.bundle"))
      rec("requested", RenderIsRendering())
    ''');
    expect(f.out, ['requested false']);
    expect(s.scenes.active, isNotEmpty, reason: 'processed at step 10');
    f.tick();
    // Step 10 tore the game down; step 11 ran the saved script, loaded.
    expect(f.out.skip(1), ['level true level.lua']);
    expect(s.lua.vm.globals.get('loaded'), true);
    expect(set('Ep2').enabled, isFalse);
    expect(set('Ep1').enabled, isTrue);
    f.tick();
    expect(f.out.last, 'open a 5');
    // Agent setup put the moved agent back and kept the hidden one hidden.
    expect(agent('Hero').position, [4.0, 5.0, 6.0]);
    expect(agent('Other').hidden, isTrue);
    expect(s.resources.pendingLocations, isEmpty);
    // The runtime Location Info holds its own lists, not the save record's
    // (separate structs in the exe; a snapshot keeps them apart too).
    final rec = s.resources.saveGames.values.single.locations.firstWhere(
      (l) => l.name == 'Hero',
    );
    final li =
        s.runtime
                .agentRuntimeSet('Hero')
                .own(symbolOfLua('Scene: Location Info'))!
                .value!
            as Map;
    final t = li['mInitialLocalTransform'] as Map;
    expect(t['mTrans'], rec.position);
    expect(identical(t['mTrans'], rec.position), isFalse);
    expect(identical(t['mRot'], rec.rotation), isFalse);
  });

  // all_dlg_state.prop is a runtime set like the agents' (+0x4 bit 4), so a
  // save keeps the dialogs' execution counts, died flags and sequence states
  // and LoadGame restores them: Ep104's maze vines climb on the second use
  // after a Continue from the checkpoint the first use reached (see
  // formats/telltale/dialog-choices.md, "`all_dlg_state.prop`").
  test('the dialog state is saved with the game and LoadGame restores it', () {
    final s = f.session;
    s.loadScript('level.lua');
    f.tick(2);
    final st = s.dlg.state;
    st.countExecution(0x1234);
    st.setDied(0x77);
    st.setDied(-0x65abd0d27df179f); // a high-bit id (9a54…)
    st.sequences[0x55] = SequenceState()
      ..index = 1
      ..usesInCycle = 1
      ..elems.addAll([SequenceElemState(0xa, 0), SequenceElemState(0xb, -1)]);
    f.run('''
      local name = "logical:<User>/c.bundle"
      Create(name, true)
      rec(SaveGameToBundle(Load(name)))
    ''');
    expect(f.out.last, 'true');
    expect(
      s.resources.saveGames['c.bundle']!.runtimeSets,
      contains('all_dlg_state.prop'),
    );
    // Play on: more executions, another sequence step.
    st.countExecution(0x1234);
    st.sequences[0x55]!.index = 0;
    f.run('LoadGame(Load("logical:<User>/c.bundle"))');
    f.tick();
    expect(st.executions(0x1234), 1);
    expect(st.died(0x77), isTrue);
    expect(st.died(-0x65abd0d27df179f), isTrue);
    final q = st.sequences[0x55]!;
    expect(q.index, 1);
    expect(q.usesInCycle, 1);
    expect(
      [for (final e in q.elems) (e.childId, e.remaining)],
      [(0xa, 0), (0xb, -1)],
    );
  });

  test("default.save: the agents that moved, the runtime sets that aren't "
      'just their start visibility, the enabled bootable sets', () {
    final s = f.session;
    s.loadScript('level.lua');
    f.tick(2);
    f.run('''
      AgentSetPos("Hero", Vector(1, 2, 3.5))
      AgentSetProperty("Hero", "Count", 7)
      Create("logical:<User>/s.bundle")
      rec(SaveGameToBundle("s"), SaveGameToBundle("missing"))
    ''');
    expect(f.out.last, 'true false');
    final save = s.resources.saveGames['s.bundle']!;
    expect(save.script, 'level.lua');
    expect(save.resourceSets, ['Ep1']);
    expect([for (final l in save.locations) l.name], ['Hero']);
    expect(save.locations.single.position, [1.0, 2.0, 3.5]);
    expect(save.locations.single.attached, isFalse);
    // Hero's set has Count; Lamp (hidden at start) and the others only
    // their "Runtime: Visible", with no start visibility to match — kept.
    expect(
      save.runtimeSets.keys,
      contains('"Hero:a.scene" Runtime Properties'),
    );
    // The bundle copy is a property set Lua reads (SaveLoad_Checkpoint).
    f.run('''
      local p = BundleGetResource("s.bundle", '"Hero:a.scene" Runtime Properties')
      rec(PropertyGet(p, "Count"), PropertyGet(p, "Speed"))
      AgentSetProperty("Hero", "Count", 8)
      rec(PropertyGet(p, "Count"))
    ''');
    expect(f.out.skip(f.out.length - 2), ['7 2.5', '7']);
  });

  test('a save keeps the copies of the runtime sets that did not change '
      'and copies the changed ones again', () {
    final s = f.session;
    s.loadScript('level.lua');
    f.tick(2);
    const name = '"Hero:a.scene" Runtime Properties';
    final hero = s.runtime.agentRuntimeSet('Hero');
    final listKey = symbolOfLua('Saved List');
    final list = [1, 2];
    hero.put(listKey, PropValue('List<int>', list));
    f.run('''
      AgentSetProperty("Hero", "Count", 7)
      Create("logical:<User>/s.bundle")
      SaveGameToBundle("s")
    ''');
    final entries = s.resources.bundles['s.bundle']!;
    final first = entries[name]!;
    f.run('SaveGameToBundle("s")');
    expect(identical(entries[name], first), isTrue);
    // A key written: a new copy with the new value.
    f.run('AgentSetProperty("Hero", "Count", 8); SaveGameToBundle("s")');
    final second = entries[name]!;
    expect(identical(second, first), isFalse);
    expect(second.get(symbolOfLua('Count'))!.value, 8);
    // A container value changed in place: a new copy with the new content.
    list.add(3);
    PropSet.noteValueMutated(list);
    f.run('SaveGameToBundle("s")');
    final third = entries[name]!;
    expect(identical(third, second), isFalse);
    expect(third.own(listKey)!.value, [1, 2, 3]);
    // The copy changed by Lua: a new copy of the runtime set.
    f.run('''
      local p = BundleGetResource("s.bundle", '$name')
      PropertySet(p, "Count", 1)
      SaveGameToBundle("s")
    ''');
    expect(identical(entries[name], third), isFalse);
    expect(entries[name]!.get(symbolOfLua('Count'))!.value, 8);
  });

  test('the first save after a snapshot\'s restore or a LoadGame keeps the '
      'entries that equal their runtime sets', () {
    const hero = '"Hero:a.scene" Runtime Properties';
    const other = '"Other:a.scene" Runtime Properties';
    f.session.loadScript('level.lua');
    f.tick(2);
    f.run('''
      AgentSetProperty("Hero", "Count", 7)
      AgentSetProperty("Other", "Runtime: Visible", false)
      Create("logical:<User>/s.bundle")
      SaveGameToBundle("s")
      -- The fixture's natives have no snapshot recipe.
      rec, PHASE = nil, nil
    ''');
    final saved = f.session.resources.bundles['s.bundle']!;
    final json = {
      for (final n in [hero, other]) n: propSetJson(saved[n]!),
    };
    final reg = gameSnapRegistry();
    final g = SessionFixture(prepare: prepare, openA: false);
    addTearDown(g.close);
    g.session.readSnapshot(reg, f.session.writeSnapshot(reg));
    final entries = g.session.resources.bundles['s.bundle']!;
    final restored = {
      for (final n in [hero, other]) n: entries[n]!,
    };
    g.run('AgentSetProperty("Hero", "Count", 8); SaveGameToBundle("s")');
    final after = g.session.resources.bundles['s.bundle']!;
    expect(identical(after[other], restored[other]), isTrue);
    expect(propSetJson(after[other]!), json[other]);
    expect(identical(after[hero], restored[hero]), isFalse);
    expect(after[hero]!.get(symbolOfLua('Count'))!.value, 8);
    // LoadGame copies the entries into the runtime sets: the next save
    // keeps those that the scene's setup did not change. The Hero's set
    // gets its Location Info.
    g.run('LoadGame("s")');
    g.tick(2);
    final loaded = {
      for (final n in [hero, other]) n: after[n]!,
    };
    g.run('SaveGameToBundle("s")');
    final again = g.session.resources.bundles['s.bundle']!;
    expect(identical(again[other], loaded[other]), isTrue);
    expect(identical(again[hero], loaded[hero]), isFalse);
    expect(propSetJson(again[other]!), json[other]);
  });

  test('a scene "Exclude From Save Games" and "Scene: Transient" agents '
      'are not saved', () {
    final s = f.session;
    s.loadScript('level.lua');
    f.tick(2);
    f.run('''
      PropertyCreate(AgentGetProperties("a.scene"), "Exclude From Save Games", "bool", true)
      AgentSetProperty("Hero", "Count", 3)
      AgentSetPos("Hero", Vector(9, 9, 9))
      Create("logical:<User>/s.bundle")
      SaveGameToBundle("s")
    ''');
    final save = s.resources.saveGames['s.bundle']!;
    expect(save.locations, isEmpty);
    expect(save.runtimeSets.keys.where((k) => k.contains('Hero')), isEmpty);
  });

  test('LoadGame of a bundle that is not there drops the request; one '
      'without a default.save unmounts the bootable sets and runs nothing', () {
    final s = f.session;
    s.loadScript('level.lua');
    f.tick(2);
    f.run('LoadGame("nope")');
    f.tick();
    expect(s.scenes.active, isNotEmpty);
    f.run('Create("logical:<User>/empty.bundle"); LoadGame("empty")');
    f.tick();
    expect(s.scenes.active, isEmpty);
    expect(set('Ep1').enabled, isFalse);
    expect(
      f.log,
      contains('ScriptError: LoadGame: empty.bundle has no default.save'),
    );
  });

  test('ResetGame and LoadGame share the request: the last wins', () {
    final s = f.session;
    s.loadScript('level.lua');
    f.tick(2);
    f.run('''
      Create("logical:<User>/s.bundle"); SaveGameToBundle("s")
      LoadGame("s"); ResetGame("other.lua")
    ''');
    f.out.clear();
    f.tick();
    expect(f.out, isEmpty, reason: 'other.lua is not there');
    expect(f.log.last, contains('other.lua'));
    f.run('ResetGame("other.lua"); LoadGame("s")');
    f.tick();
    expect(f.out, ['level true level.lua']);
  });

  test('NewGame resets to the script with the enabled bootable sets', () {
    f.run('ResourceSetEnable("Ep2"); NewGame("level.lua")');
    f.tick();
    expect(f.out.last, 'level false ');
    expect(set('Ep2').enabled, isTrue);
    expect(set('Ep1').enabled, isTrue);
  });

  test('the user store: names, listing, copy, delete, symbols', () {
    f.run('''
      Create("logical:<User>/saveslot1.bundle")
      Create("logical:<User>/_saveslot1_autosave.bundle")
      Create("logical:<User>/_saveslot1_checkpoint1.bundle")
      Create("logical:<Temp>/save.bundle")
      local function list(t) local r = {} for i, v in ipairs(t) do r[i] = v end return table.concat(r, ",") end
      rec(list(ResourceLocationGetNames("<User>", "_saveslot1_*.bundle")))
      rec(list(ResourceGetNames("saveSlot*.bundle")))
      BundleCreateResource("_saveslot1_autosave", "metadata_save.prop")
      SaveGameToBundle("_saveslot1_autosave")
      local names = BundleGetResources("_saveslot1_autosave")
      local m = 0 for _, v in ipairs(names) do if v == StringToSymbol("metadata_save.prop") then m = m + 1 end end
      rec(#names > 1, m, #BundleGetResources("_saveslot1_autosave", "resourcebundle"),
          #BundleGetResources("nope"))
      rec(ResourceCopy("_saveslot1_autosave.bundle", "logical:<User>/_saveslot2_autosave.bundle"),
          ResourceExists("_saveslot2_autosave.bundle"),
          BundleGetResource("_saveslot2_autosave.bundle", "metadata_save.prop") ~= nil,
          ResourceCopy("nope.bundle", "logical:<User>/x.bundle"))
      Unload("_saveslot2_autosave.bundle")
      rec(ResourceDelete("_saveslot2_autosave.bundle"), ResourceExists("_saveslot2_autosave.bundle"),
          ResourceDelete("_saveslot2_autosave.bundle"))
      rec(BundleRemoveResource("_saveslot1_autosave", "metadata_save.prop"),
          BundleGetResource("_saveslot1_autosave", "metadata_save.prop"),
          BundleRemoveResource("_saveslot1_autosave", "metadata_save.prop"))
      rec("[" .. SymbolToString(StringToSymbol("abc")) .. "]", SymbolToCRC(CRCToSymbol("18446744073709551615")),
          SymbolToCRC(CRCToSymbol("255")))
    ''');
    expect(f.out, [
      '_saveslot1_autosave.bundle,_saveslot1_checkpoint1.bundle',
      'saveslot1.bundle',
      'true 1 0 0',
      'true true true false',
      'true false false',
      'true nil false',
      '[] 18446744073709551615 255',
    ]);
    expect(
      f.session.resources.saveGames.containsKey('_saveslot2_autosave.bundle'),
      isFalse,
    );
  });

  test('the current script is the last one that ran to the end', () {
    // (`error` doesn't raise in the exe; a runtime error does.)
    script(f.fx.path, 'bad.lua', 'local t; t.x = 1');
    f.session.loadScript('level.lua');
    f.tick();
    f.session.loadScript('bad.lua');
    f.tick();
    f.run('rec(ScriptManagerGetCurrentScriptName())');
    expect(f.out.last, 'level.lua');
  });

  test('a revisited agent keeps its runtime visibility', () {
    final s = f.session;
    f.run('AgentSetProperty("Hero", "Runtime: Visible", false)');
    f.tick();
    expect(agent('Hero').hidden, isTrue);
    f.run('SceneRemove("a")');
    f.tick();
    f.run('SceneOpen("a")');
    f.tick();
    expect(agent('Hero').hidden, isTrue);
    expect(s.scenes.active, isNotEmpty);
  });

  test('the bound names are engine API', () {
    for (final n in [
      'LoadGame',
      'NewGame',
      'SaveGameToBundle',
      'BundleGetResources',
      'BundleRemoveResource',
      'ResourceCopy',
      'ResourceDelete',
      'ResourceGetNames',
      'Unload',
      'SymbolToString',
      'SymbolToCRC',
    ]) {
      expect(f.session.lua.api.isBound(n), isTrue, reason: n);
      expect(f.session.lua.vm.globals.get(n), isA<LuaFunction>());
    }
  });

  test('the user store on disk: a Save()d checkpoint '
      'and prefs load in a new session, and LoadGame restores from them', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_store');
    addTearDown(() => dir.deleteSync(recursive: true));
    final a = SessionFixture(prepare: prepare, store: UserStore(dir.path));
    addTearDown(a.close);
    a.session.loadScript('level.lua');
    a.tick(2);
    a.run('''
      AgentSetProperty("Hero", "Count", 5)
      AgentSetPos("Hero", Vector(4, 5, 6))
      AgentSetProperty("Other", "Runtime: Visible", false)
    ''');
    a.tick();
    a.run('''
      local name = "logical:<User>/_saveslot1_checkpoint1.bundle"
      Create(name, true)
      local b = Load(name)
      local prefs = GetPreferences()
      PropertyCreate(prefs, "Mcsm Test Pref", "float", 3)
      rec(SaveGameToBundle(b), Save(b), Save(prefs))
    ''');
    expect(a.out.last, 'true true true');
    // A new process on the same store.
    final b = SessionFixture(prepare: prepare, store: UserStore(dir.path));
    addTearDown(b.close);
    final s = b.session;
    expect(s.resources.bundles.keys, contains('_saveslot1_checkpoint1.bundle'));
    final save = s.resources.saveGames['_saveslot1_checkpoint1.bundle']!;
    expect(save.script, 'level.lua');
    expect([for (final l in save.locations) l.name], ['Hero']);
    b.out.clear();
    b.run('''
      rec(PropertyGet(GetPreferences(), "Mcsm Test Pref"))
      LoadGame(Load("logical:<User>/_saveslot1_checkpoint1.bundle"))
    ''');
    expect(b.out, ['3']);
    b.tick(2);
    // Loaded; no script has run to its end in this process yet, so the
    // current script name is still empty.
    expect(b.out, containsAllInOrder(['level true ', 'open a 5']));
    expect(s.scenes.findAgent('Hero')!.position, [4.0, 5.0, 6.0]);
    expect(s.scenes.findAgent('Other')!.hidden, isTrue);
  });

  test('a slot value that is a PropertySet keeps what Lua made in it '
      '(Build.lua\'s SaveData: an element inserted without a value, filled '
      'through the sets PropertyGet returns) through Save and a new '
      'session', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_store');
    addTearDown(() => dir.deleteSync(recursive: true));
    final a = SessionFixture(prepare: prepare, store: UserStore(dir.path));
    addTearDown(a.close);
    a.session.loadScript('level.lua');
    a.tick(2);
    a.run('''
      local name = "logical:<User>/saveslot1.bundle"
      Create(name, true)
      local b = Load(name)
      local meta = BundleCreateResource(b, "metadata_slot.prop")
      PropertyCreate(meta, "obj_freebuild_statue", "PropertySet")
      local prop = PropertyGet(meta, "obj_freebuild_statue")
      PropertyCreate(prop, "Free Build - User Data", "DCArray<PropertySet>")
      local data = PropertyGet(prop, "Free Build - User Data")
      ContainerInsertElement(data)
      local e = ContainerGetElement(data, ContainerGetNumElements(data) - 1)
      PropertyCreate(e, "Block", "PropertySet")
      PropertyCreate(PropertyGet(e, "Block"), "Item", "String", "stone")
      PropertySet(meta, "obj_freebuild_statue", prop)
      rec(ContainerGetNumElements(data), Save(b))
    ''');
    expect(a.out.last, '1 true');
    final b = SessionFixture(prepare: prepare, store: UserStore(dir.path));
    addTearDown(b.close);
    b.out.clear();
    b.run('''
      local b = Load("logical:<User>/saveslot1.bundle")
      local meta = BundleGetResource(b, "metadata_slot.prop")
      local prop = PropertyGet(meta, "obj_freebuild_statue")
      local data = PropertyGet(prop, "Free Build - User Data")
      local e = ContainerGetElement(data, 0)
      rec(ContainerGetNumElements(data), PropertyGet(PropertyGet(e, "Block"), "Item"))
    ''');
    expect(b.out, ['1 stone']);
  });

  test('without Save() nothing reaches the disk; a missing store dir is '
      'an empty store', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_store');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = UserStore('${dir.path}/profile');
    final a = SessionFixture(prepare: prepare, store: store);
    addTearDown(a.close);
    a.session.loadScript('level.lua');
    a.tick(2);
    a.run('''
      Create("logical:<User>/s.bundle")
      rec(SaveGameToBundle("s"))
    ''');
    expect(a.out.last, 'true');
    expect(Directory('${dir.path}/profile').existsSync(), isFalse);
    final b = SessionFixture(prepare: prepare, store: store);
    addTearDown(b.close);
    expect(b.session.resources.bundles, isEmpty);
  });

  test('a read-only store (a replay\'s snapshot) loads but never writes', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_store');
    addTearDown(() => dir.deleteSync(recursive: true));
    final a = SessionFixture(
      prepare: prepare,
      store: UserStore(dir.path, writable: false),
    );
    addTearDown(a.close);
    a.session.loadScript('level.lua');
    a.tick(2);
    a.run('''
      Create("logical:<User>/s.bundle")
      local b = Load("logical:<User>/s.bundle")
      rec(SaveGameToBundle(b), Save(b))
    ''');
    expect(a.out.last, 'true true');
    expect(dir.listSync(), isEmpty);
  });
}
