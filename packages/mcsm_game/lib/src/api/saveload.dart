// Saving and loading as S1 does it (SaveLoadManager.cpp; see
// formats/telltale/engine-api/saves.md, "Save and load"): SaveGameToBundle →
// SaveGame and its per-set job; LoadGame, processed by SaveLoadManager::Update
// (session _processResetGame); the loaded agents' locations; NewGame; and the
// user-store calls the SaveLoad, SaveBundles, Death and EventLog scripts make.
// The user store is in memory (session.bundles, saveGames): `Save` writes
// nothing, as for the prefs.
import 'package:mcsm_flow/mcsm_flow.dart' show SequenceElemState, SequenceState;
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';

import '../lua/objects.dart';
import '../scenes/scenes.dart';
import '../session/session.dart';
import 'boot.dart' show fileMask;
import 'bundle_entries.dart';

/// One agent's location in a save (the 0x38-byte record, default.save
/// +0x1c): its name (+0x0), its node's local translation (+0x8) and
/// rotation (+0x14), whether its Location Info attaches it to a live agent
/// (+0x24), that agent (+0x28) and the node, when not the agent's root
/// (+0x30).
class SavedLocation {
  SavedLocation(
    this.name,
    this.position,
    this.rotation, {
    this.parent,
    this.node,
  });

  final String name;
  final List<double> position, rotation;
  final String? parent, node;
  bool get attached => parent != null;
}

/// A bundle's `default.save` (SaveGame +0x0…+0x4c): the current script, the
/// moved agents' locations, the runtime property sets saved into the bundle
/// (their bundle names, with the live set each restores into) and the
/// enabled bootable resource sets.
class SaveGame {
  /// The user-store bundle this save was loaded from while unchanged (a
  /// snapshot names it so); null once the game writes it.
  String? snapFromStore;

  String script = '';
  final locations = <SavedLocation>[];
  final runtimeSets = <String, String>{};
  final resourceSets = <String>[];
}

final _locationKey = symbolOfLua('Scene: Location Info');
final _visibleKey = symbolOfLua('Runtime: Visible');
final _startVisibleKey = symbolOfLua('Scene: Start Visibility');
final _transientKey = symbolOfLua('Scene: Transient');
final _excludeKey = symbolOfLua('Exclude From Save Games');
const _identity = LocationInfo(
  '',
  LocationInfo.rootNode,
  [0, 0, 0, 1],
  [0, 0, 0],
);

/// A typed value copied so the saved and live sets share nothing.
Object? _copy(Object? v) => switch (v) {
  final Map m => {for (final e in m.entries) e.key: _copy(e.value)},
  final List l => [for (final e in l) _copy(e)],
  _ => v,
};

/// Copies [from]'s own keys into [to] (no callbacks).
void _copyKeys(PropSet from, PropSet to) => to.putAll(from, _copy);

/// A detached copy of [set] named [name]: its parents and own keys.
PropSet _clone(GameSession s, String name, PropSet set) {
  // Local: the replicas never read a bundle's copies (a load copies their
  // values into the runtime sets), and kept every save's copies for good.
  final c = s.runtime.props.detached(name, local: true);
  for (final p in set.parents) {
    c.addParent(p);
  }
  _copyKeys(set, c);
  return c;
}

/// A bundle entry's source, the runtime set it copies, with both sets'
/// [PropSet.edits] at the copy.
typedef _Source = ({PropSet set, int setEdits, int copyEdits});
final _sources = Expando<_Source>('a save copy\'s runtime set');

/// [set]'s copy for the bundle entry [name]: [old], the entry it replaces,
/// while neither set changed since [old] was made from it, or while [old],
/// an entry that no save of this session made, holds what a new copy would
/// hold. Else a new copy.
PropSet _copyFor(
  GameSession s,
  String bundle,
  String name,
  PropSet set,
  PropSet? old,
) {
  final copyName = 'bundle:$bundle/$name';
  if (old != null) {
    final src = _sources[old];
    if (src != null &&
        identical(src.set, set) &&
        src.setEdits == set.edits &&
        src.copyEdits == old.edits) {
      return _kept(old, set);
    }
    if (src == null && _sameCopy(s, old, set, copyName)) {
      return _kept(old, set);
    }
    _release(_replaced, old);
  }
  final c = _clone(s, copyName, set);
  _sources[c] = (set: set, setEdits: set.edits, copyEdits: c.edits);
  return c;
}

