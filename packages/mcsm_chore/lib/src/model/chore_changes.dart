// The changes of the mods to the keys of a chore (docs/modding.md, "Chores").
import 'package:mcsm_paths/mcsm_paths.dart';

import '../clip/clip.dart';
import 'curve.dart';
import 'model.dart';
import 'symbol.dart';

/// The largest differences between the key of a record and the key of the
/// chore, in seconds and in the value's units.
const _sameTime = 5e-5, _sameValue = 2e-3;

// alloc-cold: once per slice.
/// Returns the changes of the player's mods for the chores and clips of
/// [slice] by the file in lower case, those of the highest mod first. A
/// `chores.yml` with a mistake counts as absent and goes to [log].
Map<String, List<ChoreChange>> choreChangesOf(
  String slice,
  void Function(String line) log,
) {
  final mods = PlayerMods.active(slice);
  if (mods.isEmpty) return const {};
  final names = {
    for (final n in SliceOverlays.of(slice).stackNames) n.toLowerCase(),
  };
  final out = <String, List<ChoreChange>>{};
  for (final m in mods.reversed) {
    final f = m.file(slice, PlayerMods.choresFile);
    if (f == null) continue;
    try {
      for (final c in readModChores(f.readAsStringSync(), mod: m.id)) {
        if (c.only != null && !names.contains(c.only)) continue;
        if (c.option != null && m.options[c.option] != true) continue;
        (out[c.file] ??= []).add(c);
      }
    } on Exception catch (e) {
      log('mod ${m.id}: $e');
    }
  }
  return out;
}

// alloc-cold: once per chore that a mod changes.
/// Applies [changes] to [chore] and to the chores that its resources embed.
/// Returns a line for each change that does not fit the chore's data, which
/// is then left out as a whole.
List<String> applyChoreChanges(ChoreData chore, List<ChoreChange> changes) {
  final out = <String>[];
  for (final c in changes) {
    final fits = <void Function()>[];
    String? why;
    if (c.sound != null) {
      _findSounds(chore, c, fits);
      why = 'the chore has no sound ${_owner(c)}';
    } else {
      _aim(chore, c, fits);
      if (fits.isEmpty) why = _find(chore, c, fits);
      if (fits.isEmpty && why == null) {
        why = _add(chore.masterCut.$1, c, fits);
      }
    }
    for (final apply in fits) {
      apply();
    }
    if (fits.isEmpty) {
      out.add(
        'mod ${c.mod}: a change of ${c.file} is left out, '
        '${why ?? 'the chore has no ${_owner(c)} with the track ${c.track}'}',
      );
    }
  }
  return out;
}

// alloc-cold: once per clip that a mod changes.
/// Applies [changes] to the tracks of [clip] as [applyChoreChanges] does.
List<String> applyClipChanges(Clip clip, List<ChoreChange> changes) {
  final out = <String>[];
  for (final c in changes) {
    final crc = symbolOf(c.track);
    final at = clip.properties.entries
        .where((e) => e.value.crc == crc)
        .firstOrNull;
    final mover = clip.movers.indexWhere((m) => m.crc == crc);
    final had = at?.value ?? (mover < 0 ? null : clip.movers[mover]);
    final (keys, why) = had == null
        ? (null, 'the clip has no track ${c.track}')
        : _changed(had, c);
    if (had == null || keys == null) {
      out.add('mod ${c.mod}: a change of ${c.file} is left out, $why');
      continue;
    }
    final name = c.rename ?? had.name;
    final now = Control(
      name,
      had.type,
      Curve(keys),
      crc: c.rename == null ? had.crc : symbolOf(name),
      flags: had.flags,
    );
    if (at == null) {
      // A mover with another name moves nothing.
      if (c.rename == null) {
        clip.movers[mover] = now;
      } else {
        clip.movers.removeAt(mover);
        clip.properties[name] = now;
      }
    } else {
      clip.properties.remove(at.key);
      clip.properties[c.rename == null ? at.key : name] = now;
    }
  }
  return out;
}

// alloc-cold: once per chore that a mod changes.
/// Adds to [fits] a target place for each clip of [c] in [chore] that has
/// none, when all keys of [c] are new ones of its target.
void _aim(ChoreData chore, ChoreChange c, List<void Function()> fits) {
  if (c.track != ChoreChange.target || c.keys.any((k) => k.was != null)) {
    return;
  }
  final mine = _resourcesOf(chore, c.agent);
  for (final (i, r) in chore.resources.indexed) {
    if (r.embeddedChore case final e?) _aim(e, c, fits);
    if (mine != null && !mine.contains(i)) continue;
    if (r.name?.toLowerCase() != c.resource || r.targetedBlocking != null) {
      continue;
    }
    final keys = _newKeys('Transform', c);
    if (keys == null) continue;
    fits.add(() {
      r.targetedBlocking = Control(
        'absoluteNode',
        'Transform',
        Curve(keys),
        crc: symbolOf('absoluteNode'),
        flags: 0x7090000,
      );
    });
  }
}

