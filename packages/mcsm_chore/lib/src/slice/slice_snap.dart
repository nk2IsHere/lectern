// The slice's snapshot state: what the game changed in it, and the keys
// a snapshot names its loaded data by.
part of 'slice_index.dart';

extension SliceIndexSnap on SliceIndex {
  /// A snapshot of what the game changed in the slice: the agents it made
  /// ([addRuntimeAgent]), the chores it made ([putChore]) and the lengths
  /// it set on loaded chores ([ChoreData.setLength]), the name epoch and
  /// the warm flag.
  void snapWrite(SnapWriter w) {
    if (fixes) w.boolean(quickCuts);
    final runtimeAgents = _manifestCount == null
        ? const <SliceAgent>[]
        : _all.sublist(_manifestCount!);
    w.noOrigins(
      () => w.list(runtimeAgents, (a) {
        w.str(a.name);
        w.value(a.json);
      }),
    );
    w.strs(_putChores);
    for (final k in _putChores) {
      final c = _chores[k]!;
      w.str(c.name);
      w.f64(c.length);
    }
    final changed = [
      for (final e in _chores.entries)
        if (e.value case final c? when !_putChores.contains(e.key))
          if (c.length != c.fileLength) (e.key, c.length),
    ];
    w.list(changed, (e) {
      w.str(e.$1);
      w.f64(e.$2);
    });
    w.int_(agentEpoch);
    w.boolean(warm);
  }

  void snapRead(SnapReader r) {
    if (fixes) quickCuts = r.boolean();
    final n = r.uint();
    for (var i = 0; i < n; i++) {
      final name = r.str();
      final json = r.value()! as Map<String, Object?>;
      final a = SliceAgent(
        name,
        json['kind'] as String? ?? '',
        switch (json['skeleton']) {
          final String f => SliceIndex._stem(f),
          _ => null,
        },
        json,
      );
      _agents[lowerName(name)] = a;
      _keyEntry(a, first: false);
      (_byScene[lowerName(a.scene ?? '')] ??= {})[lowerName(name)] = a;
      _manifestCount ??= _all.length;
      _all.add(a..index = _all.length);
    }
    for (final k in r.strs()) {
      final c = ChoreData.empty(r.str())..length = r.f64();
      _chores[k] = c;
      _putChores.add(k);
    }
    final m = r.uint();
    for (var i = 0; i < m; i++) {
      final key = r.str();
      final len = r.f64();
      final c = chore(key);
      if (c == null) throw SnapError('chore $key is not in the slice');
      c
        ..length = len
        ..markEdited();
    }
    agentEpoch = r.int_();
    snapReads++;
    _byExactEpoch = -1;
    _byExact.clear();
    warm = r.boolean();
  }

  /// Forgets the reverse indexes [snapKeyOfChore] and the others build (at
  /// the start of each snapshot write).
  void snapResetKeys() {
    _choreKeys = null;
    _clipKeys = null;
    _skeletonKeys = null;
  }

  /// The cache key a loaded chore is held under, or null.
  String? snapKeyOfChore(ChoreData c) => (_choreKeys ??= {
    for (final e in _chores.entries) ?e.value: e.key,
    for (final e in _looseChores.entries) ?e.value.target: e.key,
  })[c];

  /// The cache key a loaded clip is held under, or null.
  String? snapKeyOfClip(Clip c) => (_clipKeys ??= {
    for (final e in _clips.entries) ?e.value: e.key,
    for (final e in _looseClips.entries) ?e.value.target: e.key,
  })[c];

  /// The stem a loaded skeleton is held under, or null.
  String? snapKeyOfSkeleton(SkeletonData s) => (_skeletonKeys ??= {
    for (final e in _skeletons.entries) ?e.value: e.key,
  })[s];

  /// The clip held under [key] ([snapKeyOfClip]), loading it if needed.
  Clip? snapClip(String key) {
    if (_clips[key] case final c?) return c;
    final i = key.indexOf('/');
    final stem = key.substring(0, i), anm = key.substring(i + 1);
    return stem == '_props' ? propClip(anm) : clip(stem, anm);
  }
}
