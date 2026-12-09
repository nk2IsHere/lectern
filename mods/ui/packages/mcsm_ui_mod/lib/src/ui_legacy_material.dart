// The material properties at run time that move and swap a UI mesh's
// textures. S1's UI chores key a mesh's material by its texture's name.
// "ui_heartFull - Texture" swaps the texture and "ui_heartFull - Visible"
// hides the material, while the keys Move U, Move V, Scale U and Scale V
// move and scale its texture coordinates [LOCAL S1 ui_health_heartLoseFull.chore,
// ui_action_arrowCurvedSucceed.chore,
// ui_struggle_mashProgressFillKeyboard.chore]. S2's chores key the runtime
// properties of its materials, Diffuse Move U to Diffuse Scale V, the same
// way [LOCAL S2 ui_quicktimeEvent_promptShowTimedKeyboardLeft.chore].
import 'dart:convert';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show GameFile, sliceGameFile;
import 'package:prismarine_ui/prismarine_ui.dart' show UiModel;

/// The runtime properties of the materials of one mesh, read into an
/// item. A key of 0 is one the mesh does not have. `tex.<texture>` holds the texture a chore swaps in, or '' while
/// the material is hidden, and `mu.`, `mv.`, `su.` and `sv.<texture>` hold
/// its moves and scales. A value that no chore has set is not written.
final class UiLegacyMaterials {
  UiLegacyMaterials._(this._textures, this._keys, {this.overrides = false})
    // alloc: an agent's kept values, made when its mesh is first read
    : _values = Float64List(_textures.length * 4),
      // alloc: an agent's kept textures, made when its mesh is first read
      _swapped = List<String?>.filled(_textures.length, null),
      // alloc: an agent's kept texture files, made when its mesh is first read
      _files = List<String?>.filled(_textures.length, null),
      // alloc: an agent's kept texture stems, made when its mesh is first read
      _stems = List<String?>.filled(_textures.length, null),
      _itemKeys = _itemKeysOf(_textures) {
    // alloc: the NaN filled in once, made when its mesh is first read
    _values.fillRange(0, _values.length, double.nan);
  }

  /// The materials of the S1 mesh [mesh] of [s]'s slice, null for a mesh
  /// that has none apart from [own], the textures the agent's binding
  /// writes itself.
  // alloc-cold: once per agent and mesh.
  static UiLegacyMaterials? of(GameSession s, String mesh, List<String> own) {
    // alloc: an agent's material textures, made when its mesh is first read
    final textures = <String>[];
    // alloc: an agent's material keys, made when its mesh is first read
    final keys = <int>[];
    for (final t in _texturesOf(s.runtime.slice.root, mesh)) {
      if (own.contains(t)) continue;
      textures.add(t);
      for (final p in _props) {
        // alloc: a key's name, made when its mesh is first read
        keys.add(symbolOfLua('$t - $p'));
      }
    }
    // alloc: an agent's materials, made when its mesh is first read
    return textures.isEmpty
        ? null
        : UiLegacyMaterials._(textures, keys, overrides: true);
  }

  /// The moves and scales of the diffuse textures of the S2 mesh [stem]
  /// of [s]'s slice, which its chores key on the materials' runtime
  /// properties, null for a mesh without them.
  // alloc-cold: once per agent and mesh.
  static UiLegacyMaterials? ofRuntime(GameSession s, String stem) {
    final moves = s.materialRuntime?.diffuseMoves(stem);
    if (moves == null || moves.isEmpty) return null;
    // alloc: an agent's material textures, made when its mesh is first read
    final textures = [for (final (t, _) in moves) t];
    // alloc: an agent's material keys, made when its mesh is first read
    final keys = <int>[];
    for (final (_, k) in moves) {
      keys
        ..add(0)
        ..add(0)
        ..addAll(k);
    }
    // alloc: an agent's materials, made when its mesh is first read
    return UiLegacyMaterials._(textures, keys);
  }

