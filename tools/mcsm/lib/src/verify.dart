import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:telltale/telltale.dart';

class ArchiveReport {
  ArchiveReport(
    this.archive,
    this.kind,
    this.chunks,
    this.entries,
    this.problems,
    this.kinds,
  );
  final String archive, kind;
  final int chunks, entries;
  final List<String> problems;
  final Map<String, int> kinds;
  bool get ok => problems.isEmpty;
}

/// Full self-check of one archive (runs inside an isolate; returns plain data).
ArchiveReport verifyArchiveAt(
  String installDir,
  String archivePath, {
  GameProfile? season,
}) {
  final inst = openInstallOf(installDir, season);
  final problems = <String>[];
  final kinds = <String, int>{};
  var kind = '?', chunks = 0, entries = 0;
  ContainerStream? c;
  try {
    c = openContainer(
      FileByteSource.open(archivePath),
      decrypt: inst.cipher.decrypt,
    );
    kind = c.kind.name;
    chunks = c.chunkCount;
    c.verifyAllChunks();
    final a = Tta4Archive.parse(c);
    entries = a.entries.length;
    problems.addAll(a.checkIntegrity());
    final byOffset = [...a.entries]
      ..sort((x, y) => x.offset.compareTo(y.offset));
    for (final e in byOffset) {
      try {
        final src = a.open(e);
        final k = sniff(
          src.read(0, e.size < sniffHeadLength ? e.size : sniffHeadLength),
        );
        kinds.update(k, (n) => n + 1, ifAbsent: () => 1);
        if (k.startsWith('lua:')) {
          final d = decodeLua(src.read(0, e.size), inst.cipher, source: e.name);
          if (d.form == LuaForm.bytecode) {
            LuaChunk.parse(d.bytes, source: e.name);
          }
        } else if (k == 'meta:MSV5' || k == 'meta:MSV6') {
          parseMetaHeader(src);
        } else if (k.startsWith('ttarch2:')) {
          openContainer(src, decrypt: inst.cipher.decrypt).verifyAllChunks();
        }
      } on TelltaleFormatError catch (err) {
        problems.add('${e.name}: ${err.message}');
      }
    }
  } on TelltaleFormatError catch (err) {
    problems.add(err.toString());
  } finally {
    c?.close();
  }
  return ArchiveReport(
    baseName(archivePath),
    kind,
    chunks,
    entries,
    problems,
    kinds,
  );
}

/// Loose `Archives/*.lua`: every file decodes, every resource descriptor parses.
List<String> verifyLooseLua(String installDir, {GameProfile? season}) {
  final inst = openInstallOf(installDir, season);
  final problems = <String>[];
  for (final p in inst.luaPaths()) {
    try {
      final bytes = inst.readFile(p);
      decodeLua(bytes, inst.cipher, source: baseName(p));
      if (baseName(p).toLowerCase().startsWith('_resdesc_')) {
        readResdesc(bytes, inst.cipher, descriptor: baseName(p));
      }
    } on TelltaleFormatError catch (e) {
      problems.add('${baseName(p)}: ${e.message}');
    }
  }
  return problems;
}
