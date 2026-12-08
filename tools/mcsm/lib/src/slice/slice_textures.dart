part of 'slice_job.dart';

extension _SliceTextures on SliceRun {
  Future<void> _textures() async {
    // Textures (also gives meshes their sampler state).
    // The engine's textures, which the look samples whatever the scene
    // references.
    final textures = {...?g.files['d3dtx']};
    for (final t in engineTextures) {
      if (input.vfs.resolve(t) != null) textures.add(t);
    }
    final names = textures.toList()..sort();
    if (onlyLogic) {
      for (final t in names) {
        asset(t, 'texture', () {
          final info = TextureInfo.fromMeta(need(t));
          texInfo[t.toLowerCase()] = TextureFlagsOf.of(info);
          final stem = safeFileName(_stem(t));
          write('textures/$stem.ktx2', textureKtx2File(info));
          return ['textures/$stem.ktx2'];
        });
      }
      return;
    }
    // Each texture's KTX2 file, made by the workers.
    final listed = reuse != null && commit != null;
    if (listed) {
      pool.share(sliceReuse, reuseTable('$outRoot/slices', reuse!, commit!));
    }
    final list = <(String, String, List<TextureFile>)>[];
    final taken = <String, int>{};
    await pool.run(
      names.length,
      (i) => PoolJob('texture', const [], (names[i], listed)),
      (i, out, error, stack) => asset(names[i], 'texture', () {
        if (error != null) Error.throwWithStackTrace(error, stack!);
        final (
          TextureFlags flags,
          String? sha,
          List<TextureFile> files,
          String? from,
        ) = out!.value! as (TextureFlags, String?, List<TextureFile>, String?);
        texInfo[names[i].toLowerCase()] = flags;
        if (from != null) {
          for (final (rel, _, _) in files) {
            copy(rel, sliceGameFile(from, rel)!);
          }
          final o = from.substring(from.lastIndexOf('/') + 1);
          taken[o] = (taken[o] ?? 0) + 1;
        } else {
          for (final (rel, bytes) in out.files) {
            write(rel, bytes);
          }
        }
        if (sha != null) list.add((sha, safeFileName(_stem(names[i])), files));
        return from != null
            ? [for (final (rel, _, _) in files) rel]
            : [for (final (rel, _) in out.files) rel];
      }),
    );
    if (listed) {
      writeTextureList(
        textureListPath('$outRoot/slices', sliceName),
        commit!,
        list,
      );
      for (final MapEntry(:key, :value) in taken.entries) {
        stdout.writeln('textures: $value of ${names.length} taken from $key');
      }
    }
  }

  void _fonts() {
    // Fonts (Text2's `Text Font`): the glyph table and each page as a
    // texture with its texels as stored, which the text draws sample as the
    // exe uploads it (formats/s2/frame.md "UI scene views").
    for (final n in (g.files['font'] ?? const <String>{}).toList()..sort()) {
      asset(n, 'font', () {
        final c = convertFont(need(n));
        final stem = safeFileName(_stem(n));
        final out = <String>[];
        for (var i = 0; i < c.pages.length; i++) {
          final rel = 'textures/${fontPageStem(stem, i)}.ktx2';
          write(rel, c.pages[i]);
          out.add(rel);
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
