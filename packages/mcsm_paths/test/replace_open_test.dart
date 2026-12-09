import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_paths/src/replace_file.dart' show beforeReplace;
import 'package:prismarine_archive/prismarine_archive.dart';
import 'package:test/test.dart';

/// The paths of the files that this process holds open, read from its file
/// descriptors. Null on Windows, which has no such listing.
Set<String>? _openFiles() {
  if (Platform.isLinux) {
    return {
      // A listing that follows links gives the descriptor of a file as a
      // File and not as a Link.
      for (final l in Directory('/proc/self/fd').listSync(followLinks: false))
        if (l is Link) _resolved(l),
    }.whereType<String>().toSet();
  }
  if (!Platform.isMacOS) return null;
  final buf = calloc<Uint8>(1024);
  try {
    final out = <String>{};
    for (var fd = 0; fd < 4096; fd++) {
      // F_GETPATH on macOS.
      if (_fcntl(fd, 50, buf) != 0) continue;
      out.add(buf.cast<Utf8>().toDartString());
    }
    return out;
  } finally {
    calloc.free(buf);
  }
}

String? _resolved(Link l) {
  try {
    return l.targetSync();
  } on FileSystemException {
    return null;
  }
}

final _fcntl = DynamicLibrary.process()
    .lookupFunction<
      Int32 Function(Int32, Int32, VarArgs<(Pointer<Uint8>,)>),
      int Function(int, int, Pointer<Uint8>)
    >('fcntl');

/// The real path of [path], as a file descriptor's listing gives it.
String _real(String path) => File(path).resolveSymbolicLinksSync();

void main() {
  late String dir;
  setUp(() {
    dir = slashed(Directory.systemTemp.createTempSync('replace').path);
    addTearDown(() {
      beforeReplace = null;
      PackedLayer.forgetAll();
      Directory(dir).deleteSync(recursive: true);
    });
  });

  void write(String rel, String text) => (File(
    '$dir/ep101/$rel',
  )..parent.createSync(recursive: true)).writeAsStringSync(text);

  test('a pack closes the old archives that this isolate holds before it '
      'replaces them', () {
    write('metadata.yml', '# ep101\n');
    write('textures/a.png', 'a');
    write('cooked/agents.json', '{"v": 0}');
    packOverlay('$dir/ep101');
    // A cook reads the slice through its layer, which keeps both archives
    // open, then writes a cooked file again.
    expect(
      sliceGameFile('$dir/ep101', 'cooked/agents.json')!.readAsString(),
      '{"v": 0}',
    );
    expect(sliceGameFile('$dir/ep101', 'textures/a.png'), isNotNull);
    write('cooked/agents.json', '{"v": 1}');
    final held = <String>[];
    beforeReplace = (to) {
      final open = _openFiles();
      if (open == null) return;
      if (open.contains(_real(to))) held.add(to);
    };
    final opened = _openFiles();
    if (opened != null) {
      expect(opened, contains(_real(PackedLayer.cookedPath('$dir/ep101'))));
    }
    packOverlay('$dir/ep101', check: true);
    expect(held, isEmpty, reason: 'archives open while replaced');
    expect(
      sliceGameFile('$dir/ep101', 'cooked/agents.json')!.readAsString(),
      '{"v": 1}',
    );
    expect(File('$dir/ep101/cooked.zip.pack').existsSync(), isFalse);
  });

  test('a file that a reader holds open is replaced and the reader keeps '
      'the old file', () {
    final zip = '$dir/a.zip';
    ArchiveWriter(zip)
      ..addBytes('x.txt', utf8.encode('old'), time: 0)
      ..finish();
    final reader = Archive.open(zip);
    addTearDown(reader.close);
    ArchiveWriter('$zip.pack')
      ..addBytes('x.txt', utf8.encode('newer'), time: 0)
      ..finish();
    replaceFile('$zip.pack', zip);
    expect(utf8.decode(reader.read(0)), 'old');
    final again = Archive.open(zip);
    addTearDown(again.close);
    expect(utf8.decode(again.read(0)), 'newer');
    expect(File('$zip.pack').existsSync(), isFalse);
  });
}