/// [old] kept as the copy of [set]. A snapshot writes it whole, as it writes
/// a new copy.
PropSet _kept(PropSet old, PropSet set) {
  old.snapDirty = true;
  _sources[old] = (set: set, setEdits: set.edits, copyEdits: old.edits);
  return old;
}

// alloc-cold: once per snapshot's restore
/// Records each entry of the saved bundles that equals its runtime set as
/// that set's copy, with the set's resource name. The first save after a
/// snapshot's restore then copies only the sets that changed. A bundle whose
/// first [_adoptProbe] saved sets have no equal entry is left out, and a
/// save into it compares its entries then.
void adoptSavedCopies(GameSession s) {
  for (final MapEntry(key: bundle, value: save)
      in s.resources.saveGames.entries) {
    final entries = s.resources.bundles[bundle];
    if (entries == null) continue;
    var seen = 0, kept = 0;
    for (final MapEntry(key: name, value: setName)
        in save.runtimeSets.entries) {
      if (++seen > _adoptProbe && kept == 0) break;
      final old = entries[name];
      if (old == null || _sources[old] != null) continue;
      final set = s.runtime.props.namedOrNull(setName);
      if (set == null || !set.name.startsWith('agent-runtime:')) continue;
      if (_sameCopy(s, old, set, 'bundle:$bundle/$name')) {
        _sources[old] = (set: set, setEdits: set.edits, copyEdits: old.edits);
        runtimeSetName(s, set);
        kept++;
      }
    }
  }
}

const _adoptProbe = 32;

/// Whether [old] holds what [_clone] of [set] named [copyName] would hold:
/// the name, no flags, no write target, the same parents and the same own
/// keys. A loaded save, a snapshot's restore and a load of the user store
/// leave entries that equal their runtime sets without a record in
/// [_sources].
bool _sameCopy(GameSession s, PropSet old, PropSet set, String copyName) {
  if (old.name != copyName || old.flags != 0 || old.writeTarget != null) {
    return false;
  }
  final ps = set.parents, qs = old.parents;
  if (ps.length != qs.length) return false;
  for (var i = 0; i < ps.length; i++) {
    if (!identical(ps[i], qs[i])) return false;
  }
  return set.sameOwnKeys(old, (a, b) => _sameValue(s, a, b));
}

/// Whether [b], a value of a bundle entry, is saved as [_copy] of [a] is:
/// the same JSON values in the same order, with no map that a live
/// embedded set stands for.
bool _sameValue(GameSession s, Object? a, Object? b) {
  if (identical(a, b)) return a is! Map && a is! List;
  switch (a) {
    case final Map m:
      if (b is! Map || m.length != b.length || s.embeddedSets[b] != null) {
        return false;
      }
      final kb = b.keys.iterator;
      for (final k in m.keys) {
        kb.moveNext();
        final k2 = kb.current;
        if (!_sameValue(s, k, k2) || !_sameValue(s, m[k], b[k2])) {
          return false;
        }
      }
      return true;
    case final List l:
      if (b is! List || l.length != b.length) return false;
      for (var i = 0; i < l.length; i++) {
        if (!_sameValue(s, l[i], b[i])) return false;
      }
      return true;
    case final double x:
      return b is double &&
          (x == b ? x.isNegative == b.isNegative : x.isNaN && b.isNaN);
    case int():
      return b is int && a == b;
    case String():
      return b is String && a == b;
  }
  return false;
}

/// Adds [old], a replaced bundle entry, to [out] when it is a copy that
/// [_clone] made and no set of the replicas references, for
/// [PropSet.releaseAll] (perf.md "Memory over an episode").
void _release(List<PropSet> out, PropSet? old) {
  if (old != null && old.local) out.add(old);
}

/// The entries that the save in progress replaced.
final _replaced = <PropSet>[];

// alloc-cold: a bundle replaced by a copy of another, not a steady frame
/// Lets the copies among [entries], a replaced bundle's, go.
void _releaseEntries(Iterable<PropSet>? entries) {
  if (entries == null) return;
  final out = <PropSet>[];
  for (final e in entries) {
    _release(out, e);
  }
  PropSet.releaseAll(out);
}

