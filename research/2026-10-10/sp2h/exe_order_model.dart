// Research (sp2h): GameApp.exe resource-set ordering model vs our VFS. Copy to tools/mcsm/bin/ to run.
//
// Exe model (sp2h RE): one ResourcePatchSet per setName; its priority comes from the FIRST
// ResourceSetCreate in AssembleResources' pairs() visit order; its mappings are appended in
// visit order. Enable inserts every mapping into the destination's child multiset with the
// set's priority: priority desc, ties in insertion (enable) order. Lookup = DFS from <>,
// first hit wins. Constant + game-data sets are enabled at boot (before any dynamic set).
//
// usage: EP=101 dart run bin/exe_order_model.dart <out.tsv> [name...]
import 'dart:io';
import 'dart:typed_data';

import 'package:telltale/telltale.dart';

int fnv(Uint8List b) {
  var h = 0x811c9dc5;
  for (final x in b) {
    h = ((h ^ x) * 0x01000193) & 0xffffffff;
  }
  return h;
}

Iterable<List<T>> perms<T>(List<T> xs) sync* {
  if (xs.length <= 1) {
    yield [...xs];
    return;
  }
  for (var i = 0; i < xs.length; i++) {
    final rest = [...xs]..removeAt(i);
    for (final p in perms(rest)) {
      yield [xs[i], ...p];
    }
  }
}

class Child {
  Child(this.priority, this.seq, {this.archive, this.location, required this.via});
  final int priority, seq;
  final String? archive, location;
  final String via; // description name
}

/// Archive search order (archive file name, description) under the exe model.
/// [visit]: description names in pairs() order (only relative order within a setName matters
/// for set priority / mapping order; boot enable order of constant sets follows it too).
List<(String, String)> exeOrder(
  List<ArchiveSet> descs,
  List<String> visit,
  List<String> dynamicEnableOrder,
) {
  final byName = {for (final d in descs) d.name: d};
  final setPrio = <String, int>{};
  final setMappings = <String, List<ArchiveSet>>{};
  final isConstant = <String, bool>{};
  for (final n in visit) {
    final d = byName[n]!;
    setPrio.putIfAbsent(d.setName, () => d.priority);
    isConstant.putIfAbsent(d.setName, () => d.enableMode == EnableMode.constant);
    (setMappings[d.setName] ??= []).add(d);
  }
  final children = <String, List<Child>>{};
  var seq = 0;
  final enabled = <String>{};
  void enableMain(String setName) {
    if (!enabled.add(setName)) return;
    for (final d in setMappings[setName] ?? const <ArchiveSet>[]) {
      (children[d.logicalDestination] ??= []).add(
        Child(setPrio[setName]!, seq++, location: d.logicalName, via: d.name),
      );
    }
  }

  // AssembleResources autoapply list: per visited description, game data then constant main set.
  for (final n in visit) {
    final d = byName[n]!;
    for (final a in d.archives) {
      (children[d.logicalName] ??= []).add(Child(0, seq++, archive: a, via: d.name));
    }
    if (d.enableMode == EnableMode.constant) enableMain(d.setName);
  }
  for (final s in dynamicEnableOrder) {
    enableMain(s);
  }
  final out = <(String, String)>[];
  void walk(String loc, Set<String> stack) {
    if (!stack.add(loc)) return;
    final cs = [...?children[loc]]
      ..sort((a, b) {
        final p = b.priority.compareTo(a.priority);
        return p != 0 ? p : a.seq.compareTo(b.seq);
      });
    for (final c in cs) {
      if (c.archive != null) {
        out.add((c.archive!, c.via));
      } else {
        walk(c.location!, stack);
      }
    }
    stack.remove(loc);
  }

  walk('<>', {});
  return out;
}

