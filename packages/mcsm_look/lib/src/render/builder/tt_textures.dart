part of 'tt_frame_builder.dart';

/// A set's diffuse texture as S1's look shows it (its texture keys and the
/// game's Shader* calls).
extension _TtTextures on TtFrameBuilder {
  /// The set's texture names: its stored name and its file's, stems (the
  /// instance is named by the mesh's texture handle, which the slice
  /// doesn't record).
  static Set<String> _textureNames(TtMaterial tt) => {
    for (final t in [tt.diffuseTexture, tt.diffuseFile])
      if (t != null) _fileStem(t),
  };

  static String _fileStem(String path) {
    final name = path.split(RegExp(r'[/\\]')).last;
    final dot = name.lastIndexOf('.');
    return dot < 0 ? name : name.substring(0, dot);
  }

  /// The set's diffuse texture as the look shows it: the look's
  /// `<stem> - Texture` key, else a Shader* call's texture for either name
  /// (formats/telltale/visual/materials.md "Shader texture overrides"),
  /// else its own; a swap whose PNG the slice lacks keeps its own, as the
  /// look does.
  TextureRef _diffuseOf(SceneAgent a, AgentLook look, TtMaterial tt) {
    bool inSlice(String t) => _inSlice.putIfAbsent(
      t.toLowerCase(),
      () => File('$slice/textures/${_fileStem(t)}.png').existsSync(),
    );
    final key =
        look.textureKey(tt.diffuseTexture) ?? look.textureKey(tt.diffuseFile);
    if (key != null && inSlice(key)) {
      return TtFrameBuilder._file(key, white: true);
    }
    if (key == null && a.textures != null) {
      for (final n in _textureNames(tt)) {
        final want = a.textures!.textureFor(n);
        if (want.toLowerCase() != n.toLowerCase()) {
          if (inSlice(want)) return TtFrameBuilder._file(want, white: true);
          break;
        }
      }
    }
    return TtFrameBuilder._file(tt.diffuseFile, white: true);
  }

  /// A point sampler wrapping as [path]'s T3Texture says (its sidecar's
  /// `wrapU`/`wrapV`): the exe sets every slot's address modes from the
  /// texture's own sampler state (formats/telltale/visual/textures.md
  /// "Address modes"); wrap without a sidecar.
  SamplerState _pointSampler(String? path) {
    final address = path == null
        ? const ['wrap', 'wrap', 'wrap']
        : _address.putIfAbsent(_fileStem(path).toLowerCase(), () {
            final info = sliceTextureInfo(slice, _fileStem(path));
            String mode(Object? v) => v == 'clamp' ? 'clamp' : 'wrap';
            return [mode(info?['wrapU']), mode(info?['wrapV']), 'wrap'];
          });
    return SamplerState(
      minLinear: false,
      magLinear: false,
      mipLinear: false,
      address: address,
    );
  }
}
