part of 'check.dart';

extension _SliceStep on EpisodeCheck {
  void _sliceStep() {
    say('slice: counts, audit, files named by string');
    // Converted assets: their outputs (an episode's assets.json keeps no
    // status; a slice's manifest its failures too).
    final assets = [
      for (final a in sliceAssets(slice))
        if (a['outputs'] != null) a,
    ];
    final byStatus = <String, int>{};
    for (final a in assets) {
      byStatus.update(
        '${a['status'] ?? 'converted'}',
        (n) => n + 1,
        ifAbsent: () => 1,
      );
    }
    final unresolved = (sliceRecord(slice, 'unresolved') as List? ?? const [])
        .cast<Map>();
    final byReason = <String, int>{};
    for (final u in unresolved) {
      final r = '${u['reason']}'.startsWith('not in scene ')
          ? 'not in scene (${'${u['reason']}'.contains('runtime-only') ? 'runtime-only' : 'other scene'})'
          : '${u['reason']}';
      byReason.update(r, (n) => n + 1, ifAbsent: () => 1);
    }
    final audit = sliceRecord(slice, 'audit') as Map?;
    final failed = [
      for (final a in assets)
        if ((a['status'] ?? 'converted') != 'converted')
          '${a['source']} (${a['status']})',
    ];
    final warnings = [
      for (final w in sliceRecord(slice, 'warnings') as List? ?? const []) '$w',
    ];
    // Files the Lua and the dialogs name by string ("x.chore",
    // "adv_y.wbox"): the slicer must collect them, or the game finds
    // nothing at run time.
    final named = <String, Set<String>>{};
    final lit = RegExp(
      r'''(?<=["'])([\w\-]+\.(chore|anm|wbox|d3dtx|prop|dlog|scene|landb|d3dmesh|skl|style|particle|font|imap|amap|lua))(?=\\?["'])''',
      caseSensitive: false,
    );
    for (final dir in ['scripts/view', 'flows']) {
      for (final f in sliceListing(slice, dir).whereType<File>()) {
        final src = f.uri.pathSegments.last;
        for (final m in lit.allMatches(f.readAsStringSync())) {
          named.putIfAbsent(m[1]!, () => {}).add(src);
        }
      }
    }
    final scriptsIndex = <String>{
      for (final f in sliceListing(slice, 'scripts').whereType<File>())
        f.uri.pathSegments.last.toLowerCase().replaceAll('.luac', '.lua'),
    };
    bool inSlice(String name) {
      final ext = name.substring(name.lastIndexOf('.') + 1).toLowerCase();
      if (ext == 'lua') return scriptsIndex.contains(name.toLowerCase());
      return this.sliceFiles[ext]?.contains(name.toLowerCase()) ?? false;
    }

    final notInBoot = {
      for (final u in unresolved)
        if (u['reason'] == 'named, but not in this boot')
          '${u['ref']}'.toLowerCase(),
    };
    // Files GameApp.exe can't load (a class it has no description for):
    // missing to the game as to the slice, so not a slicer gap.
    final exeCannotLoad = {
      for (final u in unresolved)
        if ('${u['reason']}'.startsWith('exe cannot load'))
          '${u['ref']}'.toLowerCase(): '${u['reason']}',
    };
    GameVfs? vfs;
    if (Directory(install).existsSync()) {
      try {
        vfs = GameVfs.mount(GameInstall.open(install), tolerant: true);
      } on Object catch (e) {
        say('install not mounted: $e');
      }
    }
    final missing = <Map<String, Object?>>[];
    for (final MapEntry(key: name, value: from) in named.entries) {
      if (inSlice(name)) continue;
      final episode = from.any(
        (f) =>
            f.endsWith('.flow.json') || sceneScripts.contains(f.toLowerCase()),
      );
      missing.add({
        'name': name,
        'episode': episode,
        'from': (from.toList()..sort()),
        'inInstall': vfs == null ? null : vfs.resolve(name) != null,
        'notInBoot': notInBoot.contains(name.toLowerCase()),
      });
    }
    vfs?.close();
    missing.sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
    // A file the episode names, that the install has and this boot isn't
    // known to lack: a slicer gap.
    final gaps = [
      for (final m in missing)
        if (m['episode'] == true &&
            m['inInstall'] != false &&
            m['notInBoot'] != true &&
            !exeCannotLoad.containsKey('${m['name']}'.toLowerCase()))
          m,
    ];
    for (final MapEntry(key: ref, value: why) in exeCannotLoad.entries) {
      check.add('$ref: $why (missing to the game too)');
    }
    report['sliceCheck'] = {
      'assets': byStatus,
      'unresolved': unresolved.length,
      'unresolvedByReason': byReason,
      'clipGaps': audit?['count'],
      'clipGapsByReason': audit?['byReason'],
      'warnings': warnings,
      'failed': failed,
      'sizeBytes': dirSize(Directory(slice)),
      'namedByString': named.length,
      'namedMissing': missing,
      'provenance': _provenance(),
    };
    if (failed.isNotEmpty) {
      broken.add('${failed.length} assets failed to convert');
    }
    for (final w in warnings) {
      broken.add('slice warning: $w');
    }
    // The headless probes draw nothing, so data only the player reads is
    // checked here: a particle animation without samples stops the player
    // at the first emitter (Ep106's copies have no baked floats).
    final empty = <String>[];
    for (final f in sliceListing(slice, 'particles').whereType<File>()) {
      if (!f.path.endsWith('.json')) continue;
      final anims = (readJson(f.path) as Map)['animations'] as List? ?? [];
      if (anims.any((a) => (a as Map)['samples'] == null)) {
        empty.add(f.uri.pathSegments.last);
      }
    }
    if (empty.isNotEmpty) {
      broken.add(
        '${empty.length} particle files have an animation without samples '
        '(e.g. ${(empty..sort()).first})',
      );
    }
    for (final g in gaps) {
      broken.add(
        'named by string but not in the slice: ${g['name']} '
        '(${(g['from'] as List).take(3).join(', ')})'
        '${g['inInstall'] == true ? ' — the install has it' : ''}',
      );
    }
    // An episode of the game folder says how it was made; a fresh slice
    // gets its step when it is taken in.
    if (File('$slice/${SliceOverlays.metadataFile}').existsSync() &&
        _provenance() == null) {
      broken.add('the episode has no provenance: steps in its metadata.yml');
    }
  }

  /// The `provenance:` steps of the episode's `metadata.yml`, as written
  /// there, or null.
  String? _provenance() {
    final f = File('$slice/${SliceOverlays.metadataFile}');
    if (!f.existsSync()) return null;
    final text = f.readAsStringSync();
    final i = text.indexOf(RegExp(r'^provenance:', multiLine: true));
    return i < 0 ? null : text.substring(i);
  }
}
