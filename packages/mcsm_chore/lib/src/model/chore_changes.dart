// The changes of the mods to the keys of a chore (docs/modding.md, "Chores").
import 'package:mcsm_paths/mcsm_paths.dart';

import 'curve.dart';
import 'model.dart';

/// The largest differences between the key of a record and the key of the
/// chore, in seconds and in the value's units.
const _sameTime = 5e-5, _sameValue = 2e-3;

// alloc-cold: once per slice.
/// Returns the changes of the player's mods for the chores of [slice] by the
/// chore's file in lower case, those of the highest mod first. A file with a
/// mistake counts as absent and goes to [log].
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
        (out[c.chore] ??= []).add(c);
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
    final why = _find(chore, c, fits);
    for (final apply in fits) {
      apply();
    }
    if (fits.isEmpty) {
      out.add(
        'mod ${c.mod}: a change of ${c.chore} is left out, '
        '${why ?? 'the chore has no ${_owner(c)}'}',
      );
    }
  }
  return out;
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
  final mine = c.agent == null
      ? null
      : {
          for (final a in chore.agents)
            if (a.name.toLowerCase() == c.agent) ...a.resources,
        };
  for (final (i, r) in chore.resources.indexed) {
    if (r.embeddedChore case final e?) why = _find(e, c, fits) ?? why;
    if (mine != null && !mine.contains(i)) continue;
    if (c.resource == null ? !_own(r) : r.name?.toLowerCase() != c.resource) {
      continue;
    }
    final target = c.track == ChoreChange.target;
    MapEntry<String, Control>? found;
    if (!target) {
      for (final e in r.controls.entries) {
        if (e.value.name.toLowerCase() == c.track) found = e;
      }
    }
    final had = target ? r.targetedBlocking : found?.value;
    if (had == null) {
      why ??= 'the ${_owner(c)} has no ${c.track}';
      continue;
    }
    final (keys, wrong) = _changed(had, c);
    if (keys == null) {
      why = wrong;
      continue;
    }
    fits.add(() {
      final now = Control(
        had.name,
        had.type,
        Curve<Object?>(keys),
        crc: had.crc,
        flags: had.flags,
      );
      target ? r.targetedBlocking = now : r.controls[found!.key] = now;
    });
  }
  return why;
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
