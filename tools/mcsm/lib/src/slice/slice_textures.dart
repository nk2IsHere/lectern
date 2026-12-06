part of 'slice_job.dart';

extension _SliceTextures on SliceRun {
  void _textures() {
    // Textures (also gives meshes their sampler state).
    // The engine's textures, which the look samples whatever the scene
    // references.
    final textures = {...?g.files['d3dtx']};
    for (final t in engineTextures) {
      if (input.vfs.resolve(t) != null) textures.add(t);
    }
    for (final t in textures.toList()..sort()) {
      asset(t, 'texture', () {
        final info = TextureInfo.fromMeta(need(t));
        texInfo[t.toLowerCase()] = info;
        // With the shipped mip levels (`<stem>.mip<k>.png`), which the look
        // samples as the exe does (D3DTEXF_POINT mips for point-sampled
        // textures) instead of a generated chain.
        final stem = safeFileName(_stem(t));
        // The description is the KTX2 file's in both seasons.
        if (onlyLogic) {
          write(
            'textures/$stem.ktx2',
            info.version == 9
                ? textureKtx2V9(info)
                : textureKtx2(
                    info,
                    textureSidecar(info, mipFiles: shippedMipFiles(info)),
                  ),
          );
          return ['textures/$stem.ktx2'];
        }
        // The PNG, its mips, S2's further layers and the KTX2 file
        // (ConvertedTexture.files).
        final files = convertTexture(info, mips: true).files(stem);
        for (final (rel, bytes) in files) {
          write('textures/$rel', bytes);
        }
        return [for (final (rel, _) in files) 'textures/$rel'];
      });
    }
  }

  void _fonts() {
    // Fonts (Text2's `Text Font`): the glyph table and each page as a PNG.
    for (final n in (g.files['font'] ?? const <String>{}).toList()..sort()) {
      asset(n, 'font', () {
        final c = convertFont(need(n));
        final stem = safeFileName(_stem(n));
        final out = <String>[];
        for (var i = 0; i < c.pages.length; i++) {
          write('fonts/$stem/$i.png', c.pages[i]);
          out.add('fonts/$stem/$i.png');
        }
        // S2's text draws sample each page as the exe uploads it: the page
        // as a slice texture with its raw texels (formats/s2/frame.md "UI
        // scene views").
        if (SliceSeason.of(inst.profile).shaders) {
          for (var i = 0; i < c.pageTextures.length; i++) {
            final t = c.pageTextures[i];
            final page = '${stem}_page$i';
            for (final (rel, bytes) in t.files(page)) {
              write('textures/$rel', bytes);
              out.add('textures/$rel');
            }
            if (t.ktx2 == null) {
              write('textures/$page.json', utf8.encode(jsonText(t.sidecar)));
              out.add('textures/$page.json');
            }
          }
        }
        write('fonts/$stem.json', utf8.encode(jsonText(c.json)));
        return ['fonts/$stem.json', ...out];
      });
    }
  }

  void _probes() {
    // LightEnv probes (see formats/telltale/visual/shading.md
    // "LightProbeData"): header JSON + the raw blob.
    for (final p in (g.files['probe'] ?? const <String>{}).toList()..sort()) {
      asset(p, 'probe', () {
        final bytes =
            input.bytesOf(p) ??
            (throw TelltaleFormatError('missing entry', source: p));
        final stem = safeFileName(_stem(p));
        if (String.fromCharCodes(bytes.take(4)) == '6VSM') {
          // S2's mesh only (formats/s2/lighting.md "Light probes"); the
          // Enlighten folder carries it for the probe-lit meshes too.
          final m = probeT3Mesh(bytes);
          write('probes/$stem.bin', m.bytes);
          write(
            'probes/$stem.json',
            utf8.encode(
              jsonText({
                'source': p,
                'tetrahedra': m.tetrahedra,
                'probes': m.vertices,
                'blob': 'probes/$stem.bin',
                'layout': 'i32 version, i32 T, i32 V, tet60 pos12',
              }),
            ),
          );
          return ['probes/$stem.json', 'probes/$stem.bin'];
        }
        final d = LightProbeData.parse(bytes);
        write('probes/$stem.bin', d.blob);
        write(
          'probes/$stem.json',
          utf8.encode(
            jsonText({
              'source': p,
              'version': d.version,
              'tetrahedra': d.tetrahedraCount,
              'probes': d.probeCount,
              'blob': 'probes/$stem.bin',
              'layout': 'tet72 pos12 ray12 sh56',
            }),
          ),
        );
        return ['probes/$stem.json', 'probes/$stem.bin'];
      });
    }
  }
}