/// The dialogs' global runtime set (`all_dlg_state.prop`; see
/// formats/telltale/dialog-choices.md, "`all_dlg_state.prop`").
const dlgStateName = 'all_dlg_state.prop';
final _execKey = symbolOfLua('id_execution_count_map');
// The exe keys the died flags and each sequence field by
// crc64(id, "<key>"); our container keeps them under one key each.
final _diedKey = symbolOfLua('vis died off');
final _seqKey = symbolOfLua('sequence state');

/// The dialog state as the runtime set a save copies, or null when it has
/// no keys (the job skips sets without own keys).
PropSet? _dlgStateSet(GameSession s) {
  final st = s.dlg.state;
  if (st.executionCounts.isEmpty &&
      st.diedOwners.isEmpty &&
      st.sequences.isEmpty) {
    return null;
  }
  // Local, as a bundle's copies are ([_clone]).
  final set = s.runtime.props.detached('bundle:$dlgStateName', local: true);
  if (st.executionCounts.isNotEmpty) {
    set.put(
      _execKey,
      PropValue('Map<DlgObjID,int>', {
        for (final e in st.executionCounts.entries) hex64(e.key): e.value,
      }),
    );
  }
  if (st.diedOwners.isNotEmpty) {
    set.put(
      _diedKey,
      PropValue('List<DlgObjID>', [for (final o in st.diedOwners) hex64(o)]),
    );
  }
  if (st.sequences.isNotEmpty) {
    set.put(
      _seqKey,
      PropValue('Map<DlgObjID,Sequence>', {
        for (final MapEntry(key: id, value: q) in st.sequences.entries)
          hex64(id): {
            'complete cycles': q.completeCycles,
            'cur elem index': q.index,
            'finished': q.finished,
            'final shuffle': q.finalShuffle == null
                ? null
                : hex64(q.finalShuffle!),
            'elem uses in cycle': q.usesInCycle,
            'elem data': [
              for (final e in q.elems) [hex64(e.childId), e.remaining],
            ],
          },
      }),
    );
  }
  return set;
}

int _id(Object? v) =>
    BigInt.parse(v! as String, radix: 16).toSigned(64).toInt();

/// `LoadGame`'s copy of the saved `all_dlg_state.prop` over the live one.
void _restoreDlgState(GameSession s, PropSet src) {
  final exec = src.own(_execKey)?.value, died = src.own(_diedKey)?.value;
  final seq = src.own(_seqKey)?.value;
  s.dlg.state.restore(
    executions: {
      if (exec is Map)
        for (final e in exec.entries) _id(e.key): (e.value as num).toInt(),
    },
    died: [
      if (died is List)
        for (final o in died) _id(o),
    ],
    sequences: {
      if (seq is Map)
        for (final e in seq.entries)
          _id(e.key): () {
            final m = e.value as Map;
            final q = SequenceState()
              ..completeCycles = (m['complete cycles'] as num).toInt()
              ..index = (m['cur elem index'] as num).toInt()
              ..finished = m['finished'] == true
              ..finalShuffle = m['final shuffle'] == null
                  ? null
                  : _id(m['final shuffle'])
              ..usesInCycle = (m['elem uses in cycle'] as num).toInt();
            for (final d in (m['elem data'] as List).cast<List>()) {
              q.elems.add(SequenceElemState(_id(d[0]), (d[1] as num).toInt()));
            }
            return q;
          }(),
    },
  );
}

/// The runtime set's resource name, `"<agent>:<scene>" Runtime Properties`
/// (see formats/telltale/engine-api/properties.md, "Property sets"), from
/// the store's `agent-runtime:<agent>[:<scene>]`.
String runtimeSetName(GameSession s, PropSet set) {
  var kept = _setNames[set];
  if (kept == null) {
    final q = set.name.substring('agent-runtime:'.length);
    final at = q.indexOf(':');
    kept = _setNames[set] = _SetName(
      at < 0 ? q : q.substring(0, at),
      at < 0 ? null : q.substring(at + 1),
    );
  }
  // The store keys sets lower-case; the slice has the agent's own case.
  final sliced = s.slice.agent(kept.key);
  final agent = sliced?.name ?? kept.key;
  final scene = kept.scene ?? sliced?.scene ?? s.slice.sceneName ?? '';
  if (agent != kept.agent || scene != kept.resolvedScene) {
    kept
      ..agent = agent
      ..resolvedScene = scene
      ..name = '"$agent:$scene" Runtime Properties';
  }
  return kept.name;
}