/// The resources of [agent] in [chore], or null for every resource.
Set<int>? _resourcesOf(ChoreData chore, String? agent) => agent == null
    ? null
    : {
        for (final a in chore.agents)
          if (a.name.toLowerCase() == agent) ...a.resources,
      };

/// The keys of [c], which are all new, in a track of the type [type], or null
/// when one does not fit.
List<Key<Object?>>? _newKeys(String type, ChoreChange c) {
  final keys = [
    for (final k in c.keys)
      if (_newValue(type, k.now!) case final v?)
        Key<Object?>(k.at, v, k.tangent!),
  ]..sort((a, b) => a.time.compareTo(b.time));
  return keys.length == c.keys.length ? keys : null;
}

/// The flags of a new property track. The property keeps its last value after
/// the chore, or gets the one before the chore back. The track of what the
/// agent hangs on has one flag more.
const _lasts = 0x5080000, _passes = 0x5100000, _hangs = 0x400000;

// alloc-cold: once per chore that a mod changes.
/// Adds to [fits] a new track of the agent of [c], which has none in [chore],
/// when all keys of [c] are new. Returns the reason that it cannot be made, or
/// null for a change that does not ask for one.
String? _add(ChoreData chore, ChoreChange c, List<void Function()> fits) {
  final agent = c.agent;
  if (agent == null || c.resource != null) return null;
  if (c.keys.any((k) => k.was != null)) return null;
  final own = c.track == 'absolutenode';
  final name = own ? 'absoluteNode' : c.trackName;
  final type = switch ((c.track, c.keys.first.now!)) {
    ('contribution' || 'time' || ChoreChange.target, _) => null,
    ('absolutenode', ChorePlace _) => 'Transform',
    ('absolutenode', _) => null,
    (_, bool _) => 'bool',
    (_, double _) => 'float',
    ('scene: location info', ChoreHold _) => 'LocationInfo',
    _ => null,
  };
  if (type == null) return 'a chore gets no new track ${c.track}';
  final kind = own ? ResourceKind.blocking : ResourceKind.agentProperties;
  final flags = own
      ? 0x4080100
      : (c.lasting ? _lasts : _passes) + (type == 'LocationInfo' ? _hangs : 0);
  final keys = _newKeys(type, c);
  if (keys == null) return 'its keys are of two kinds';
  fits.add(() {
    chore.resources.add(
      ResourceData(
        nameCrc: symbolOf('$agent $name'),
        name: null,
        file: null,
        handleCrc: '0000000000000000',
        typeCrc: null,
        kind: kind,
        resLength: 2,
        priority: 100000,
        flags: own ? 0x10 : 8,
        enabled: true,
        embedded: false,
        embeddedChore: null,
        groupInclude: const {},
        properties: const {},
        controls: {
          if (own)
            'contribution': Control(
              'contribution',
              'float',
              Curve<Object?>(const [Key(0, 1.0, 1)]),
              crc: symbolOf('contribution'),
              flags: 0x2100000,
            ),
          name: Control(
            name,
            type,
            Curve(keys),
            crc: symbolOf(name),
            flags: flags,
          ),
        },
      ),
    );
    final index = chore.resources.length - 1;
    final at = chore.agents.indexWhere((a) => a.name.toLowerCase() == agent);
    if (at < 0) {
      chore.agents.add(AgentData(c.agentName!, [index], null));
      return;
    }
    final a = chore.agents[at];
    chore.agents[at] = AgentData(
      a.name,
      [...a.resources, index],
      a.attachment,
      flags: a.flags,
      enabledRule: a.enabledRule,
    );
  });
  return null;
}

String _owner(ChoreChange c) => [
  ?c.resource,
  if (c.agent != null) '${c.resource == null ? '' : 'for '}${c.agent}',
].join(' ');

// alloc-cold: once per chore that a mod changes.
/// Adds the changes of [c] to the resources of [chore] that it fits to
/// [fits]. Returns the reason of the last one that it does not fit, or null
/// when no resource is meant.
String? _find(ChoreData chore, ChoreChange c, List<void Function()> fits) {
  String? why;
  final mine = _resourcesOf(chore, c.agent);
  for (final (i, r) in chore.resources.indexed) {
    if (r.embeddedChore case final e?) why = _find(e, c, fits) ?? why;
    if (mine != null && !mine.contains(i)) continue;
    if (c.resource == null ? !_own(r) : !_named(r, c.resource!)) continue;
    final target = c.track == ChoreChange.target;
    MapEntry<String, Control>? found;
    if (!target) {
      // A track whose name the slice does not know has its symbol alone.
      final crc = symbolOf(c.track);
      for (final e in r.controls.entries) {
        if (e.value.crc == crc || e.value.name.toLowerCase() == c.track) {
          found = e;
        }
      }
    }
    final had = target ? r.targetedBlocking : found?.value;
    if (had == null) {
      if (c.resource != null) why ??= 'the ${_owner(c)} has no ${c.track}';
      continue;
    }
    final (keys, wrong) = _changed(had, c);
    if (keys == null) {
      why = wrong;
      continue;
    }
    fits.add(() {
      final now = had.withKeys(keys);
      target ? r.targetedBlocking = now : r.controls[found!.key] = now;
    });
  }
  return why;
}

