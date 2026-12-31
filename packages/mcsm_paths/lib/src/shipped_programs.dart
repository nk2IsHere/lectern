import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../mcsm_paths.dart' show mcsmRoot;
import 'engine_tools.dart';
import 'list_slashed.dart';
import 'mod_program.dart';
import 'slashed.dart';
import 'slice_files.dart';

/// The libraries that a release brings for its own mods which are programs, in
/// `programs/` of its resources, one for each CPU of the release.
///
/// A library's name has the hash of the mod's kernel file and the CPU. It has
/// no part of the compiler, whose file changes with every signature of the app.
/// The release checks with [problems] that its compilers made them.
abstract final class ShippedPrograms {
  /// The folder of the libraries in a release's resources.
  static const folder = 'programs';

  /// The compiled mods that are parts of Lectern, in the order of their start.
  /// The Mods page has the others, which need no pointer.
  static const own = ['hdr', 'vibrant'];

  /// The folder of the mod [id] of [own] for the game folder [game], in `mods/`
  /// of [root] or of the running Lectern. Null when the mod does not run.
  ///
  /// The pointer `<id>.yml` of the game folder decides where there is one. It
  /// can turn the mod off, and one to another folder starts nothing, as a game
  /// folder can come from another computer. A game folder without the pointer,
  /// such as one that an older Lectern made, has the mod.
  static String? folderOf(String id, String game, {String? root}) {
    final lectern = root ?? mcsmRoot();
    if (lectern == null) return null;
    final mine = '${slashed(lectern)}/mods/$id', pointer = '$game/$id.yml';
    if (!File(pointer).existsSync()) {
      return Directory(mine).existsSync() ? mine : null;
    }
    final folder = SliceOverlays.pointedFolder(pointer);
    if (folder == null) return null;
    try {
      final there = Directory(folder).resolveSymbolicLinksSync();
      if (there == Directory(mine).resolveSymbolicLinksSync()) {
        return slashed(folder);
      }
    } on FileSystemException {
      // A folder that is gone.
    }
    return null;
  }

  // alloc-cold: once per recording and replay.
  /// The compiled mods that the game folder [game] has, those it points to and
  /// those of [own] without a pointer, each with its version and the hash of
  /// its program, as the header of a recording names them.
  static List<Map<String, String>> inUse(String game, {String? root}) {
    final d = Directory(game);
    if (!d.existsSync()) return const [];
    final folders = {
      for (final id in own)
        if (!File('$game/$id.yml').existsSync())
          id: ?folderOf(id, game, root: root),
      for (final e in listSlashed(d))
        if (e is File && e.path.endsWith('.yml'))
          baseNameOf(e.path).replaceFirst(RegExp(r'\.yml$'), ''):
              ?SliceOverlays.pointedFolder(e.path),
    };
    return [
      for (final id in folders.keys.toList()..sort())
        if (ModProgram.hashIn(folders[id]!) case final hash?)
          {
            'id': id,
            'version':
                '${SliceOverlays.metadataOf(folders[id]!)?['version'] ?? ''}',
            'program': hash.substring(0, 16),
          },
    ];
  }

  /// The place of the library of [kernel] in the release with the resources
  /// [root], for the CPU of the running program by default.
  static File of(String root, File kernel, {String? cpu}) {
    final hash = '${sha256.convert(kernel.readAsBytesSync())}'.substring(0, 32);
    final end = Platform.isMacOS ? 'dylib' : 'so';
    return File('$root/$folder/$hash-${cpu ?? EngineTools.cpu}.$end');
  }

  /// Returns what is wrong with the libraries of the release with the resources
  /// [root] and the compilers [tools]. Every compiled mod needs one for each
  /// compiler, made by a compiler of the same version for the same CPU.
  static List<String> problems(String root, EngineTools tools) {
    final out = <String>[], wanted = <String>{};
    final compilers = tools.compilers;
    if (compilers.isEmpty) out.add('${tools.folder} has no gen_snapshot');
    final mods = Directory('$root/mods');
    final kernels = [
      if (mods.existsSync())
        for (final d in mods.listSync().whereType<Directory>())
          if (File('${d.path}/program.dill') case final f when f.existsSync())
            f,
    ];
    for (final MapEntry(key: cpu, value: compiler) in compilers.entries) {
      final code = compiler.readAsBytesSync();
      for (final kernel in kernels) {
        final library = of(root, kernel, cpu: cpu);
        final name =
            '${kernel.parent.uri.pathSegments.reversed.skip(1).first} '
            'for $cpu';
        wanted.add(library.uri.pathSegments.last);
        if (!library.existsSync()) {
          out.add('$name: ${library.path} is missing');
          continue;
        }
        final made = _madeBy(library.readAsBytesSync());
        if (made == null) {
          out.add('$name: ${library.path} is no library of a program');
        } else if (_find(code, made.version) < 0) {
          out.add('$name: another version of the compiler made its library');
        } else if (!made.features.contains(cpu)) {
          out.add('$name: its library is for another CPU');
        }
      }
    }
    final libraries = Directory('$root/$folder');
    if (libraries.existsSync()) {
      for (final f in libraries.listSync()) {
        if (!wanted.contains(f.uri.pathSegments.last)) {
          out.add('${f.path} belongs to no mod');
        }
      }
    }
    return out;
  }

  /// The version and the features at the start of a compiled Dart program:
  /// `f5f5dcdc`, two numbers of 64 bits, 32 letters and a text with its end.
  static ({Uint8List version, List<String> features})? _madeBy(Uint8List of) {
    final at = _find(of, const [0xf5, 0xf5, 0xdc, 0xdc]);
    if (at < 0 || at + 52 > of.length) return null;
    final end = of.indexOf(0, at + 52);
    if (end < 0) return null;
    return (
      version: Uint8List.sublistView(of, at + 20, at + 52),
      features: latin1.decode(of.sublist(at + 52, end)).split(' '),
    );
  }

  static int _find(Uint8List text, List<int> of) {
    final last = text.length - of.length;
    for (var i = text.indexOf(of[0]); i >= 0 && i <= last;) {
      var k = 1;
      while (k < of.length && text[i + k] == of[k]) {
        k++;
      }
      if (k == of.length) return i;
      i = text.indexOf(of[0], i + 1);
    }
    return -1;
  }
}
