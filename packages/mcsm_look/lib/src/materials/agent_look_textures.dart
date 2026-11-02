// AgentLook's per-texture keys: UV transforms, visibility, tint, instance
// draw keys, render to texture, swaps and overrides.
part of 'agent_look.dart';

extension AgentLookTextures on AgentLook {
  /// Forgets the [textureTransform]s of [stems] read so far (their keys
  /// moved; nothing else this look read did: LookFrame.refresh).
  void dropTextureTransforms(Iterable<String> stems) {
    for (final stem in stems) {
      _uv.remove(stem);
      _uvMatrix.remove(stem);
      _uvEpochs[stem] = ++_uvCounter;
    }
  }

  /// Bumped for [texture]'s stem by [dropTextureTransforms]: a reader that
  /// kept its [textureTransform] reads it again.
  int textureTransformEpochOf(String? texture) =>
      texture == null || _uvEpochs.isEmpty ? 0 : _uvEpochs[_stem(texture)] ?? 0;

  /// A texture's animated UV keys on this agent as (Scale U, Scale V, Move U
  /// + Scale Origin U·(1 − Scale U), Move V + Scale Origin V·(1 − Scale V)):
  /// the exe registers `<texture> - Move U/V` (default 0), `- Scale U/V`
  /// (default 1) and `- Scale Origin U/V` (default 0) per texture instance
  /// [EXE 0x697a60; callbacks 0x69e4e0..0x69e5d0 store +0x6c..+0x80], and the
  /// draw builder's texture matrix (0x6a2e1b → 0x67c620) is T(−origin) ·
  /// Scale · T(origin) · Shear · Rotate, then + Move: uv' = (uv − o)·s + o +
  /// m. Chores key them (fx_blockBreak's crack steps `fx_mcBlockBreak - Move
  /// V` down its atlas; ui_peek_arrow's idle scales about the middle). When
  /// a Shear or Rotate key is set the whole [textureMatrix] applies: this is
  /// then (1, 1, its translation) and [textureRotation] its 2×2 (Ep107/108
  /// PAMA's `obj_screenBadlandsTown_transition` flips the screen with
  /// `- Rotate` 0/180; Ep101's burning-tree fire shears).
  Vector4 textureTransform(String? texture) {
    if (texture == null) return Vector4(1, 1, 0, 0);
    final stem = _stem(texture);
    return _uv.putIfAbsent(stem, () {
      if (_hasRotateOrShear(stem)) {
        final m = textureMatrix(texture);
        return Vector4(1, 1, m.t.x, m.t.y);
      }
      final su = keyNum(_v(agent, _k(stem, ' - Scale U')), 1);
      final sv = keyNum(_v(agent, _k(stem, ' - Scale V')), 1);
      final ou = keyNum(_v(agent, _k(stem, ' - Scale Origin U')), 0);
      final ov = keyNum(_v(agent, _k(stem, ' - Scale Origin V')), 0);
      return Vector4(
        su,
        sv,
        keyNum(_v(agent, _k(stem, ' - Move U')), 0) + ou * (1 - su),
        keyNum(_v(agent, _k(stem, ' - Move V')), 0) + ov * (1 - sv),
      );
    }).clone();
  }

  /// The diffuse 2×2 that goes with [textureTransform] (`uv_rot`: u' = u·x
  /// + v·z, v' = u·y + v·w, before it): [textureMatrix]'s when a Shear or
  /// Rotate key is set, else the identity (the draw builder hands the
  /// diffuse instance's whole matrix to sTextureMatrix0, 0x6a2deb–0x6a2e9c →
  /// 0x67c620).
  Vector4 textureRotation(String? texture) {
    if (texture == null) return Vector4(1, 0, 0, 1);
    final stem = _stem(texture);
    if (!_hasRotateOrShear(stem)) return Vector4(1, 0, 0, 1);
    return textureMatrix(texture).m.clone();
  }

  bool _hasRotateOrShear(String stem) =>
      keyNum(_v(agent, _k(stem, ' - Rotate')), 0) != 0 ||
      keyNum(_v(agent, _k(stem, ' - Shear U')), 0) != 0 ||
      keyNum(_v(agent, _k(stem, ' - Shear V')), 0) != 0;

