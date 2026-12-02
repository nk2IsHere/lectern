part of 'slice_job.dart';

extension _SliceRecords on SliceRun {
  /// Writes the typed-JSON records of the logic files and the audio
  /// definitions, or with [preloadOnly] those of the preload packages alone.
  void _records({bool preloadOnly = false}) {
    for (final ext in const [
      'scene',
      'prop',
      'chore',
      'dlog',
      'landb',
      'wbox',
      'ambience',
      'amap',
      'imap',
      'style',
      // Particle emitters' properties and sprites.
      'particle',
      'sprite',
      // S2: preload packages, the dialog settings, the language lookup map,
      // blend graphs and their managers.
      'preloadpackagerts',
      'preloadpackagertd',
      'dss',
      'llm',
      'bgh',
      'bgm',
      // S2: the overlays (save indicator, loading screen) Lua names.
      'overlay',
    ]) {
      if (preloadOnly && !ext.startsWith('preloadpackage')) continue;
      for (final n in (g.files[ext] ?? const <String>{}).toList()..sort()) {
        record(n, ext);
      }
    }
    _preloadPackageRecords();
  }

  /// Records the preload packages of the scenes and dialogs that the walk
  /// holds without walking them (SliceSeason.preloadPackageRecords), each
  /// `<scene>.scene.preloadpackagerts` and `<dlog>.dlog.preloadpackagertd`
  /// that the boot has (formats/telltale/scene.md "Preload packages").
  void _preloadPackageRecords() {
    if (!SliceSeason.of(inst.profile).preloadPackageRecords) return;
    for (final (ext, kind) in const [
      ('scene', 'preloadpackagerts'),
      ('dlog', 'preloadpackagertd'),
    ]) {
      for (final n in (g.files[ext] ?? const <String>{}).toList()..sort()) {
        if (input.nameOf(crc64OfName('$n.$kind')) case final String p) {
          record(p, kind);
        }
      }
    }
  }

  void _estores() {
    // The shipped choice logs this episode's Lua can read
    // (slice_choice_logs.dart): typed-JSON records of each store and its
    // pages, and the merged events under `estores/` for the game.
    final epNumber = ep == null
        ? null
        : episodeNumberOf(input.root, syms.nameOf, episode!);
    String? resolve(String n) =>
        vfs.resolve(n) == null ? null : syms.nameOf(crc64OfName(n));
    final season = SliceSeason.of(inst.profile);
    for (final n in [
      if (epNumber != null)
        ...switch (season.choiceLogPrefix) {
          null => const <String>[],
          final prefix => generatedChoiceLogs(
            epNumber,
            resolve,
            prefix: prefix,
          ),
        },
      // The previous season's outcomes a new game imports (S2's save file
      // creator); only an episode slice starts new games.
      if (ep != null)
        for (final n in season.previousGameSaves()) ?resolve(n),
    ]) {
      record(n, 'estore');
      asset(n, 'estore', () {
        final f = need(n);
        final store = f.root as MetaObject;
        final pageNames = eventStorePages(store, syms.nameOf);
        final pages = <MetaFile>[];
        for (final p in pageNames) {
          record(p, 'epage');
          pages.add(need(p));
        }
        final rel = 'estores/${safeFileName(n)}.json';
        write(
          rel,
          utf8.encode(
            jsonText(
              eventStoreJson(
                n,
                store,
                [for (final p in pages) p.root as MetaObject],
                CompositeSymbolNames([
                  for (final x in [f, ...pages])
                    fileSymbolNames(x, recordNames),
                ]),
              ),
            ),
          ),
        );
        return [rel];
      });
    }
  }

  void _particles() {
    // Particle properties for the runtime (formats/telltale/visual/
    // particles.md "`.particle`"): each
    // animation's name and its 1024 × 12 baked float samples (offset xyz,
    // unused, a 2×2 corner matrix, colour RGBA over normalised life). S2's
    // renderer samples the embedded maps, each texel the float in the map's
    // format (formats/s2/particles.md "`.particle`"), so S2 slices list the
    // maps' formats.
    final maps = SliceSeason.of(inst.profile).shaders;
    for (final n
        in (g.files['particle'] ?? const <String>{}).toList()..sort()) {
      asset(n, 'particle', () {
        final f = need(n);
        final root = f.root as MetaObject;
        final anims = (root['mAnimations'] as List).cast<MetaObject>();
        final samples = root.extra['samples'] as List;
        // No baked floats (Ep106's copies): the textures the exe's shader
        // samples instead.
        final fromTextures = samples.any((s) => s == null)
            ? particleSamplesFromTextures(root, f.async)
            : null;
        final rel = 'particles/${safeFileName(n)}.json';
        write(
          rel,
          utf8.encode(
            jsonText({
              'name': root['mName'],
              if (maps)
                'maps': [
                  for (final t in (root.extra['textures'] as List? ?? const []))
                    if (t is MetaObject) _mapFormat(t['mSurfaceFormat']),
                ],
              'animations': [
                for (var i = 0; i < anims.length; i++)
                  {
                    'name': hex64((anims[i]['mName'] as MetaSymbol).crc),
                    'samples': switch (samples[i]) {
                      final Uint8List b => [
                        for (var k = 0; k < b.length ~/ 4; k++)
                          ByteData.sublistView(
                            b,
                          ).getFloat32(k * 4, Endian.little),
                      ],
                      _ => fromTextures?[i],
                    },
                  },
              ],
            }),
          ),
        );
        return [rel];
      });
    }
  }

