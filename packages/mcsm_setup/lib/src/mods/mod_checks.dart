import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_lua/prismarine_lua.dart';
import 'package:prismarine_lua_native/prismarine_lua_native.dart';

import 'mod_paths.dart';

/// Checks the text of the screen file [path] of a mod. Returns its mistake in
/// plain words or null.
typedef ModScreenCheck = String? Function(String path, String text);

/// The largest side of a mod's texture.
const playerModMaxTexture = 4096;

/// Checks the bytes of the mod's file [path]. Throws a [ModRefused].
void checkModContent(String path, Uint8List bytes, ModScreenCheck? screen) {
  switch (extensionOf(path)) {
    case '.lua':
      _checkLua(path, bytes);
    case '.rfwtxt':
      if (screen == null) return;
      if (screen(path, _utf8(path, bytes)) case final mistake?) {
        throw ModRefused('The screen $path does not read. $mistake');
      }
    case '.png':
      _checkPicture(path, bytes, _pngSize(bytes));
    case '.ktx2':
      _checkPicture(path, bytes, _ktx2Size(bytes));
    case '.yml' when baseNameOf(path) == PlayerMods.choresFile:
      try {
        readModChores(_utf8(path, bytes), mod: '');
      } on ModChoresError catch (e) {
        throw ModRefused(e.message);
      }
    case '.yml' when baseNameOf(path) == PlayerMods.borrowFile:
      try {
        readModBorrows(_utf8(path, bytes));
      } on ModBorrowsError catch (e) {
        throw ModRefused(e.message);
      }
    case '.yml' when baseNameOf(path) == PlayerMods.restoreFile:
      try {
        readModRestores(_utf8(path, bytes));
      } on ModRestoresError catch (e) {
        throw ModRefused(e.message);
      }
    case '.yml' when baseNameOf(path) == PlayerMods.mouthsFile:
      try {
        readModMouths(_utf8(path, bytes));
      } on ModMouthsError catch (e) {
        throw ModRefused(e.message);
      }
  }
}

String _utf8(String path, Uint8List bytes) {
  try {
    if (!bytes.contains(0)) return utf8.decode(bytes);
  } on FormatException {
    // The refusal below.
  }
  throw ModRefused('The file $path is not text in UTF-8.');
}

void _checkLua(String path, Uint8List bytes) {
  if (bytes.isNotEmpty && bytes[0] == 0x1b) {
    throw ModRefused(
      'The file $path is compiled Lua. A mod holds the Lua source.',
    );
  }
  if (bytes.contains(0)) throw ModRefused('The file $path is not text.');
  // Lua reads bytes, one code unit each.
  final text = String.fromCharCodes(bytes);
  try {
    const NativeLuaCompiler(
      mode: LuaNumberMode.float32,
    ).compile(text, '@$path');
  } on LuaLoadError catch (e) {
    throw ModRefused('The Lua file does not compile. ${e.message}');
  }
}

typedef _Size = ({int width, int height});

void _checkPicture(String path, Uint8List bytes, _Size? size) {
  if (size == null) {
    throw ModRefused('The picture $path is damaged or of another format.');
  }
  if (size.width < 1 ||
      size.height < 1 ||
      size.width > playerModMaxTexture ||
      size.height > playerModMaxTexture) {
    throw ModRefused(
      'The picture $path is ${size.width}×${size.height}. The largest size '
      'is $playerModMaxTexture×$playerModMaxTexture.',
    );
  }
}

bool _starts(Uint8List b, List<int> with_) {
  if (b.length < with_.length) return false;
  for (var i = 0; i < with_.length; i++) {
    if (b[i] != with_[i]) return false;
  }
  return true;
}

_Size? _pngSize(Uint8List b) {
  if (b.length < 33 ||
      !_starts(b, const [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])) {
    return null;
  }
  final d = ByteData.sublistView(b);
  // The first chunk is IHDR with the size.
  if (d.getUint32(12) != 0x49484452) return null;
  return (width: d.getUint32(16), height: d.getUint32(20));
}

_Size? _ktx2Size(Uint8List b) {
  const id = [
    0xab, 0x4b, 0x54, 0x58, 0x20, 0x32, 0x30, 0xbb, 0x0d, 0x0a, 0x1a, 0x0a, //
  ];
  if (b.length < 80 || !_starts(b, id)) return null;
  final d = ByteData.sublistView(b);
  return (
    width: d.getUint32(20, Endian.little),
    height: d.getUint32(24, Endian.little),
  );
}