/// A runtime set's agent key and scene from its store name, with the
/// resource name that [runtimeSetName] made of them last. A set of no
/// scene takes its agent's scene or the current one.
class _SetName {
  _SetName(this.key, this.scene);
  final String key;
  final String? scene;
  String? agent, resolvedScene;
  String name = '';
}

final _setNames = Expando<_SetName>('a runtime set\'s resource name');

/// The live agent a Location Info attaches to and the node, or null when it
/// attaches to nothing live.
(GameAgent, String)? _resolve(GameSession s, LocationInfo? li) {
  if (li == null || !li.attached) return null;
  final a = s.scenes.findAgent(li.agent);
  return a == null || !a.alive ? null : (a, li.node);
}

/// The scene's scene agent has "Exclude From Save Games" (Scene +0x94 bit
/// 0; [INF]: set from the scene agent's props, which `ui_scene.prop`
/// gives).
bool _excluded(GameSession s, GameScene scene) {
  final lower = scene.name.toLowerCase();
  final agent = scene.agents
      .where((a) => a.alive && a.nameLower == lower)
      .firstOrNull;
  return agent != null && s.propsOf(agent).get(_excludeKey)?.value == true;
}

// alloc-cold: a save (autosaves and checkpoints), not a steady frame
/// `SaveGame` into [bundle] (lower-case, in the store): a save (PreSave
/// inline … PostSave) that fills the bundle's
/// `default.save` and copies the runtime sets into the bundle.
void saveGameToBundle(LuaContext ctx, String bundle) {
  final s = ctx.session..beginSave();
  s.onGameSaved?.call(bundle);
  final found = s.resources.bundles[bundle]!;
  final entries = found is BundleEntries ? found : BundleEntries.of(found);
  s.resources.bundles[bundle] = entries;
  final save = s.resources.saveGames.putIfAbsent(bundle, SaveGame.new)
    ..snapFromStore = null
    ..script = s.currentScript
    ..locations.clear()
    ..runtimeSets.clear()
    ..resourceSets.clear();
  // The enabled bootable sets but the Writeback Cache.
  for (final set in s.resourceSets.all) {
    if (set.enabled && set.bootable && set.name != 'Writeback Cache') {
      save.resourceSets.add(set.name);
    }
  }
  // The agents: those of an excluded scene or
  // "Scene: Transient" mark their runtime set unsaveable; the others with
  // an AgentInfo whose node moved off their Location Info get a record.
  for (final scene in s.scenes.active) {
    final excluded = _excluded(s, scene);
    for (final a in scene.agents) {
      if (!a.alive || !scene.agentData.contains(a.data)) continue;
      final r = s.runtime.agentRuntimeSet(a.name, entry: a.data);
      if (excluded || s.propsOf(a).get(_transientKey)?.value == true) {
        s.resources.noSaveSets.add(r.name);
        continue;
      }
      final li =
          LocationInfo.parse(s.propsOf(a).get(_locationKey)?.value) ??
          _identity;
      var moved = false;
      for (var i = 0; i < 4; i++) {
        if ((a.rotation[i] - li.rotation[i]).abs() > 0.001) moved = true;
      }
      var d2 = 0.0;
      for (var i = 0; i < 3; i++) {
        final d = a.position[i] - li.translation[i];
        d2 += d * d;
      }
      if (!moved && d2 < 1e-12) continue;
      s.resources.noSaveSets.remove(r.name);
      final rli = LocationInfo.parse(r.get(_locationKey)?.value);
      final at = _resolve(s, rli);
      var position = [...a.position], rotation = [...a.rotation];
      // A Location Info local to the scene file's AgentInfo that now
      // attaches elsewhere: the runtime Location Info's transform.
      final sli = LocationInfo.parse(
        s.runtime.agentSceneSet(a.name, entry: a.data).own(_locationKey)?.value,
      );
      if (sli != null && rli != null) {
        final other = _resolve(s, sli);
        if (at?.$1 != other?.$1 || at?.$2 != other?.$2) {
          position = [...rli.translation];
          rotation = [...rli.rotation];
        }
      }
      save.locations.add(
        SavedLocation(
          a.name,
          position,
          rotation,
          parent: at?.$1.name,
          node: at == null || at.$2 == LocationInfo.rootNode ? null : at.$2,
        ),
      );
    }
  }
  final byCrc = entries.takeIndex();
  // The job over every runtime-created set: saveable, with own
  // keys, and not just a "Runtime: Visible" equal to the start visibility;
  // copied into the bundle and listed in default.save.
  for (final set in [...s.runtime.props.sets]) {
    if (!set.name.startsWith('agent-runtime:')) continue;
    if (s.resources.noSaveSets.contains(set.name) || set.ownCount == 0) {
      continue;
    }
    if (set.ownCount == 1) {
      final v = set.get(_visibleKey), start = set.get(_startVisibleKey);
      if (v != null &&
          start != null &&
          (v.value == true) == (start.value == true)) {
        continue;
      }
    }
    final name = runtimeSetName(s, set);
    final crc = symbolOfName(name);
    PropSet? old;
    if (byCrc.remove(crc) case final oldKey?) {
      final e = entries.remove(oldKey);
      if (oldKey == name) {
        old = e;
      } else {
        _release(_replaced, e);
      }
    }
    old ??= entries[name];
    entries[name] = _copyFor(s, bundle, name, set, old);
    byCrc[crc] = name;
    save.runtimeSets[name] = set.name;
  }
  // The dialogs' runtime set (`all_dlg_state.prop`, in the same runtime
  // location with the same +0x4 bit 4 the job tests):
  // execution counts, died flags and sequence states are saved too, so a
  // loaded checkpoint resumes a Sequence where it was (Ep104's maze vines:
  // the second use climbs).
  final dlgSet = _dlgStateSet(s);
  if (dlgSet != null) {
    final crc = symbolOfLua(dlgStateName);
    if (byCrc.remove(crc) case final oldKey?) entries.remove(oldKey);
    entries[dlgStateName] = dlgSet;
    byCrc[crc] = dlgStateName;
    save.runtimeSets[dlgStateName] = dlgStateName;
  }
  entries.keepIndex(byCrc);
  PropSet.releaseAll(_replaced);
  _replaced.clear();
  // PostSave.
  s.endSave();
}

