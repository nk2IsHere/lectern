import 'dart:convert';
import 'dart:isolate';
import 'package:mcsm_tool/src/catalog.dart';
import 'package:mcsm_tool/src/util.dart';
import 'package:telltale/telltale.dart';

Future<void> main(List<String> args) async {
  final dir = args[0];
  final sw = Stopwatch()..start();
  void lap(String what) { print('${sw.elapsedMilliseconds.toString().padLeft(7)} ms  $what'); }
  final inst = GameInstall.open(dir);
  SymbolTable.fromExecutable(inst.readExecutable()); lap('symbols');
  final vfs = GameVfs.mount(inst); lap('mount');
  final archives = inst.archivePaths();
  final scanned = await runPool(archives, 12, (String p) => Isolate.run(() => scanArchiveAt(dir, p)));
  lap('scan (${scanned.fold<int>(0, (n, l) => n + l.length)} files)');
  var n = 0;
  for (final l in scanned) { for (final f in l) { if (vfs.resolve(f.name) != null) n++; } }
  lap('resolve $n');
  final r = await buildCatalog(dir, jobs: 12); lap('buildCatalog total');
  final sb = StringBuffer(); for (final rec in r.records) { sb.writeln(jsonEncode(rec)); } lap('jsonl ${sb.length}');
}