// alloc-cold: once per chore that a mod changes.
/// Adds to [fits] the sounds of [chore] that [c] exchanges for another one.
void _findSounds(ChoreData chore, ChoreChange c, List<void Function()> fits) {
  final mine = c.agent == null
      ? null
      : {
          for (final a in chore.agents)
            if (a.name.toLowerCase() == c.agent) ...a.resources,
        };
  for (final (i, r) in chore.resources.indexed) {
    if (r.embeddedChore case final e?) _findSounds(e, c, fits);
    if (r.kind != ResourceKind.soundEvent || !_named(r, c.resource!)) continue;
    if (mine != null && !mine.contains(i)) continue;
    fits.add(() => chore.resources[i] = r.withSound(event: c.sound));
  }
}

/// Whether [r] is the one that a record calls [name], a file, a voice line such
/// as `367698203.lang` or the 16 digits of a sound event.
bool _named(ResourceData r, String name) {
  if (r.name case final own?) return own.toLowerCase() == name;
  return r.nameCrc == name || r.nameCrc == symbolOf(name);
}

/// Whether [r] holds an agent's own tracks and plays no file.
bool _own(ResourceData r) =>
    r.kind == ResourceKind.blocking ||
    r.kind == ResourceKind.pathBlocking ||
    r.kind == ResourceKind.agentProperties;

// alloc-cold: once per chore that a mod changes.
/// The keys of [had] with the changes of [c], or null with the reason.
(List<Key<Object?>>?, String?) _changed(Control had, ChoreChange c) {
  final keys = <Key<Object?>>[...had.values.keys];
  final added = <Key<Object?>>[];
  for (final k in c.keys) {
    var at = -1, near = false;
    for (var i = 0; i < had.values.length; i++) {
      final off = (had.values.timeAt(i) - k.at).abs();
      if (off > _sameTime) continue;
      near = true;
      if (k.was == null || !_same(had.values.valueAt(i), k.was!)) continue;
      if (at < 0 || off < (had.values.timeAt(at) - k.at).abs()) at = i;
    }
    if (k.was == null) {
      final value = near ? null : _newValue(had.type, k.now!);
      if (value == null) {
        return (
          null,
          near
              ? 'the ${c.track} of ${_owner(c)} has a key at ${k.at} s already'
              : 'the ${c.track} of ${_owner(c)} takes values of another kind',
        );
      }
      added.add(Key(k.at, value, k.tangent!));
      continue;
    }
    if (at < 0) {
      return (
        null,
        'the ${c.track} of ${_owner(c)} has no key at ${k.at} s with the '
            'value of the record',
      );
    }
    final old = keys[at];
    keys[at] = Key(
      k.to ?? old.time,
      _with(old.value, k.now),
      k.tangent ?? old.tangent,
    );
  }
  for (var i = 1; i < keys.length; i++) {
    if (keys[i - 1].time > keys[i].time) {
      return (
        null,
        'a key of the ${c.track} of ${_owner(c)} would pass the key at '
            '${keys[i].time.toStringAsFixed(4)} s',
      );
    }
  }
  for (final k in added) {
    final at = keys.indexWhere((o) => o.time > k.time);
    keys.insert(at < 0 ? keys.length : at, k);
  }
  return (keys, null);
}

/// The value [now] of a new key in a track of the type [type], or null when it
/// does not fit.
Object? _newValue(String type, Object now) => switch ((type, now)) {
  ('Transform', final ChorePlace p) => Trs(p.turn!, p.place!),
  ('float', double()) || ('bool', bool()) => now,
  (final t, final String s) when t.startsWith('SoundEventName') => s,
  ('LocationInfo', (:final String on, :final String node)) => {
    r'$type': 'LocationInfo',
    'mAttachmentAgent': on,
    'mAttachmentNode': {r'$sym': symbolOf(node), 'name': node},
    'mInitialLocalTransform': {
      r'$type': 'Transform',
      'mRot': const [0.0, 0.0, 0.0, 1.0],
      'mTrans': const [0.0, 0.0, 0.0],
    },
  },
  _ => null,
};

bool _same(Object? value, Object was) => switch ((value, was)) {
  (final num a, final double b) => (a - b).abs() <= _sameValue,
  (final Trs t, final ChorePlace p) =>
    _near(t.translation, p.place) && _near(t.rotation, p.turn),
  (final String a, final String b) => a.toLowerCase() == b.toLowerCase(),
  _ => value == was,
};

bool _near(List<double> a, List<double>? b) {
  if (b == null) return true;
  for (var i = 0; i < b.length; i++) {
    if ((a[i] - b[i]).abs() > _sameValue) return false;
  }
  return true;
}

Object? _with(Object? old, Object? now) => switch ((old, now)) {
  (_, null) => old,
  (int(), final double n) => n.round(),
  (final Trs t, final ChorePlace p) => Trs(
    p.turn ?? t.rotation,
    p.place ?? t.translation,
  ),
  _ => now,
};