// alloc-cold: a LoadGame, not a steady frame
/// The load path's restore: the save's agent locations replace the pending
/// ones; each saved runtime set still in the bundle replaces its live set's
/// own keys (the meta copy).
void restoreSaveGame(GameSession s, String bundle, SaveGame save) {
  s.resources.pendingLocations
    ..clear()
    ..addAll(save.locations);
  final entries = s.resources.bundles[bundle] ?? const {};
  final byCrc = <int, PropSet>{};
  for (final e in entries.entries) {
    byCrc.putIfAbsent(symbolOfName(e.key), () => e.value);
  }
  for (final MapEntry(key: name, value: setName) in save.runtimeSets.entries) {
    final src = byCrc[symbolOfName(name)];
    if (src == null) {
      s.log('ScriptError: LoadGame: $bundle has no $name');
      continue;
    }
    if (setName == dlgStateName) {
      _restoreDlgState(s, src);
      continue;
    }
    final live = s.runtime.props.named(setName)..clearLocal();
    _copyKeys(src, live);
    if (_sameCopy(s, src, live, 'bundle:$bundle/$name')) {
      _sources[src] = (set: live, setEdits: live.edits, copyEdits: src.edits);
    }
  }
}

/// At the end of agent setup: each pending location (last
/// first) whose agent lives is written as the agent's runtime "Scene:
/// Location Info" (the flush then moves the node) and dropped. The value
/// is the record's copy (the exe's record and property value are separate
/// structs): the live set and the save share no lists.
void applySavedLocations(GameSession s) {
  final pending = s.resources.pendingLocations;
  for (var i = pending.length - 1; i >= 0; i--) {
    final rec = pending[i];
    final a = s.scenes.findAgent(rec.name);
    if (a == null || !a.alive) continue;
    final rotation = [...rec.rotation], position = [...rec.position];
    final info = rec.attached
        ? LocationInfo(
            s.scenes.findAgent(rec.parent!)?.name ?? rec.parent!,
            rec.node ?? LocationInfo.rootNode,
            rotation,
            position,
          )
        : LocationInfo('', LocationInfo.rootNode, rotation, position);
    s.runtime
        .agentRuntimeSet(a.name, entry: a.data)
        .setLocal(_locationKey, 'LocationInfo', info.toJson());
    pending.removeAt(i);
  }
}