void main(List<String> args) {
  final install = GameInstall.open(Platform.environment['MCSM_S1'] ?? 's1');
  final registered = [
    for (final p in install.resdescPaths())
      ...readResdesc(install.readFile(p), install.cipher, descriptor: baseName(p)),
  ];
  final descs = dedupeSets(registered);
  final names = [for (final d in descs) d.name];
  final ep = Platform.environment['EP'] ?? '101';
  final dyn = ['Minecraft$ep', 'UI', 'Menu', 'JesseMale', 'JesseMale$ep', 'JesseMaleChores$ep'];
  // Our current VFS for the same profile.
  final vfs = GameVfs.mount(
    install,
    enabledSets: dyn.toSet(),
    tolerant: true,
    includeUnregistered: false,
  );
  final archiveByName = {
    for (final m in GameVfs.mount(install, tolerant: true).mounts) m.fileName.toLowerCase(): m,
  };
  // Shared setNames that matter for this profile.
  List<String> members(String s) => [for (final d in descs) if (d.setName == s) d.name];
  final jm = members('JesseMale'), j101 = members('JesseMale$ep'), jc = members('JesseMaleChores$ep');
  final combos = <List<String>>[];
  for (final a in perms(jm)) {
    for (final b in perms(j101)) {
      for (final c in perms(jc)) {
        final shared = {...jm, ...j101, ...jc};
        combos.add([...a, ...b, ...c, ...names.where((n) => !shared.contains(n))]);
      }
    }
  }
  stderr.writeln('combos: ${combos.length}');
  final orders = [for (final v in combos) exeOrder(descs, v, dyn)];
  // archive ids and per-order ranks
  final ids = <String, int>{};
  for (final o in orders) {
    for (final (a, _) in o) {
      ids.putIfAbsent(a.toLowerCase(), () => ids.length);
    }
  }
  final idName = {for (final e in ids.entries) e.value: e.key};
  final ranks = <Int32List>[];
  final vias = <Map<int, String>>[];
  for (final o in orders) {
    final r = Int32List(ids.length)..fillRange(0, ids.length, 1 << 30);
    final v = <int, String>{};
    for (final (i, (a, via)) in o.indexed) {
      final id = ids[a.toLowerCase()]!;
      if (r[id] > i) {
        r[id] = i;
        v[id] = via;
      }
    }
    ranks.add(r);
    vias.add(v);
  }
  // archives whose rank changes between orders
  final variable = <int>{};
  for (var id = 0; id < ids.length; id++) {
    final r0 = ranks.first[id];
    if (ranks.any((r) => r[id] != r0)) variable.add(id);
  }
  stderr.writeln('archives in order: ${ids.length}, rank-variable: ${variable.length}: '
      '${variable.map((i) => idName[i]).join(', ')}');
  final contentCache = <String, String>{};
  String content(String archive, Tta4Entry e) => contentCache.putIfAbsent('${archive.toLowerCase()}|${e.nameCrc}', () {
    final m = archiveByName[archive.toLowerCase()]!;
    final s = m.archive.open(e);
    final b = s.read(0, s.length);
    s.close();
    return '${b.length}:${fnv(b).toRadixString(16)}';
  });
  final where = <int, List<(int, Tta4Entry)>>{};
  for (final e in ids.entries) {
    final m = archiveByName[e.key];
    if (m == null) continue;
    for (final x in m.archive.entries) {
      (where[x.nameCrc] ??= []).add((e.value, x));
    }
  }
  final out = StringBuffer('name\tcurrent_vfs\texe_winners(description/archive=size:fnv:share)\tverdict\n');
  var nVary = 0, nDiffDet = 0, nSame = 0, nCurInPossible = 0, nDiffArchiveSameContent = 0;
  final only = args.length > 1 ? args.skip(1).map((s) => s.toLowerCase()).toSet() : null;
  for (final entry in where.entries) {
    final cands = entry.value;
    final name = cands.first.$2.name;
    if (only != null && !only.contains(name.toLowerCase())) continue;
    if (cands.length < 2 && only == null) continue;
    final hasVar = cands.any((c) => variable.contains(c.$1));
    final useOrders = hasVar ? ranks.length : 1;
    final winners = <String, int>{};
    final winArc = <String, Set<String>>{};
    for (var k = 0; k < useOrders; k++) {
      final r = ranks[k];
      var best = cands.first;
      for (final c in cands) {
        if (r[c.$1] < r[best.$1]) best = c;
      }
      final c = content(idName[best.$1]!, best.$2);
      winners[c] = (winners[c] ?? 0) + (hasVar ? 1 : ranks.length);
      (winArc[c] ??= {}).add('${vias[k][best.$1]}/${idName[best.$1]}');
    }
    final cur = vfs.resolve(name);
    final curC = cur == null ? 'none' : content(cur.mount.fileName, cur.entry);
    final verdict = winners.length > 1
        ? 'VARIES'
        : (winners.containsKey(curC) ? 'same' : 'DIFFERS');
    if (winners.length > 1) {
      nVary++;
      if (winners.containsKey(curC)) nCurInPossible++;
    } else if (verdict == 'same') {
      nSame++;
      final wa = winArc.values.first;
      if (cur != null && !wa.any((x) => x.endsWith('/${cur.mount.fileName.toLowerCase()}'))) nDiffArchiveSameContent++;
    } else {
      nDiffDet++;
    }
    if (verdict != 'same' || only != null) {
      out.writeln([
        name,
        '${cur?.mount.set?.name}/${cur?.mount.fileName}=$curC',
        [
          for (final w in winners.entries)
            '${winArc[w.key]!.join('|')}=${w.key}:${(100 * w.value / ranks.length).toStringAsFixed(1)}%',
        ].join('  '),
        verdict,
      ].join('\t'));
    }
  }
  // Policy: within each shared setName visit descriptions by descending priority.
  final policyVisit = <String>[];
  final emitted = <String>{};
  for (final n in names) {
    final d = descs.firstWhere((x) => x.name == n);
    if (!emitted.add(d.setName)) continue;
    final ms = descs.where((x) => x.setName == d.setName).toList()
      ..sort((x, y) => y.priority.compareTo(x.priority));
    policyVisit.addAll(ms.map((x) => x.name));
  }
  if (policyVisit.length != names.length) throw StateError('policy visit');
  // keep non-shared names in registration order: stable merge by first index of the set
  final pOrder = exeOrder(descs, policyVisit, dyn);
  final pRank = {for (final (i, (a, _)) in pOrder.indexed) a.toLowerCase(): i};
  var pSame = 0, pDiff = 0;
  final pOut = StringBuffer();
  for (final entry in where.entries) {
    final cands = entry.value;
    if (cands.length < 2) continue;
    final name = cands.first.$2.name;
    var best = cands.first;
    for (final c in cands) {
      if ((pRank[idName[c.$1]] ?? 1 << 30) < (pRank[idName[best.$1]] ?? 1 << 30)) best = c;
    }
    final w = content(idName[best.$1]!, best.$2);
    final cur = vfs.resolve(name);
    final curC = cur == null ? 'none' : content(cur.mount.fileName, cur.entry);
    if (w == curC) { pSame++; } else { pDiff++; pOut.writeln('$name\tcurrent=${cur?.mount.set?.name}\tpolicy=${idName[best.$1]}'); }
  }
  File('${args[0]}.policy_desc_priority.tsv').writeAsStringSync(pOut.toString());
  print('policy (desc priority within shared setName): same=$pSame differs=$pDiff');
  File(args[0]).writeAsStringSync(out.toString());
  print('files with >=2 copies in the Ep101-male search order: same=$nSame '
      '(of which different archive, same bytes: $nDiffArchiveSameContent) '
      'deterministic-but-differs=$nDiffDet varies=$nVary (current VFS among possible: $nCurInPossible)');
}
