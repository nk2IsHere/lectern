import '../errors.dart';
import 'resdesc.dart';

/// Keeps one set per name: higher descriptionPriority wins; on a tie the
/// first registration.
List<ArchiveSet> dedupeSets(List<ArchiveSet> inRegistrationOrder) {
  final byName = <String, ArchiveSet>{};
  for (final s in inRegistrationOrder) {
    final prev = byName[s.name];
    if (prev == null || s.descriptionPriority > prev.descriptionPriority) {
      byName[s.name] = s;
    }
  }
  return [
    for (final s in inRegistrationOrder)
      if (identical(byName[s.name], s)) s,
  ];
}

class _Child {
  _Child.archive(this.priority, this.seq, this.set, this.archive)
    : location = null;
  _Child.location(this.priority, this.seq, this.set, this.location)
    : archive = null;
  final int priority, seq;
  final ArchiveSet set;
  final String? archive, location;
}

/// Archive search order from the root location `<>`, highest precedence
/// first (docs/formats/lua-and-resdesc.md, "Engine semantics" and "Episode
/// boot"), as GameApp.exe builds it:
/// - one resource set per `setName`; its priority is the first visited
///   member's (`ResourceSetCreate` ignores later calls), and its mappings are
///   appended in visit order;
/// - enabling a set inserts all its mappings at the set's priority; children
///   sort by priority, ties in enable order;
/// - game data and constant sets are enabled at boot, in visit order, then
///   [enabledSets] in their iteration order (null: every set).
///
/// The engine visits descriptions in Lua `pairs()` order, which is seeded per
/// launch. We fix one real outcome: registration order, with a shared set's
/// members together, highest priority first.
List<(ArchiveSet, String)> resolveSearchOrder(
  List<ArchiveSet> sets, {
  Set<String>? enabledSets,
}) {
  final visit = <ArchiveSet>[];
  final seen = <String>{};
  for (final d in sets) {
    if (!seen.add(d.setName)) continue;
    final members =
        [
          for (final (i, m) in sets.indexed)
            if (m.setName == d.setName) (i, m),
        ]..sort((a, b) {
          final p = b.$2.priority.compareTo(a.$2.priority);
          return p != 0 ? p : a.$1.compareTo(b.$1);
        });
    visit.addAll(members.map((m) => m.$2));
  }
  final setPriority = <String, int>{};
  final mappings = <String, List<ArchiveSet>>{};
  for (final d in visit) {
    setPriority.putIfAbsent(d.setName, () => d.priority);
    (mappings[d.setName] ??= []).add(d);
  }
  final children = <String, List<_Child>>{};
  var seq = 0;
  final enabled = <String>{};
  void enable(String setName) {
    if (!enabled.add(setName)) return;
    for (final d in mappings[setName] ?? const <ArchiveSet>[]) {
      children
          .putIfAbsent(d.logicalDestination, () => [])
          .add(_Child.location(setPriority[setName]!, seq++, d, d.logicalName));
    }
  }

  for (final d in visit) {
    for (final a in d.archives) {
      children
          .putIfAbsent(d.logicalName, () => [])
          .add(_Child.archive(d.gameDataPriority, seq++, d, a));
    }
    if (d.enableMode == EnableMode.constant) enable(d.setName);
  }
  for (final name in enabledSets ?? {for (final d in visit) d.setName}) {
    enable(name);
  }
  final out = <(ArchiveSet, String)>[];
  final visiting = <String>{};
  void walk(String loc) {
    if (!visiting.add(loc)) {
      throw TelltaleFormatError(
        'cycle in logical locations at $loc',
        source: 'resource descriptors',
      );
    }
    final cs = [...?children[loc]]
      ..sort((a, b) {
        final p = b.priority.compareTo(a.priority);
        return p != 0 ? p : a.seq.compareTo(b.seq);
      });
    for (final c in cs) {
      if (c.archive != null) {
        out.add((c.set, c.archive!));
      } else {
        walk(c.location!);
      }
    }
    visiting.remove(loc);
  }

  walk('<>');
  return out;
}