/// Checks the mod in the folder [dir] against the game folder [game]: each
/// module file needs its shipped script. Returns warnings, such as the
/// textures whose names the game does not have.
List<String> checkModAgainstGame(PlayerMod mod, String dir, String game) {
  final deps = [
    for (final d in mod.dependencies)
      if (_overlay(game, d)) d,
  ];
  if (deps.isEmpty) {
    return [
      'It is for ${mod.dependencies.join(', ')}, which the converted game '
          'does not have. The mod stays without effect until then.',
    ];
  }
  final warnings = <String>[];
  // A folder of the mod for one season or episode, then the mod's own.
  final parts = [
    for (final e in _names(Directory(dir)).entries)
      if (e.value is Directory && _overlay(game, e.key)) (e.key, [e.key]),
    ('', deps),
  ];
  final unknown = <String>[];
  for (final (part, overlays) in parts) {
    final at = part.isEmpty ? '' : '$part/';
    final scripts = _names(_folder('$dir/$at', 'scripts'));
    Set<String>? shipped;
    for (final e in scripts.entries) {
      if (e.value is! File || extensionOf(e.key) != '.lua') continue;
      final module = e.key.substring(0, e.key.length - 4).toLowerCase();
      shipped ??= _scriptNames(game, overlays);
      if (!shipped.contains(module)) {
        throw ModRefused(
          'The file ${at}scripts/${e.key} belongs to no script of the game. '
          'A file in scripts/ has the name of the script that it changes.',
        );
      }
    }
    if (File('$dir/$at${PlayerMods.choresFile}') case final f
        when f.existsSync()) {
      final known = _choreNames(game, overlays);
      final gone = {
        for (final c in readModChores(f.readAsStringSync(), mod: mod.id))
          if (c.file.endsWith('.chore') && !known.contains(c.file)) c.file,
      };
      if (gone.isNotEmpty) {
        warnings.add('The game has no chore ${gone.take(3).join(', ')}.');
      }
    }
    final textures = [
      for (final e in _names(_folder('$dir/$at', 'textures')).entries)
        if (e.value is File) e.key,
    ];
    if (textures.isEmpty) continue;
    final known = _textureNames(game, overlays);
    for (final t in textures) {
      if (!const {'.png', '.ktx2'}.contains(extensionOf(t))) continue;
      final stem = t.substring(0, t.lastIndexOf('.'));
      if (!known.contains(stem.toLowerCase())) {
        unknown.add('${at}textures/$t');
      }
    }
  }
  if (unknown.isNotEmpty) {
    final first = unknown.take(3).join(', ');
    warnings.add(
      unknown.length == 1
          ? 'The game has no texture for $first.'
          : 'The game has no textures for ${unknown.length} files: $first'
                '${unknown.length > 3 ? ', …' : '.'}',
    );
  }
  return warnings;
}

bool _overlay(String game, String name) =>
    PlayerMods.idForm.hasMatch(name.toLowerCase()) &&
    File('$game/$name/${SliceOverlays.metadataFile}').existsSync();

/// The names of the scripts that [overlays] of the game and those beneath
/// them hold, in lower case. The case of a mod's file does not count, as in
/// a session.
Set<String> _scriptNames(String game, List<String> overlays) => {
  for (final d in {for (final o in overlays) ..._stack(game, o)})
    for (final e in overlayEntries(d, 'scripts'))
      if (baseNameOf(e.rel) case final n
          when n.endsWith('.luac') || n.endsWith('.lua'))
        n.substring(0, n.lastIndexOf('.')).toLowerCase(),
};

/// The entries of [d] by name, sorted.
Map<String, FileSystemEntity> _names(Directory? d) => {
  if (d != null && d.existsSync())
    for (final e in listSlashed(d)..sort((a, b) => a.path.compareTo(b.path)))
      baseNameOf(e.path): e,
};

/// The folder [name] in [dir] without regard to case.
Directory? _folder(String dir, String name) => _names(Directory(dir)).entries
    .where((e) => e.key.toLowerCase() == name && e.value is Directory)
    .map((e) => e.value as Directory)
    .firstOrNull;

/// The overlay [name] of [game] and the overlays beneath it.
Iterable<String> _stack(String game, String name) {
  final out = <String>{};
  void walk(String n) {
    final dir = '$game/$n';
    if (!out.add(dir)) return;
    SliceOverlays.dependenciesOf(SliceOverlays.metadataOf(dir)).forEach(walk);
  }

  walk(name);
  return out;
}

/// The lower-cased names of the chores in [overlays] of [game], in the
/// overlays beneath them and in the episodes on them.
Set<String> _choreNames(String game, List<String> overlays) => {
  for (final d in _around(game, overlays))
    for (final e in overlayEntries(d, 'json/chore'))
      if (baseNameOf(e.rel) case final n when n.endsWith('.json'))
        n.substring(0, n.length - 5).toLowerCase(),
};

/// The lower-cased names without extension of the textures in [overlays] of
/// [game], in the overlays beneath them and in the episodes on them.
Set<String> _textureNames(String game, List<String> overlays) => {
  for (final d in _around(game, overlays))
    for (final e in overlayEntries(d, 'textures'))
      if (baseNameOf(e.rel) case final n when n.contains('.'))
        n.substring(0, n.lastIndexOf('.')).toLowerCase(),
};

/// The folders of [overlays] of [game], of the overlays beneath them and of
/// the episodes on them.
Set<String> _around(String game, List<String> overlays) {
  final dirs = {for (final o in overlays) ..._stack(game, o)};
  for (final e in listSlashed(Directory(game))) {
    if (e is! Directory || dirs.contains(e.path)) continue;
    final name = baseNameOf(e.path);
    if (!_overlay(game, name)) continue;
    if (_stack(game, name).any((d) => overlays.contains(baseNameOf(d)))) {
      dirs.add(e.path);
    }
  }
  return dirs;
}
