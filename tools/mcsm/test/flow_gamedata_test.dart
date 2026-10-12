@Tags(['gamedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:mcsm_flow/mcsm_flow.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

String? _s1() {
  final path = Platform.environment['MCSM_S1'] ?? '../../s1';
  return Directory('$path/Archives').existsSync() ? path : null;
}

void main() {
  final dir = _s1();

  test(
    'every S1 dlog converts to a flow and back to its mirror; links sound',
    () {
      final inst = GameInstall.open(dir!);
      final vfs = GameVfs.mount(inst, tolerant: true);
      addTearDown(vfs.close);
      final names = [for (final c in vfs.allCopies()) c.first.name];
      final recordNames = MapSymbolNames([
        ...names,
        ...SymbolTable.fromExecutable(inst.readExecutable()).names,
      ]);
      final dlogs =
          names.where((n) => n.toLowerCase().endsWith('.dlog')).toList()
            ..sort();
      final census = <String, int>{};
      final failures = <String>[];
      final notes = <String>[];
      for (final n in dlogs) {
        final c = vfs.resolve(n)!;
        final f = MetaFile.parse(c.open(), MetaTypeRegistry.s1);
        final root =
            (metaFileToJson(f, names: fileSymbolNames(f, recordNames))
                    as Map)['root']
                as Map<String, Object?>;
        final mirror = jsonDecode(jsonEncode(root)) as Map<String, Object?>;
        final FlowDoc doc;
        try {
          doc = dlogToFlow(mirror);
        } on ConversionError catch (e) {
          failures.add('$n: $e');
          continue;
        }
        for (final k in doc.nodes) {
          census.update(k.kind.json, (v) => v + 1, ifAbsent: () => 1);
        }
        final reread = FlowDoc.fromJson(
          jsonDecode(jsonEncode(doc.toJson())) as Map<String, Object?>,
        );
        if (jsonEncode(stripMirrorNames(flowToDlogMirror(reread))) !=
            jsonEncode(stripMirrorNames(mirror))) {
          // Key order differs between the two; compare structurally to name the file.
          if (!_deepEquals(
            stripMirrorNames(flowToDlogMirror(reread)),
            stripMirrorNames(mirror),
          )) {
            failures.add('$n: the inverse differs from the mirror');
          }
        }
        for (final p in validateFlow(doc)) {
          failures.add('$n: $p');
        }
        for (final p in flowNotes(doc)) {
          notes.add('$n: $p');
        }
      }
      // ignore: avoid_print
      print('${dlogs.length} dlogs; census $census; ${notes.length} notes');
      expect(failures, isEmpty);
      // Source-data quirks the exe runs as they are: 65 children with a stale
      // mParent (copied nodes), 5 by-name Jumps to deleted names.
      expect(notes.where((n) => n.contains('has parent')), hasLength(65));
      expect(notes.where((n) => n.contains('jump by name')), hasLength(5));
      expect(dlogs, hasLength(121));
      expect(census, {
        'exchange': 9545,
        'start': 4650,
        'logic': 3703,
        'jump': 2698,
        'script': 2568,
        'idle': 1714,
        'text': 1482,
        'conditional': 1406,
        'notes': 1140,
        'wait': 1059,
        'choices': 959,
        'marker': 552,
        'sequence': 181,
        'exit': 66,
        'chore': 27,
        'parallel': 2,
      });
    },
    skip: dir == null ? 'no S1 install (set MCSM_S1)' : false,
  );
}

bool _deepEquals(Object? a, Object? b) {
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final k in a.keys) {
      if (!b.containsKey(k) || !_deepEquals(a[k], b[k])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}
