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
/// first (docs/formats/lua-and-resdesc.md, "Engine semantics").
List<(ArchiveSet, String)> resolveSearchOrder(
  List<ArchiveSet> sets, {
  Set<String>? enabledSets,
}) {
  // A description's mapping is applied with its resource set: `ResourceSetEnable`
  // takes the set name, and every description with that setName joins it.
  bool enabled(ArchiveSet s) =>
      s.enableMode == EnableMode.constant ||
      enabledSets == null ||
      enabledSets.contains(s.setName);
  final children = <String, List<_Child>>{};
  var seq = 0;
  for (final s in sets) {
    for (final a in s.archives) {
      children
          .putIfAbsent(s.logicalName, () => [])
          .add(_Child.archive(s.gameDataPriority, seq++, s, a));
    }
    if (enabled(s)) {
      children
          .putIfAbsent(s.logicalDestination, () => [])
          .add(_Child.location(s.priority, seq++, s, s.logicalName));
    }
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
