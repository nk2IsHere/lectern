import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'list_slashed.dart';
import 'player_mods.dart';
import 'slashed.dart';
import 'slice_files.dart';

/// A texture of a player's mod, the file `textures/<stem>.png` or `.ktx2` of
/// the mod's folder or of its folder for one season or episode.
typedef ModTexture = ({
  /// The season or episode whose folder of the mod holds the file, empty for
  /// the mod's own `textures/`.
  String scope,
  String stem,

  /// The file's path in the mod's folder.
  String rel,
  File file,
});

/// The textures of a player's mod in the form that the GPU reads. `mcsm mods
/// prepare` makes them in [PlayerMod.prepared] with a [record].
abstract final class ModTextures {
  /// The file beside the prepared textures with [stampOf] and the files that
  /// were left out.
  static const record = 'prepared.json';

  /// The file beside each prepared `textures/` with the width, the height,
  /// the Vulkan format and the mip levels of every texture by its name. A
  /// session reads it and not the head of each texture.
  static const forms = 'forms.json';

  /// The number of the form of the prepared files. A change makes every
  /// player's mod prepare again.
  static const _form = 2;

  /// The textures of [m], those of the folders for one season or episode
  /// first. A KTX2 file wins over a PNG of the same name.
  static List<ModTexture> of(PlayerMod m) => [
    for (final (name, dir) in [
      for (final (name, e) in _entries(m.dir))
        if (e is Directory && name.toLowerCase() != _textures) (name, e),
      ('', Directory(m.dir)),
    ])
      for (final (folder, e) in _entries(dir.path))
        if (e is Directory && folder.toLowerCase() == _textures)
          ..._files(name, '${name.isEmpty ? '' : '$name/'}$folder', e),
  ];

  static const _textures = 'textures';

  static Iterable<ModTexture> _files(String scope, String at, Directory d) {
    final out = <String, ModTexture>{};
    for (final ext in const ['.ktx2', '.png']) {
      for (final (name, e) in _entries(d.path)) {
        if (e is! File || !name.toLowerCase().endsWith(ext)) continue;
        final stem = name.substring(0, name.length - ext.length);
        out[stem.toLowerCase()] ??= (
          scope: scope.toLowerCase(),
          stem: stem,
          rel: '$at/$name',
          file: e,
        );
      }
    }
    return out.values;
  }

  static List<(String, FileSystemEntity)> _entries(String dir) => [
    for (final e in listSlashed(
      Directory(dir),
      followLinks: false,
    )..sort((a, b) => a.path.compareTo(b.path)))
      if (e is! Link) (baseNameOf(e.path), e),
  ];

  /// The overlays of the game folder [game] that belong to the season or
  /// episode [name]: `on` has [name] itself, first, and the overlays that
  /// depend on it, `beneath` those that [name] depends on, nearest first.
  static ({List<String> on, List<String> beneath}) overlaysOf(
    String game,
    String name,
  ) {
    final own = '$game/$name';
    if (!_overlay(own)) return (on: const [], beneath: const []);
    return (
      on: [
        name,
        for (final (other, e) in _entries(game))
          if (other != name && !other.contains('.') && e is Directory)
            if (_overlay(e.path) &&
                SliceOverlays.of(e.path).stackNames.contains(name))
              other,
      ],
      beneath: [
        for (final n in SliceOverlays.of(own).stackNames)
          if (n != name) n,
      ],
    );
  }

  static bool _overlay(String dir) =>
      File('$dir/${SliceOverlays.metadataFile}').existsSync();

  /// A hash of the textures of [m] by name, size and time, and of the
  /// overlays of the game folder [game] that they apply to.
  static String stampOf(PlayerMod m, String game) {
    final lines = [
      '$_form',
      for (final d in m.dependencies) ...overlaysOf(game, d).on,
      for (final t in of(m))
        if (t.file.statSync() case final s)
          '${t.rel} ${s.size} ${s.modified.microsecondsSinceEpoch}',
    ];
    return '${sha256.convert(utf8.encode(lines.join('\n')))}';
  }

  // alloc-cold: once per change of the mods.
  /// Whether [m] has textures that `mcsm mods prepare` has not made for the
  /// game folder [game]. It reads the description of every overlay there.
  static bool wanted(PlayerMod m, String game) {
    if (m.problem != null || of(m).isEmpty) return false;
    return _record(m)?['stamp'] != stampOf(m, game);
  }

  // alloc-cold: once per open of the Mods page.
  /// The files of [m] that were left out when it was prepared, each with its
  /// reason in plain words.
  static Map<String, String> leftOut(PlayerMod m) => switch (_record(m)) {
    {'left': final Map left} => {
      for (final MapEntry(:key, :value) in left.entries) '$key': '$value',
    },
    _ => const {},
  };

  static Map<Object?, Object?>? _record(PlayerMod m) {
    try {
      final j = jsonDecode(File('${m.prepared}/$record').readAsStringSync());
      return j is Map ? j : null;
    } on Exception {
      return null;
    }
  }
}
