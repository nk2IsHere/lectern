// Writes every winning dlog of an install as a flow (dlogToFlow), one file
// per dlog, and counts flowNotes by kind; two runs' outputs diff to show a
// converter change leaves flows as they were.
//
//   cd tools/mcsm && dart run ../../research/2026-11-03/s2a2/flow_sweep.dart \
//       <install> <out dir>
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final inst = GameInstall.open(args[0]);
  final reg = MetaTypeRegistry.of(inst.profile);
  final vfs = GameVfs.mount(inst, tolerant: true);
  final names = [for (final c in vfs.allCopies()) c.first.name];
  final symbols = MapSymbolNames([
    ...names,
    ...SymbolTable.fromExecutable(inst.readExecutable()).names,
  ]);
  final notes = <String, int>{};
  var n = 0;
  for (final name in names.where((x) => x.toLowerCase().endsWith('.dlog'))) {
    final f = MetaFile.parse(vfs.resolve(name)!.open(), reg);
    final root =
        (metaFileToJson(f, names: fileSymbolNames(f, symbols)) as Map)['root'];
    final doc = dlogToFlow(
      jsonDecode(jsonEncode(root)) as Map<String, Object?>,
    );
    File('${args[1]}/$name.flow.json')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(const JsonEncoder.withIndent(' ').convert(doc));
    for (final p in flowNotes(doc)) {
      final kind = p.replaceAll(RegExp(r'[0-9a-f]{16}|#?\w+\.\w+'), '…');
      notes.update(kind, (v) => v + 1, ifAbsent: () => 1);
    }
    n++;
  }
  vfs.close();
  print('$n flows');
  notes.forEach((k, v) => print('  $v× $k'));
}
