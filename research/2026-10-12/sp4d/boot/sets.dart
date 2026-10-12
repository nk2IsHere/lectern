import 'dart:io';
import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final install = GameInstall.open(args[0]);
  final out = StringBuffer();
  for (final p in install.resdescPaths()) {
    for (final s in readResdesc(install.readFile(p), install.cipher, descriptor: p.split('/').last)) {
      out.writeln([s.descriptor, s.name, s.setName, s.logicalName, s.logicalDestination, s.priority, s.enableMode.name, s.descriptionPriority, s.archives.join(',')].join('\t'));
    }
  }
  File(args[1]).writeAsStringSync(out.toString());
  // all files: name -> list of sets containing it
  final vfs = GameVfs.mount(install, tolerant: true);
  final o2 = StringBuffer();
  for (final m in vfs.mounts) {
    for (final e in m.archive.entries) {
      o2.writeln('${e.name}\t${m.set?.setName ?? "-"}\t${m.set?.name ?? "-"}');
    }
  }
  File(args[2]).writeAsStringSync(o2.toString());
}