  void _flows() {
    // Flows: each dlog in our flow format, its Symbols named from
    // the records, the mount's Lua string constants, the performance chores'
    // file names and the dlog's own script literals.
    final dlogs = (g.files['dlog'] ?? const <String>{}).toList()..sort();
    luaNames = MapSymbolNames(luaConstants);
    if (dlogs.isNotEmpty) {
      for (final n in dlogs) {
        final info = <String, Object?>{};
        asset(n, 'flow', () {
          final f = need(n);
          final root =
              (metaFileToJson(f, names: fileSymbolNames(f, recordNames))
                      as Map)['root']
                  as Map<String, Object?>;
          final mirror = jsonDecode(jsonEncode(root)) as Map<String, Object?>;
          final candidates = flowNameCandidates(mirror, allNames).toList();
          candidateNames.addAll(candidates);
          final found = MapSymbolNames(candidates);
          final doc = dlogToFlow(
            mirror,
            names: (crc) => luaNames.nameOf(crc) ?? found.nameOf(crc),
          );
          final problems = validateFlow(doc);
          final notes = flowNotes(doc);
          if (problems.isNotEmpty) {
            info['problems'] = problems;
            warnings.add('$n: ${problems.length} flow problems');
          }
          if (notes.isNotEmpty) info['notes'] = notes;
          final rel = 'flows/${safeFileName(_stem(n))}.flow.json';
          write(rel, utf8.encode(jsonText(doc.toJson())));
          return [rel];
        }, extra: info);
      }
    }
  }

  void _scripts() {
    final exeBytes = this.exeBytes;
    // Scripts: the mount's .lua as shipped bytecode (+ views)
    // with an index; the engine's Lua function names; Symbol names.
    asset('scripts', 'scripts', () {
      final r = writeSliceScripts(
        input.vfs,
        inst.cipher,
        dir,
        unluacJar: unluacJar,
      );
      warnings.addAll(r.warnings);
      // Every file written, so the manifest says all the slice holds (the
      // game folder lists an episode's files from it).
      final root = Directory('$dir/scripts');
      return [
        for (final f in root.listSync(recursive: true).whereType<File>())
          'scripts/${f.path.substring(root.path.length + 1).replaceAll(r'\\', '/')}',
      ]..sort();
    });
    if (exeBytes != null) {
      final exe = exeBytes;
      asset(inst.profile.exeName, 'engine_api', () {
        write('engine_api.json', utf8.encode(jsonText(engineApiNames(exe))));
        return ['engine_api.json'];
      });
    }
  }

  void _resourceSets() {
    // The resource sets: every description, its mode,
    // priority and location, whether this boot enables it, and the scripts
    // and props it maps (ResourceSetResourceExists, ResourceLocationGetNames).
    asset('resource_sets', 'resource_sets', () {
      final on = {...?profile?.enabledSets, ?profile?.episodeSet};
      final seen = <String>{};
      write(
        'resource_sets.json',
        utf8.encode(
          jsonText([
            for (final d in vfs.sets)
              if (seen.add(d.setName))
                {
                  'name': d.setName,
                  'priority': d.priority,
                  'mode': d.enableMode.name,
                  'location': d.logicalName,
                  'enabled':
                      d.enableMode == EnableMode.constant ||
                      (profile == null || on.contains(d.setName)),
                  'files': [
                    for (final f
                        in (setFiles[d.setName] ?? const <String>{}).toList()
                          ..sort())
                      if (f.toLowerCase().endsWith('.lua') ||
                          f.toLowerCase().endsWith('.prop'))
                        f,
                  ],
                },
          ]),
        ),
      );
      return ['resource_sets.json'];
    });
  }

  void _symbols() {
    asset('symbols', 'symbols', () {
      // The records before the flows, each in path order, which decides
      // the order of symbols.json's keys.
      final crcs = <int>{};
      for (final top in const ['json/', 'flows/']) {
        final files = [
          for (final f in _symbolsOf.values)
            if (f.$1.toLowerCase().startsWith(top)) f,
        ]..sort((a, b) => a.$1.compareTo(b.$1));
        for (final (_, found) in files) {
          crcs.addAll(found);
        }
      }
      final names = CompositeSymbolNames([
        recordNames,
        luaNames,
        MapSymbolNames(candidateNames),
      ]);
      write(
        'symbols.json',
        utf8.encode(
          jsonText({
            for (final c in crcs)
              if (c != 0 && names.nameOf(c) != null) hex64(c): names.nameOf(c),
          }),
        ),
      );
      return ['symbols.json'];
    });
  }
}

/// A `.particle` map's DXGI format by its T3Texture surface format (S2's
/// maps are R8G8B8A8 or RGBA16F [LOCAL particle_maps.dart]).
String _mapFormat(Object? surface) => switch (surface) {
  0x22 => 'R16G16B16A16_FLOAT',
  0x00 => 'B8G8R8A8_UNORM',
  _ => 'R8G8B8A8_UNORM',
};