  /// The item keys of [textures], five a texture.
  // alloc-cold: once per agent and mesh.
  static List<String> _itemKeysOf(List<String> textures) {
    // alloc: an agent's item keys, made when its mesh is first read
    final keys = <String>[];
    for (final t in textures) {
      for (final p in const ['tex.', 'mu.', 'mv.', 'su.', 'sv.']) {
        // alloc: an item key, made when its mesh is first read
        keys.add('$p$t');
      }
    }
    return keys;
  }

  static const _props = [
    'Texture',
    'Visible',
    'Move U',
    'Move V',
    'Scale U',
    'Scale V',
  ];

  /// Whether shader overrides swap the textures, as S1's do; S2's agent
  /// binding reads them with its materials' runtime textures.
  final bool overrides;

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
    final o = overrides ? s.textureOverridesOf(agent) : null;
    for (var i = 0; i < _textures.length; i++) {
      final k = 6 * i;
      // A material shown again without a swapped texture draws its own. A
      // shader override draws where no key swaps the texture, as in the
      // renderer's agent textures: S1's crafting confirm prompt shows the
      // recipe's item with ShaderOverrideTexture [LOCAL S1 Crafting.lua
      // UpdateCraftableItem].
      final t = props.get(_keys[k + 1])?.value == false
          ? ''
          : switch (props.get(_keys[k])?.value) {
              {'file': final String f} => _stemOf(i, f),
              final String f when f.isNotEmpty => _stemOf(i, f),
              _ when o != null && o.hidden(_textures[i]) => '',
              _ when o != null => _overrideOf(o, i),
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
  /// [root], from the images of its glTF in `meshes/` or, for a skinned
  /// one, in `rigs/`.
  // alloc-cold: once per agent and mesh.
  static List<String> _texturesOf(String root, String mesh) {
    final stem = mesh.endsWith('.d3dmesh')
        // alloc: the mesh's stem, made when its mesh is first read
        ? mesh.substring(0, mesh.length - 8)
        : mesh;
    for (final dir in const ['meshes', 'rigs']) {
      // alloc: the mesh's file, looked for when its mesh is first read
      final f = sliceGameFile(root, '$dir/$stem.glb');
      if (f == null) continue;
      final images = _head(f)['images'];
      if (images is! List) return const [];
      // alloc: the mesh's textures, made when its mesh is first read
      return {
        for (final i in images)
          if (i case {'uri': final String uri}) _stem(uri),
      }.toList();
    }
    return const [];
  }

  /// The texture that the shader overrides [o] give material [i], its own
  /// while none does, or null while none did.
  String? _overrideOf(TextureOverrides o, int i) {
    final own = _textures[i];
    final to = o.textureFor(own);
    if (identical(to, own) || to.toLowerCase() == own.toLowerCase()) {
      return _swapped[i] == null ? null : own;
    }
    return to;
  }

  /// The stem of the texture file [f] that material [i] is swapped to,
  /// worked out once per change.
  String _stemOf(int i, String f) {
    if (identical(f, _files[i])) return _stems[i]!;
    _files[i] = f;
    // alloc: a swapped texture's stem, once per change
    return _stems[i] = _stem(f);
  }

  // alloc-cold: once per texture name.
  static String _stem(String uri) {
    // alloc: a texture's name, made once per change
    final name = uri.split('/').last;
    final dot = name.lastIndexOf('.');
    // alloc: a texture's stem, made once per change
    return dot < 0 ? name : name.substring(0, dot);
  }

  /// The JSON chunk of the glTF binary [f].
  // alloc-cold: once per agent and mesh.
  static Map<String, Object?> _head(GameFile f) {
    if (f.length < 20) return const {};
    // alloc: the file's header, read when its mesh is first read
    final head = ByteData.sublistView(f.range(0, 20));
    final length = head.getUint32(12, Endian.little);
    // alloc: the file's JSON, read when its mesh is first read
    final json = jsonDecode(utf8.decode(f.range(20, length)));
    return json is Map<String, Object?> ? json : const {};
  }
}