  /// A texture instance's whole texture matrix on this agent, as the draw
  /// builder hands it to the shader (sTextureMatrix0/2: `uv' = (u·m.x +
  /// v·m.z + t.x, u·m.y + v·m.w + t.y)`). The texture-matrix builder
  /// 0x67c620 multiplies, in D3D row-vector order, T(−scale origin) · Scale ·
  /// T(scale origin) · Shear (u += Shear U·(v − Shear Origin V), v += Shear
  /// V·(u − Shear Origin U)) · T(−rotate origin) · R(Rotate) · T(rotate
  /// origin), then adds Move to the translation row. Rotate is in degrees
  /// (× 0.01745329 at 0xc33c6c, halved for a quaternion about +z, 0x672060):
  /// u' = u·cos − v·sin, v' = u·sin + v·cos. Defaults: Scale 1, the rest 0
  /// (registration 0x697b0c–0x697eac). The texture's own uvOffset/uvScale
  /// (every S1 texture: 0 and 1) are not applied. The enchanted items'
  /// glint (`fx_enchantedWarp_detail - Rotate` 60, `- Move V` 0 → 1 over
  /// 3 s) is the user of rotation.
  TextureMatrix textureMatrix(String? texture) {
    if (texture == null) return TextureMatrix.identity;
    final stem = _stem(texture);
    return _uvMatrix[stem] ??= () {
      double k(String suffix, double d) =>
          keyNum(_v(agent, _k(stem, suffix)), d);
      final su = k(' - Scale U', 1), sv = k(' - Scale V', 1);
      final sou = k(' - Scale Origin U', 0), sov = k(' - Scale Origin V', 0);
      final shu = k(' - Shear U', 0), shv = k(' - Shear V', 0);
      final shou = k(' - Shear Origin U', 0), shov = k(' - Shear Origin V', 0);
      final rot = k(' - Rotate', 0) * 0.01745329238474369;
      final rou = k(' - Rotate Origin U', 0), rov = k(' - Rotate Origin V', 0);
      // u' = a·u + c·v + e, v' = b·u + d·v + f, applied in the row-vector
      // product's order (leftmost first).
      // Scale about its origin.
      var a = su, b = 0.0, c = 0.0, d = sv;
      var e = sou - sou * su, f = sov - sov * sv;
      // Shear: u += shu·(v − shov), v += shv·(u − shou).
      (a, b, c, d, e, f) = (
        a + shu * b,
        b + shv * a,
        c + shu * d,
        d + shv * c,
        e + shu * (f - shov),
        f + shv * (e - shou),
      );
      // Rotate about its origin.
      final cs = libm.cos(rot), sn = libm.sin(rot);
      (a, b, c, d, e, f) = (
        a * cs - b * sn,
        a * sn + b * cs,
        c * cs - d * sn,
        c * sn + d * cs,
        (e - rou) * cs - (f - rov) * sn + rou,
        (e - rou) * sn + (f - rov) * cs + rov,
      );
      return TextureMatrix(
        Vector4(a, b, c, d),
        Vector2(e + k(' - Move U', 0), f + k(' - Move V', 0)),
      );
    }();
  }

  /// A diffuse texture's `<stem> - Visible` key on this agent (bool, default
  /// true): false hides the triangle sets drawn with it. The exe registers
  /// it for slot-0 (diffuse) texture instances [EXE 0x697a60, 0x698121],
  /// its callback sets the instance's hidden byte +0x24 [EXE 0x6a6549 →
  /// 0x6ad110], and the mesh pass skips such a set [EXE 0x6a1ed4–0x6a1f10].
  /// The QTE key icons show one layer at a time this way.
  bool textureVisible(String? texture) {
    if (texture == null) return true;
    final stem = _stem(texture);
    return _visible[stem] ??=
        _v(agent, _k(stem, ' - Visible')) != false &&
        textureOverrides[stem.toLowerCase()] != '';
  }

