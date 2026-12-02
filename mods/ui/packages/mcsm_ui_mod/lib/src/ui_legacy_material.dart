// S1's material properties at run time. S1's UI chores key a mesh's
// material by its texture's name: "ui_heartFull - Texture" swaps the
// texture, "- Visible" hides the material, "- Move U", "- Move V",
// "- Scale U" and "- Scale V" move and scale its texture coordinates
// [LOCAL S1 ui_health_heartLoseFull.chore, ui_action_arrowCurvedSucceed.chore,
// ui_struggle_mashProgressFillKeyboard.chore].
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show sliceFile;
import 'package:prismarine_ui/prismarine_ui.dart' show UiModel;

/// The runtime properties of the materials of one S1 mesh, read into an
/// item: `tex.<texture>` the texture a chore swaps in or '' while the
/// material is hidden, `mu.`, `mv.`, `su.` and `sv.<texture>` its moves
/// and scales. A value that no chore has set is not written.
final class UiLegacyMaterials {
  UiLegacyMaterials._(this._textures, this._keys)
    // alloc: an agent's kept values, made when its mesh is first read
    : _values = Float64List(_textures.length * 4),
      // alloc: an agent's kept textures, made when its mesh is first read
      _swapped = List<String?>.filled(_textures.length, null),
      // alloc: an agent's kept texture files, made when its mesh is first read
      _files = List<String?>.filled(_textures.length, null),
      // alloc: an agent's kept texture stems, made when its mesh is first read
      _stems = List<String?>.filled(_textures.length, null),
      // alloc: an agent's item keys, made when its mesh is first read
      _itemKeys = [
        for (final t in _textures) ...[
          'tex.$t',
          'mu.$t',
          'mv.$t',
          'su.$t',
          'sv.$t',
        ],
      ] {
    _values.fillRange(0, _values.length, double.nan);
  }

  /// The materials of the S1 mesh [mesh] of [s]'s slice, null for a mesh
  /// that has none apart from [own], the textures the agent's binding
  /// writes itself.
  // alloc-cold: once per agent and mesh.
  static UiLegacyMaterials? of(GameSession s, String mesh, List<String> own) {
    final textures = [
      for (final t in _texturesOf(s.runtime.slice.root, mesh))
        if (!own.contains(t)) t,
    ];
    if (textures.isEmpty) return null;
    return UiLegacyMaterials._(textures, [
      for (final t in textures)
        for (final p in _props) symbolOfLua('$t - $p'),
    ]);
  }

  static const _props = [
    'Texture',
    'Visible',
    'Move U',
    'Move V',
    'Scale U',
    'Scale V',
  ];

  final List<String> _textures;
  final List<int> _keys;
  final Float64List _values;
  final List<String?> _swapped, _files, _stems;
  final List<String> _itemKeys;

  /// Writes the properties of [agent] in [s] to [item] of [screen] in [m].
  void read(
    GameSession s,
    GameAgent agent,
    UiModel m,
    String screen,
    String item,
  ) {
    final props = s.propsOf(agent);
    for (var i = 0; i < _textures.length; i++) {
      final k = 6 * i;
      // A material shown again without a swapped texture draws its own.
      final t = props.get(_keys[k + 1])?.value == false
          ? ''
          : switch (props.get(_keys[k])?.value) {
              {'file': final String f} => _stemOf(i, f),
              final String f when f.isNotEmpty => _stemOf(i, f),
              _ => _swapped[i] == null ? null : _textures[i],
            };
      if (t != null && t != _swapped[i]) {
        _swapped[i] = t;
        m.set(screen, item, _itemKeys[5 * i], t);
      }
      for (var j = 0; j < 4; j++) {
        // A key that its chore no longer holds leaves the coordinates as
        // they are.
        final v = props.get(_keys[k + 2 + j])?.value;
        final d = v is num ? v.toDouble() : double.nan;
        final kept = _values[4 * i + j];
        if (d == kept || (d.isNaN && kept.isNaN)) continue;
        _values[4 * i + j] = d;
        // alloc: a changed value boxed for the model
        m.set(screen, item, _itemKeys[5 * i + 1 + j], d.isNaN ? null : d);
      }
    }
  }

  /// The textures of the materials of the mesh [mesh] in the slice at
  /// [root], from its glTF's images: a UI mesh in `meshes/`, a skinned one
  /// in `rigs/`.
  // alloc-cold: once per agent and mesh.
  static List<String> _texturesOf(String root, String mesh) {
    final stem = mesh.endsWith('.d3dmesh')
        ? mesh.substring(0, mesh.length - 8)
        : mesh;
    for (final dir in const ['meshes', 'rigs']) {
      final f = File(sliceFile(root, '$dir/$stem.glb'));
      if (!f.existsSync()) continue;
      final images = _head(f)['images'];
      if (images is! List) return const [];
      return {
        for (final i in images)
          if (i case {'uri': final String uri}) _stem(uri),
      }.toList();
    }
    return const [];
  }

  /// The stem of the texture file [f] that material [i] is swapped to,
  /// worked out once per change.
  String _stemOf(int i, String f) {
    if (identical(f, _files[i])) return _stems[i]!;
    _files[i] = f;
    // alloc: a swapped texture's stem, once per change
    return _stems[i] = _stem(f);
  }

  static String _stem(String uri) {
    final name = uri.split('/').last;
    final dot = name.lastIndexOf('.');
    return dot < 0 ? name : name.substring(0, dot);
  }

  /// The JSON chunk of the glTF binary [f].
  static Map<String, Object?> _head(File f) {
    final r = f.openSync();
    try {
      final head = ByteData.sublistView(r.readSync(20));
      if (head.lengthInBytes < 20) return const {};
      final length = head.getUint32(12, Endian.little);
      final json = jsonDecode(utf8.decode(r.readSync(length)));
      return json is Map<String, Object?> ? json : const {};
    } finally {
      r.closeSync();
    }
  }
}
