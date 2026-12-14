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
  /// the draw builder's texture matrix is T(−origin) · Scale · T(origin) ·
  /// Shear · Rotate, then + Move: uv' = (uv − o)·s + o + m
  /// (formats/telltale/visual/materials.md "UV transform keys"). When a
  /// Shear or Rotate key is set the whole [textureMatrix] applies: this is
  /// then (1, 1, its translation) and [textureRotation] its 2×2 (Ep107/108's
  /// `obj_screenBadlandsTown_transition` flips the screen with `- Rotate`
  /// 0/180).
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
  /// diffuse instance's whole matrix to sTextureMatrix0).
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
  /// v·m.z + t.x, u·m.y + v·m.w + t.y)`), built in D3D row-vector order as
  /// formats/telltale/visual/materials.md "UV transform keys" gives it:
  /// T(−scale origin) · Scale · T(scale origin) · Shear · T(−rotate origin)
  /// · R(Rotate) · T(rotate origin), then Move added to the translation.
  /// Rotate is in degrees; defaults Scale 1, the rest 0. The texture's own
  /// uvOffset/uvScale (every S1 texture: 0 and 1) are not applied.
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
  /// true): false hides the triangle sets drawn with it (formats/telltale/
  /// visual/materials.md "Visible, Texture and Light Color Diffuse keys").
  /// The QTE key icons show one layer at a time this way.
  bool textureVisible(String? texture) {
    if (texture == null) return true;
    final stem = _stem(texture);
    return _visible[stem] ??=
        _v(agent, _k(stem, ' - Visible')) != false &&
        textureOverrides[stem.toLowerCase()] != '';
  }

  /// A texture's `<stem> - Light Color Diffuse` key on this agent (Color,
  /// rgb only, default white): it tints that texture instance's sets, with
  /// the set's colour and the agent's Render Diffuse Color (same section).
  /// The heart outline is black and flashes white this way.
  Vector3 textureDiffuse(String? texture) {
    if (texture == null) return Vector3.all(1);
    final stem = _stem(texture);
    return _tint.putIfAbsent(stem, () {
      return _rgb(_v(agent, _k(stem, ' - Light Color Diffuse'))) ??
          Vector3.all(1);
    }).clone();
  }

  /// A Color key's rgb, or null when [v] is no colour.
  static Vector3? _rgb(Object? v) => switch (v) {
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
    _ => null,
  };

  /// Forgets the [textureInstance]s of [stems] read so far (their keys
  /// moved; nothing else this look read did: LookFrame.refresh).
  void dropTextureInstances(Iterable<String> stems) {
    for (final stem in stems) {
      _instance.remove(stem);
      _emissive.remove(stem);
      _instanceEpochs[stem] = ++_instanceCounter;
    }
  }

  /// Moves with each texture transform or texture instance that the look
  /// forgot, of any stem.
  int get textureEpoch => _uvCounter + _instanceCounter;

  /// Bumped for [texture]'s stem by [dropTextureInstances]: a reader that
  /// kept its [textureInstance] or [emissiveIntensity] reads it again.
  int textureInstanceEpochOf(String? texture) =>
      texture == null || _instanceEpochs.isEmpty
      ? 0
      : _instanceEpochs[_stem(texture)] ?? 0;

  /// A diffuse (slot-0) texture instance's draw keys on this agent:
  /// `<stem> - Alpha Mode`, `- Alpha`, `- Alpha Ref`, `- Glow Intensity`,
  /// `- Light Intensity`, `- Light Intensity Diffuse`, `- Light Intensity
  /// Specular` and `- Light Color Specular` (formats/telltale/visual/
  /// materials.md "Texture instance draw keys"). Scenes and chores set them
  /// on light volumes (the tractor beams' and spotlight's cones), glowing
  /// props and UI; character scenes dim faces with Light Intensity Diffuse.
  TextureInstanceKeys textureInstance(String? texture) {
    if (texture == null) return TextureInstanceKeys.none;
    final stem = _stem(texture);
    return _instance[stem] ?? (_instance[stem] = _readInstance(stem));
  }

  // alloc-cold: a texture's keys read anew.
  TextureInstanceKeys _readInstance(String stem) {
    final mode = switch (_v(agent, _k(stem, ' - Alpha Mode'))) {
      {'mVal': final num m} => m.toInt(),
      final num m => m.toInt(),
      _ => -1,
    };
    final spec = _rgb(_v(agent, _k(stem, ' - Light Color Specular')));
    return TextureInstanceKeys(
      alphaMode: mode,
      alpha: keyNum(_v(agent, _k(stem, ' - Alpha')), 1),
      alphaRef: keyNum(_v(agent, _k(stem, ' - Alpha Ref')), -1),
      glow: keyNum(_v(agent, _k(stem, ' - Glow Intensity')), -1),
      lightIntensity: keyNum(_v(agent, _k(stem, ' - Light Intensity')), 1),
      lightIntensityDiffuse: keyNum(
        _v(agent, _k(stem, ' - Light Intensity Diffuse')),
        1,
      ),
      lightIntensitySpecular: keyNum(
        _v(agent, _k(stem, ' - Light Intensity Specular')),
        1,
      ),
      specularR: spec?.x ?? 1,
      specularG: spec?.y ?? 1,
      specularB: spec?.z ?? 1,
    );
  }

  /// A texture instance's render-to-texture keys on this agent, or null
  /// while all of them hold their defaults: `- Render Scene` and
  /// `- Render Camera` (Symbols), `- Render Size` (int, default 512) and
  /// `- Render Clear Color` (default (0, 0, 0, 1)). The first non-default
  /// value gives the instance a RenderTexture, which the frame renders with
  /// that camera and samples in place of the texture, and which stays when
  /// a chore clears its camera (formats/telltale/visual/materials.md
  /// "Render to texture and camera Exclude Agents").
  TextureRenderKeys? textureRender(String? texture) {
    if (texture == null) return null;
    final stem = _stem(texture);
    final had = _render[stem];
    if (had != null || _render.containsKey(stem)) return had;
    return _render[stem] = _readRender(stem);
  }

  // alloc-cold: a texture's keys read anew.
  TextureRenderKeys? _readRender(String stem) {
    String? symbol(Object? v) => switch (keySymName(v)) {
      final String n when n.isNotEmpty && n != '0000000000000000' => n,
      _ => null,
    };
    final camera = symbol(_v(agent, _k(stem, ' - Render Camera')));
    final scene = symbol(_v(agent, _k(stem, ' - Render Scene')));
    final size = keyNum(_v(agent, _k(stem, ' - Render Size')), 512).toInt();
    final clearColor = switch (_v(agent, _k(stem, ' - Render Clear Color'))) {
      {
        'r': final num r,
        'g': final num g,
        'b': final num b,
        'a': final num a,
      } =>
        Vector4(r.toDouble(), g.toDouble(), b.toDouble(), a.toDouble()),
      final v => keyColor(v, Vector4(0, 0, 0, 1)),
    };
    if (camera == null &&
        scene == null &&
        size == 512 &&
        clearColor == Vector4(0, 0, 0, 1)) {
      return null;
    }
    return TextureRenderKeys(
      camera: camera,
      scene: scene,
      size: size,
      clearColor: clearColor,
    );
  }

  /// An emissive (slot-11) texture instance's
  /// `<stem> - Light Intensity Emissive` key on this agent (default 1,
  /// +0xb8): sMaterialEmissiveIntensity is twice it
  /// (formats/telltale/visual/materials.md "Texture instance draw keys").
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
  /// or null when unset or the same (formats/telltale/visual/materials.md
  /// "Visible, Texture and Light Color Diffuse keys"). Chores key it: the
  /// QTE arrow's success fill, the water and lava flipbooks, the hearts.
  String? textureKey(String? texture) {
    if (texture == null) return null;
    final stem = _stem(texture);
    final had = _swap[stem];
    if (had != null || _swap.containsKey(stem)) return had;
    return _swap[stem] = _readSwap(stem);
  }

  // alloc-cold: a texture's keys read anew.
  String? _readSwap(String stem) {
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
  }

  /// `Render Texture Overrides` (Map<String, String>, default empty in
  /// module_renderable.prop) by lower-cased texture stem: the replacement
  /// texture's stem, or "" to hide. Its setter first restores every texture
  /// instance, then hides each instance named by an entry with an empty
  /// value, else swaps the value in, the same swap as `<stem> - Texture`
  /// (formats/telltale/visual/materials.md "Shader texture overrides").
  /// TownFair's night clouds and WildernessTile's background trees use it.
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

  // The stems and per-texture key names, made once: a re-read agent look
  // reads a dozen keys per texture, and building and hashing fresh strings
  // for each would be most of the look's per-frame cost.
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
