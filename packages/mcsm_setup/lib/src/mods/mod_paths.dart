import 'package:mcsm_paths/mcsm_paths.dart';

/// The reason that an installer refuses a mod, in plain words.
final class ModRefused implements Exception {
  const ModRefused(this.reason);
  final String reason;
  @override
  String toString() => reason;
}

/// The extensions of the files that a player's mod may hold.
const playerModKinds = {
  '.yml', '.lua', '.rfwtxt', '.png', '.ktx2', '.md', '.txt', '.json', //
};

/// The most bytes that a mod may have unpacked.
const playerModMaxBytes = 8 << 30;

/// The most bytes of one file, a picture or a text.
const playerModMaxPicture = 512 << 20, playerModMaxText = 32 << 20;

/// The most bytes of a compiled mod's program or of its shaders.
const playerModMaxProgram = 64 << 20;

/// Whether [path] is the program of a compiled mod or holds its shaders.
bool isProgramFile(String path) =>
    path == ModProgram.file ||
    path.startsWith('shaders/bundle/') && path.endsWith('.shaderbundle.gz');

/// Whether [path] belongs to the source of a compiled mod, which its author's
/// folder has beside the finished files. It stays out of the installed mod.
bool isProgramSource(String path) => path.startsWith('${ModProgram.source}/');

const _meshes = {'.glb', '.gltf', '.fbx', '.obj', '.d3dmesh'};
const _sounds = {'.wav', '.ogg', '.mp3', '.flac', '.fsb', '.bank'};
const _animations = {'.anm', '.chore', '.skl'};
const _code = {
  '.dart', '.dll', '.so', '.dylib', '.exe', '.bat', '.cmd', '.sh', '.ps1', //
  '.py', '.js', '.wasm', '.luac',
};

String extensionOf(String path) {
  final name = baseNameOf(path);
  final dot = name.lastIndexOf('.');
  return dot < 0 ? '' : name.substring(dot).toLowerCase();
}

/// Whether [path] belongs to the operating system or to an author's tools,
/// such as `.DS_Store`, `__MACOSX/` or `.git/`, and stays out of the mod.
bool isStrayPath(String path) => path
    .split('/')
    .any(
      (p) =>
          p.startsWith('.') && p != '.' && p != '..' ||
          p == '__MACOSX' ||
          p.toLowerCase() == 'thumbs.db' ||
          p.toLowerCase() == 'desktop.ini',
    );

final _reserved = RegExp(
  r'^(con|prn|aux|nul|com[0-9]|lpt[0-9])(\..*)?$',
  caseSensitive: false,
);

/// Throws a [ModRefused] for a path that leaves the mod's folder or that an
/// operating system reads in another way.
void checkModPath(String path) {
  Never refuse(String what) =>
      throw ModRefused('The path "${_shown(path)}" $what.');
  if (path.contains(r'\')) {
    refuse(r'has a "\". Make the zip again with "/" between folders');
  }
  if (path.startsWith('/') || RegExp('^[A-Za-z]:').hasMatch(path)) {
    refuse("leaves the mod's folder");
  }
  for (final part in path.split('/')) {
    if (part == '..') refuse("leaves the mod's folder");
    if (part.isEmpty || part == '.') refuse('has an empty part');
    if (part.length > 200) refuse('is too long');
    if (part.contains(RegExp(r'[\x00-\x1f\x7f:*?"<>|\ufffd]')) ||
        part.endsWith('.') ||
        part.endsWith(' ') ||
        _reserved.hasMatch(part)) {
      refuse('has a name that does not work on every system');
    }
  }
}

String _shown(String path) {
  final p = path.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), '?');
  return p.length > 120 ? '${p.substring(0, 120)}…' : p;
}

/// Throws a [ModRefused] when a mod may not hold the file [path] of [size]
/// bytes.
void checkModFile(String path, int size) {
  final ext = extensionOf(path);
  final file = _shown(path);
  if (isProgramFile(path)) {
    if (size > playerModMaxProgram) {
      throw ModRefused(
        'The file $file is larger than ${playerModMaxProgram >> 20} MB.',
      );
    }
    return;
  }
  if (!playerModKinds.contains(ext) && path != 'LICENSE') {
    final what = _meshes.contains(ext)
        ? 'is a mesh. Mods cannot replace meshes yet'
        : _sounds.contains(ext)
        ? 'is a sound. Mods cannot replace sounds yet'
        : _animations.contains(ext)
        ? 'is an animation. Mods cannot replace animations yet'
        : _code.contains(ext)
        ? 'is code. A mod holds Lua source or a ${ModProgram.file} that mcsm '
              'mods build made'
        : 'is no file of a mod. A mod holds ${playerModKinds.join(', ')} '
              'files';
    throw ModRefused('The file $file $what.');
  }
  if (!path.contains('/') && declarationSubjects.containsKey(path)) {
    throw ModRefused(
      'The file $file declares new content for the game. Mods cannot add '
      'episodes or seasons yet.',
    );
  }
  final most = ext == '.png' || ext == '.ktx2'
      ? playerModMaxPicture
      : playerModMaxText;
  if (size > most) {
    throw ModRefused('The file $file is larger than ${most >> 20} MB.');
  }
}

/// Collects the files of a mod and throws a [ModRefused] for two paths that
/// are the same or differ only in case.
final class ModPathSet {
  final _seen = <String, String>{};
  final _files = <String>{};

  void add(String path) {
    if (!_files.add(path)) {
      throw ModRefused('The file ${_shown(path)} is there twice.');
    }
    // The folders count too, as `Scripts/a.lua` beside `scripts/b.lua`
    // makes two folders on Linux and one elsewhere.
    for (var cut = path.indexOf('/'); ; cut = path.indexOf('/', cut + 1)) {
      final part = cut < 0 ? path : path.substring(0, cut);
      final had = _seen[part.toLowerCase()] ??= part;
      if (had != part) {
        throw ModRefused(
          'The names "${_shown(had)}" and "${_shown(part)}" differ only in '
          'upper and lower case.',
        );
      }
      if (cut < 0) return;
    }
  }
}
