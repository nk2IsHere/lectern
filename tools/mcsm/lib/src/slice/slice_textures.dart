part of 'slice_job.dart';

extension _SliceTextures on SliceRun {
  void _textures() {
    // Textures (also gives meshes their sampler state).
    // Engine textures the look samples whatever the scene references: the
    // shadow apply's sRandomLookup and the SMAA lookups (sSMAAAreaLookup,
    // sSMAASearchLookup; see formats/port/slice.md "Textures, fonts, probes,
    // skeletons, particles").
    final textures = {...?g.files['d3dtx']};
    for (final t in const [
      'random_lookup.d3dtx',
      'smaa_area_lookup.d3dtx',
      'smaa_search_lookup.d3dtx',
    ]) {
      if (input.vfs.resolve(t) != null) textures.add(t);
    }
    for (final t in textures.toList()..sort()) {
      asset(t, 'texture', () {
        final info = TextureInfo.fromMeta(need(t));
        texInfo[t.toLowerCase()] = info;
        // With the shipped mip levels (`<stem>.mip<k>.png`), which the look
        // samples as the exe does (D3DTEXF_POINT mips for point-sampled
        // textures) instead of a generated chain.
        final c = convertTexture(info, mips: true);
        final stem = safeFileName(_stem(t));
        write('textures/$stem.png', c.png);
        write('textures/$stem.json', utf8.encode(jsonText(c.sidecar)));
        for (var k = 0; k < c.mips.length; k++) {
          write('textures/$stem.mip${k + 1}.png', c.mips[k]);
        }
        return [
          'textures/$stem.png',
          'textures/$stem.json',
          for (var k = 0; k < c.mips.length; k++)
            'textures/$stem.mip${k + 1}.png',
        ];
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
        final d = LightProbeData.parse(bytes);
        final stem = safeFileName(_stem(p));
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