// alloc-setup: binds once; its closures are what the scripts call.
void bindSaveLoadApi(LuaContext ctx) {
  final s = ctx.session;
  final o = ctx.objects;
  final b = ctx.api.bind;

  /// A `.bundle` argument: a handle's file or a name, the
  /// extension added when missing; lower-case.
  String bundleArg(Object? v) {
    final h = o.handleOf(v);
    final n = resourceFileOf(h?.file ?? (v is String ? v : ''));
    return (n.toLowerCase().endsWith('.bundle') ? n : '$n.bundle')
        .toLowerCase();
  }

  /// A resource argument's file name (a handle's, a name), lower-case.
  String? fileArg(Object? v) {
    final h = o.handleOf(v);
    final f = h?.file ?? (h != null ? s.fileOfCrc(h.crc) : null);
    if (f != null) return resourceFileOf(f).toLowerCase();
    if (v is String) return resourceFileOf(v).toLowerCase();
    return null;
  }

  // --- SaveGameToBundle: false when the bundle won't load -----------------
  b('SaveGameToBundle', (L) {
    final bundle = bundleArg(L.arg(1));
    L.setTop(0);
    final ok = s.resources.bundles.containsKey(bundle);
    if (ok) saveGameToBundle(ctx, bundle);
    L.push(ok);
    return 1;
  });

  // --- LoadGame: the render-skip counter to 3 and the request; nothing
  // returned -----------------------------------------------------------------
  b('LoadGame', (L) {
    final v = L.arg(1);
    final empty = v == null || (v is String && v.isEmpty);
    final bundle = empty ? null : bundleArg(v);
    L.setTop(0);
    if (bundle != null) {
      s.render.hold(3);
      s.requestLoadGame(bundle);
    }
    return 0;
  });

  // --- NewGame: ResetGame with the enabled bootable sets -----------------
  b('NewGame', (L) {
    final script = L.arg(1) is String ? L.arg(1) as String : '';
    L.setTop(0);
    s.requestResetGame(script, [
      for (final set in s.resourceSets.all)
        if (set.enabled && set.bootable) symbolOfLua(set.name),
    ]);
    return 0;
  });

  // --- Bundles ------------------------------------------------------------
  // BundleGetResources(bundle [, type]): a table of the
  // resources' Symbols in Symbol order (std::set), filtered by type; empty
  // when the bundle won't load.
  b('BundleGetResources', (L) {
    final bundle = bundleArg(L.arg(1));
    final type = L.getTop() >= 2 && L.arg(2) is String
        ? (L.arg(2) as String).toLowerCase()
        : null;
    L.setTop(0);
    final t = LuaTable();
    final entries = s.resources.bundles[bundle];
    if (entries != null) {
      bool wanted(String name) {
        final ext = name.toLowerCase().split('.').last;
        return switch (type) {
          null => true,
          'resourcebundle' || 'bundle' => ext == 'bundle',
          'propertyset' || 'prop' => ext == 'prop',
          _ => ext == type,
        };
      }

      final names = <String>[
        ...entries.keys,
        ...?s.resources.bundleChildren[bundle],
        if (s.resources.saveGames.containsKey(bundle)) 'default.save',
      ].where(wanted);
      final crcs = {for (final n in names) symbolOfLua(n)}.toList()
        ..sort(
          (x, y) => BigInt.from(
            x,
          ).toUnsigned(64).compareTo(BigInt.from(y).toUnsigned(64)),
        );
      for (var i = 0; i < crcs.length; i++) {
        t.setInt(i + 1, o.symbols.push(crcs[i]));
      }
    }
    L.push(t);
    return 1;
  });
  // BundleRemoveResource(bundle, name): a boolean.
  b('BundleRemoveResource', (L) {
    final bundle = bundleArg(L.arg(1));
    final crc = o.symbols.luaToSymbol(L.arg(2));
    L.setTop(0);
    final entries = s.resources.bundles[bundle];
    var removed = false;
    if (entries != null) {
      final keys = [
        for (final k in entries.keys)
          if (symbolOfLua(k) == crc) k,
      ];
      for (final k in keys) {
        entries.remove(k);
        removed = true;
      }
      final kids = s.resources.bundleChildren[bundle];
      if (kids != null && kids.any((k) => symbolOfLua(k) == crc)) {
        kids.removeWhere((k) => symbolOfLua(k) == crc);
        removed = true;
      }
      if (crc == symbolOfLua('default.save') &&
          s.resources.saveGames.remove(bundle) != null) {
        removed = true;
      }
    }
    L.push(removed);
    return 1;
  });

  // --- Resources ----------------------------------------------------------
  // ResourceCopy(src, dst): the resource's data at the address;
  // a boolean.
  b('ResourceCopy', (L) {
    final src = fileArg(L.arg(1));
    final dstAddress = L.toStr(2) ?? '';
    L.setTop(0);
    final dst = resourceFileOf(dstAddress);
    if (src == null || dst.isEmpty || s.resourceName(src) == null) {
      L.push(false);
      return 1;
    }
    final lower = dst.toLowerCase();
    final from = s.resources.bundles[src];
    if (from != null) {
      // alloc: once per ResourceCopy (a save's bundle copied)
      _releaseEntries(s.resources.bundles[lower]?.values);
      s.resources.bundles[lower] = {
        for (final MapEntry(:key, :value) in from.entries)
          key: _clone(s, 'bundle:$lower/$key', value),
      };
      final save = s.resources.saveGames[src];
      if (save != null) {
        s.resources.saveGames[lower] = SaveGame()
          ..script = save.script
          ..locations.addAll(save.locations)
          ..runtimeSets.addAll(save.runtimeSets)
          ..resourceSets.addAll(save.resourceSets);
      }
    } else if (s.resourceName(lower) == null) {
      s.resources.createdResources.add(lower);
    }
    // An event store (SaveLoad.lua's copyLog): its events too.
    if (src.endsWith('.estore')) {
      if (s.events.store(src) case final from?) {
        s.events.putStore(lower, from.copy(dst));
      }
    }
    s.registerResource(dst, dstAddress);
    L.push(true);
    return 1;
  });
  // ResourceDelete(res): a boolean; a resource that isn't there
  // is a ScriptError and false.
  b('ResourceDelete', (L) {
    final f = fileArg(L.arg(1));
    L.setTop(0);
    if (f == null || s.resourceName(f) == null) {
      s.log('ScriptError: ResourceDelete: no resource ${f ?? ''}');
      L.push(false);
      return 1;
    }
    // A store resource goes; the slice's own are read-only (false).
    final bundle = s.resources.bundles.remove(f) != null;
    final created = s.resources.createdResources.remove(f);
    final known = bundle || created;
    s.resources.saveGames.remove(f);
    if (f.endsWith('.estore') && created) s.events.removeStore(f);
    s.resources.bundleChildren.remove(f);
    s.resources.resourceLocations.remove(f);
    L.push(known);
    return 1;
  });
  // Unload(res): drops the loaded copy; the store is the copy,
  // so only a missing resource matters (a ScriptError). Nothing returned.
  b('Unload', (L) {
    final f = fileArg(L.arg(1));
    L.setTop(0);
    if (f == null || s.resourceName(f) == null) {
      s.log('ScriptError: Unload: no resource ${f ?? ''}');
    }
    return 0;
  });
  // ResourceGetNames(mask): every location's names matching the
  // mask (a std::set, byte order).
  b('ResourceGetNames', (L) {
    final mask = fileMask(L.toStr(1) ?? '*');
    L.setTop(0);
    final names = <String>{
      for (final set in s.resourceSets.all)
        if (set.enabled)
          for (final f in set.fileNames)
            if (mask.hasMatch(f)) f,
      for (final f in s.storeNames())
        if (mask.hasMatch(f)) f,
    }.toList()..sort();
    final t = LuaTable();
    for (var i = 0; i < names.length; i++) {
      t.setInt(i + 1, names[i]);
    }
    L.push(t);
    return 1;
  });

  // --- Symbols ------------------------------------------------------------
  // SymbolToString: the retail build keeps no names — an empty
  // string, always.
  b('SymbolToString', (L) {
    L.setTop(0);
    L.push('');
    return 1;
  });
  // SymbolToCRC: the CRC64 as an unsigned decimal string.
  b('SymbolToCRC', (L) {
    final crc = o.symbols.luaToSymbol(L.arg(1));
    L.setTop(0);
    L.push(BigInt.from(crc).toUnsigned(64).toString());
    return 1;
  });

  // --- ScriptManagerGetCurrentScriptName: the current script pushed over the
  // arguments (they stay) ----------------------------------------------------
  b('ScriptManagerGetCurrentScriptName', (L) {
    L.push(s.currentScript);
    return L.getTop();
  });
}