  /// A texture's `<stem> - Light Color Diffuse` key on this agent (Color,
  /// rgb only, default white): it tints that texture instance's sets. The
  /// exe registers it per texture instance [EXE 0x6980b1–0x6980de]; its
  /// callback stores rgb at +0xc8 [EXE 0x69e0a0], and the draw builder
  /// multiplies it into the diffuse constant with the set's colour and the
  /// agent's Render Diffuse Color [EXE 0x6a21f9, 0x6a24a2–0x6a2558]. The
  /// heart outline is black and flashes white this way.
  Vector3 textureDiffuse(String? texture) {
    if (texture == null) return Vector3.all(1);
    final stem = _stem(texture);
    return _tint.putIfAbsent(stem, () {
      final v = _v(agent, _k(stem, ' - Light Color Diffuse'));
      return switch (v) {
        [final num r, final num g, final num b, ...] => Vector3(
          r.toDouble(),
          g.toDouble(),
          b.toDouble(),
        ),
        {'r': final num r, 'g': final num g, 'b': final num b} => Vector3(
          r.toDouble(),
          g.toDouble(),
          b.toDouble(),
        ),
        _ => Vector3.all(1),
      };
    }).clone();
  }

  /// Forgets the [textureInstance]s of [stems] read so far (their keys
  /// moved; nothing else this look read did: LookFrame.refresh).
  void dropTextureInstances(Iterable<String> stems) {
    for (final stem in stems) {
      _instance.remove(stem);
      _emissive.remove(stem);
      _instanceEpochs[stem] = ++_instanceCounter;
    }
  }

  /// Bumped for [texture]'s stem by [dropTextureInstances]: a reader that
  /// kept its [textureInstance] or [emissiveIntensity] reads it again.
  int textureInstanceEpochOf(String? texture) =>
      texture == null || _instanceEpochs.isEmpty
      ? 0
      : _instanceEpochs[_stem(texture)] ?? 0;

  /// A diffuse (slot-0) texture instance's draw keys on this agent:
  /// `<stem> - Alpha Mode`, `- Alpha`, `- Alpha Ref`, `- Glow Intensity` and
  /// `- Light Intensity` [EXE 0x697a60 registers them; 0x6a6100.. hook their
  /// callbacks]. Scenes and chores set them on light volumes (the tractor
  /// beams' and spotlight's cones), glowing props (the potion, the beacon
  /// beam, the command block's lights) and UI.
  TextureInstanceKeys textureInstance(String? texture) {
    if (texture == null) return TextureInstanceKeys.none;
    final stem = _stem(texture);
    return _instance.putIfAbsent(stem, () {
      final mode = switch (_v(agent, _k(stem, ' - Alpha Mode'))) {
        {'mVal': final num m} => m.toInt(),
        final num m => m.toInt(),
        _ => -1,
      };
      return TextureInstanceKeys(
        alphaMode: mode,
        alpha: keyNum(_v(agent, _k(stem, ' - Alpha')), 1),
        alphaRef: keyNum(_v(agent, _k(stem, ' - Alpha Ref')), -1),
        glow: keyNum(_v(agent, _k(stem, ' - Glow Intensity')), -1),
        lightIntensity: keyNum(_v(agent, _k(stem, ' - Light Intensity')), 1),
      );
    });
  }

  /// A texture instance's render-to-texture keys on this agent, or null
  /// when its `<stem> - Render Camera` is unset: the exe registers
  /// `- Render Scene` and `- Render Camera` (Symbols), `- Render Size` (int,
  /// default 512 at 0xc4ac60) and `- Render Clear Color` (default
  /// (0, 0, 0, 1) at 0xda62c0) per texture instance [EXE 0x698151–0x698231];
  /// the first non-default value gives the instance a RenderTexture
  /// (callbacks 0x69e800, 0x69e8d0, 0x69e9a0, 0x69ea70 → 0x684fc0), which the
  /// frame renders with that camera and samples in place of the texture
  /// (0x685150). nextTimeOn's amulet shows the Order this way, and
  /// `ui_splitScreen` cross-fades between two cameras.
  TextureRenderKeys? textureRender(String? texture) {
    if (texture == null) return null;
    final stem = _stem(texture);
    return _render.putIfAbsent(stem, () {
      final camera = keySymName(_v(agent, _k(stem, ' - Render Camera')));
      if (camera == null || camera.isEmpty || camera == '0000000000000000') {
        return null;
      }
      final scene = keySymName(_v(agent, _k(stem, ' - Render Scene')));
      return TextureRenderKeys(
        camera: camera,
        scene: scene == null || scene.isEmpty || scene == '0000000000000000'
            ? null
            : scene,
        size: keyNum(_v(agent, _k(stem, ' - Render Size')), 512).toInt(),
        clearColor: switch (_v(agent, _k(stem, ' - Render Clear Color'))) {
          {
            'r': final num r,
            'g': final num g,
            'b': final num b,
            'a': final num a,
          } =>
            Vector4(r.toDouble(), g.toDouble(), b.toDouble(), a.toDouble()),
          final v => keyColor(v, Vector4(0, 0, 0, 1)),
        },
      );
    });
  }

