part of 'slice_walk.dart';

extension _WalkClosure on _Walk {
  void _closure() {
    for (final o in [
      ...threeD,
      ...overlayScenes,
      ...addedScenes,
      ...extraRoots,
    ]) {
      add(o, null);
    }
    for (final c in {for (final cs in luaCallbacks.values) ...cs}) {
      if (input.nameOf(crc64OfName(c)) case final String n) add(n, null);
    }
    for (var i = 0; i < queue.length; i++) {
      final name = queue[i];
      final ext = _ext(name);
      if (!_parsed.contains(ext)) continue;
      Object? r;
      try {
        r = input.root(name);
      } on ExeCannotLoadError catch (e) {
        // The game's load fails: the resource is missing to it, and the
        // slice doesn't carry it.
        files[ext]?.remove(name);
        unresolved.add(
          Unresolved(name, ext, name, 'exe cannot load: ${e.message}'),
        );
        continue;
      } on TelltaleFormatError catch (e) {
        unresolved.add(
          Unresolved(name, ext, name, 'parse error: ${e.message}'),
        );
        continue;
      }
      if (r == null) continue;
      roots[name.toLowerCase()] = r;
      if (ext == 'chore' && r is MetaObject) _embeddedCrcs(r, embedded);
      // S2: a mesh's embedded materials and the preload packages.
      if (ext == 'd3dmesh' && r is MetaObject) _meshResources(name, r);
      if (ext.startsWith('preloadpackage')) _preloadResources(name, r);
      _addPreloadPackages(name, ext);
      // The Style component plays idles from the guides these name (S2's
      // guides are `<guide>-IDLES.prop`).
      for (final g in styleGuideNames(r)) {
        for (final file in ['$g.style', '$g-IDLES.prop']) {
          final n = input.nameOf(crc64OfName(file));
          if (n != null) add(n, name);
        }
      }
      // Replacement textures named by string (Render Texture Overrides).
      for (final t in textureOverrideNames(r)) {
        final n =
            input.nameOf(crc64OfName(t)) ??
            input.nameOf(crc64OfName('${_stem(t)}.d3dtx'));
        if (n != null) add(n, name);
      }
      // Textures a chore's T3Texture values swap in by name (kind 0x16).
      if (ext == 'chore') {
        for (final t in choreTextureNames(r)) {
          final n =
              input.nameOf(crc64OfName(t)) ??
              input.nameOf(crc64OfName('${_stem(t)}.d3dtx'));
          if (n != null) add(n, name);
        }
      }
      for (final MapEntry(key: crc, value: type) in handleRefs(r).entries) {
        final n = input.nameOf(crc);
        if (n == null) {
          unnamed.putIfAbsent(crc, () => (name, type));
        } else {
          add(n, name);
        }
      }
      if (ext == 'landb' && r is MetaObject) {
        // Text2 inline images (`<texture.d3dtx:dy>`) in the lines' text: the
        // button glyphs of the UI prompts.
        for (final t in landbTextImages(r)) {
          final n = input.nameOf(crc64OfName(t));
          if (n != null) add(n, name);
        }
      }
      if (ext == 'chore') {
        // Files its Lua key values name by string, as the dialogs' (below);
        // a texture also as PlayerChoice_GetTexture builds it (PlayerChoice
        // .lua: the name, or with "A"/"B" for the other Jesse choices).
        for (final lit in choreScriptLiterals(r)) {
          for (final cand in [
            if ([..._luaNamedExts, '.d3dtx'].any(lit.toLowerCase().endsWith))
              lit,
            if (!lit.contains('.')) ...[
              for (final e in _luaNamedExts) '$lit$e',
              for (final s in const ['', 'A', 'B']) '$lit$s.d3dtx',
            ],
          ]) {
            final n = input.nameOf(crc64OfName(cand));
            if (n != null) add(n, name);
          }
        }
      }
      if (ext == 'dlog') {
        // Files its script and visibility texts name by string (ChorePlay
        // "x" → x.chore): the Lua resolves them by name.
        for (final lit in dlogScriptLiterals(r)) {
          for (final cand in [
            if (_luaNamedExts.any(lit.toLowerCase().endsWith)) lit,
            if (!lit.contains('.'))
              for (final e in _luaNamedExts) '$lit$e',
          ]) {
            final n = input.nameOf(crc64OfName(cand));
            if (n != null) add(n, name);
          }
        }
        // Files its objects' user props name (a season stats page's idle
        // chores): Lua reads them and plays them by name.
        for (final v in dlogUserPropStrings(r)) {
          if (![..._luaNamedExts, '.d3dtx'].any(v.toLowerCase().endsWith)) {
            continue;
          }
          final n = input.nameOf(crc64OfName(v));
          if (n != null) add(n, name);
        }
        // The dialog holds no landb handle; the language DB follows the naming convention.
        final landb = input.nameOf(
          crc64OfName('${_stem(name).toLowerCase()}_$language.landb'),
        );
        if (landb != null) add(landb, name);
      }
    }
  }

  void _handles() {
    // Voice lines: chore LanguageRes handles are crc64("<id>.lang"), not files.
    for (final l in files['landb'] ?? const <String>{}) {
      final r = roots[l.toLowerCase()];
      final map = r is MetaObject ? r['mLanguageResources'] : null;
      if (map is! MetaMap) continue;
      for (final (id, res) in map.entries) {
        if (id is int && res is MetaObject) {
          lines[crc64OfName('$id.lang')] = (id, res);
        }
      }
    }
    final kinds = {for (final k in _nonFile) crc64OfName(k): k};
    for (final MapEntry(key: crc, value: (from, type)) in unnamed.entries) {
      if (lines.containsKey(crc) || embedded.contains(crc)) continue;
      final kind = kinds[type];
      if (kind != null) {
        references.add(SliceReference(hex64(crc), kind, from));
      } else if (type == crc64OfName('LanguageRes')) {
        unresolved.add(
          Unresolved(
            hex64(crc),
            'voiceLine',
            from,
            'line not in the language DB',
          ),
        );
      } else if (outsideBoot?.call(crc) case final String name) {
        unresolved.add(
          Unresolved(name, 'handle', from, 'named, but not in this boot'),
        );
      } else {
        unresolved.add(
          Unresolved(hex64(crc), 'handle', from, 'name not in install'),
        );
      }
    }
  }

  void _unplayed() {
    // Nothing dropped silently: an animation nobody plays is listed.
    for (final anm in (files['anm'] ?? const <String>{}).toList()..sort()) {
      if (attempted.contains(anm.toLowerCase())) continue;
      unresolved.add(
        Unresolved(
          anm,
          'animation',
          ((referrers[anm.toLowerCase()] ?? const <String>{}).toList()..sort())
              .join(', '),
          'no player found',
        ),
      );
    }
  }

  SliceGraph _graph() {
    // One unresolved entry per (ref, kind, source, reason).
    final seen = <String>{};
    final unique = [
      for (final u in unresolved)
        if (seen.add('${u.ref}|${u.kind}|${u.from}|${u.reason}')) u,
    ];
    final seenGaps = <String>{};
    return SliceGraph(
      sceneName,
      agents,
      files,
      bindings,
      references,
      unique,
      gaps: [
        for (final x in gaps)
          if (seenGaps.add('${x.animation}|${x.agent}|${x.via}')) x,
      ],
    );
  }
}
