part of 'look_binding.dart';

extension LookBindingTextures on LookBinding {
  /// The Shader* texture calls (formats/telltale/visual/materials.md
  /// "Shader texture overrides"): each set's slot-0
  /// instance draws [textureOf] its agent and own texture stem, and is
  /// hidden while [hidden]. Swapped textures load from the slice's
  /// `textures/<stem>.png` (a missing one is warned once and the set keeps
  /// its texture). Call when the game's overrides changed.
  void applyTextures(
    String Function(String agent, String stem) textureOf,
    bool Function(String agent, String stem) hidden,
  ) {
    _textureVersion++;
    for (final o in _objects) {
      final agent = o.look.agent;
      for (final d in o.draws) {
        final own = d.tt.diffuseTexture;
        if (own == null) continue;
        String stemOf(String t) {
          final dot = t.lastIndexOf('.');
          return dot < 0 ? t : t.substring(0, dot);
        }

        // The instance is named by the mesh's texture handle, which the
        // slice doesn't record: its stored name or its file's (Inventory.lua
        // names ui_inventory_icon, whose file stores ui_useIcon).
        final names = {
          stemOf(own),
          if (d.tt.diffuseFile case final f?) stemOf(f),
        };
        final hide = names.any((n) => hidden(agent, n));
        if (hide != d.textureHidden) {
          d.textureHidden = hide;
          d.prim?.visible = !hide && frame.agent(agent).textureVisible(own);
        }
        String? key;
        for (final n in names) {
          final want = textureOf(agent, n);
          if (want.toLowerCase() != n.toLowerCase()) {
            key = want;
            break;
          }
        }
        d.overrideTexture = key;
        _showTexture(d, _LookConstants._textureFor(frame.agent(agent), d));
      }
    }
  }

  void _showTexture(_Draw d, String? key) {
    if (key == d.shownTexture) return;
    d.shownTexture = key;
    if (key == null) {
      if (d.diffuseMap case final t?) {
        d.material.parameters.setTexture(
          'diffuse_map',
          t,
          sampler: d.diffuseSampler,
        );
        d.hull?.parameters.setTexture(
          'diffuse_map',
          t,
          sampler: d.diffuseSampler,
        );
      }
      return;
    }
    _swapTexture(d, key);
  }

  /// Waits for the texture swaps asked for so far (each loads its PNG
  /// asynchronously), so a capture shows them. Without it a capture showed
  /// a swap or not depending on how fast the machine loaded the file.
  Future<void> settleTextures() => Future.wait(_swapped.values.toList());

  void _swapTexture(_Draw d, String stem) {
    final path = '${frame.slice.root}/textures/$stem.png';
    (_swapped[stem.toLowerCase()] ??= () async {
      if (!File(path).existsSync()) return null;
      return sharedFileTexture(
        path,
        shippedMips: textureMipFiles(frame.slice.root, stem),
      );
    }()).then((t) {
      // A later call may have moved the set on meanwhile.
      if (d.shownTexture != stem) return;
      if (t == null) {
        if (_missing.add(stem)) {
          warn?.call('look: no texture $stem in the slice');
        }
        return;
      }
      d.material.parameters.setTexture(
        'diffuse_map',
        t,
        sampler: d.diffuseSampler,
      );
      d.hull?.parameters.setTexture(
        'diffuse_map',
        t,
        sampler: d.diffuseSampler,
      );
    });
  }
}