  /// An emissive (slot-11) texture instance's
  /// `<stem> - Light Intensity Emissive` key on this agent (default 1; callback 0x69e1e0 stores +0xb8):
  /// sMaterialEmissiveIntensity is twice it (0x668b35).
  double emissiveIntensity(String? texture) {
    if (texture == null) return 1;
    final stem = _stem(texture);
    return _emissive[stem] ??= keyNum(
      _v(agent, _k(stem, ' - Light Intensity Emissive')),
      1,
    );
  }

  /// A texture's `<stem> - Texture` key on this agent (`Handle<T3Texture>`,
  /// default the instance's own): the stem of the texture to draw instead,
  /// or null when unset or the same. The exe registers it per texture
  /// instance [EXE 0x697aa7–0x697ada]; its callback 0x6a4790 loads the
  /// handle and 0x6a0870 swaps it in [EXE 0x6a5945]. Chores key it: the QTE
  /// arrow's success fill, the water and lava flipbooks, the hearts.
  String? textureKey(String? texture) {
    if (texture == null) return null;
    final stem = _stem(texture);
    return _swap.putIfAbsent(stem, () {
      final v = _v(agent, _k(stem, ' - Texture'));
      final file = switch (v) {
        final String f => f,
        {'file': final String f} => f,
        _ => null,
      };
      if (file != null && file.isNotEmpty) {
        final to = _stem(file);
        return to.toLowerCase() == stem.toLowerCase() ? null : to;
      }
      final over = textureOverrides[stem.toLowerCase()];
      if (over == null || over.isEmpty) return null;
      return over.toLowerCase() == stem.toLowerCase() ? null : over;
    });
  }

  /// `Render Texture Overrides` (Map<String, String>, default empty in
  /// module_renderable.prop) by lower-cased texture stem: the replacement
  /// texture's stem, or "" to hide. Its setter 0x6a79d0 first restores every
  /// texture instance (0x6a0870 with its own, +0x24 = 0), then for each
  /// entry finds the instances whose name Symbol is the key's, hides them
  /// (+0x24 = 1) when the value is empty, else loads the value by name and
  /// swaps it in (0x6a0870), the same swap as `<stem> - Texture`. TownFair's
  /// night clouds (tile_cloudsA → tile_cloudsTownFairNight) and
  /// WildernessTile's background trees use it.
  Map<String, String> get textureOverrides => _overrides ??= () {
    final out = <String, String>{};
    if (_v(agent, 'Render Texture Overrides') case {
      r'$map': final List entries,
    }) {
      for (final e in entries) {
        if (e case [final String from, final String to]) {
          out[_stem(from).toLowerCase()] = to.isEmpty ? '' : _stem(to);
        }
      }
    }
    return out;
  }();

  // The stems and per-texture key names, made once (perf: a re-read agent
  // look reads a dozen keys per texture, and building and hashing fresh
  // strings for each was most of the look's per-frame cost).
  static String _stem(String file) => _stems[file] ??= () {
    final dot = file.lastIndexOf('.');
    return dot < 0 ? file : file.substring(0, dot);
  }();

  static final _stems = <String, String>{};

  /// `<stem><suffix>`, one string object per pair.
  static String _k(String stem, String suffix) =>
      (_keyNames[stem] ??= {})[suffix] ??= '$stem$suffix';

  static final _keyNames = <String, Map<String, String>>{};
}
