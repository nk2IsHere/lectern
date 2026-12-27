// The slice's lazy loads: chores, clips and agent entries, prefetched on
// workers and evicted when the game never asked for them.
part of 'slice_index.dart';

extension SliceIndexCache on SliceIndex {
  void _used(String kind, String key) {
    if (_unused.isEmpty) return;
    final id = '$kind $key';
    final b = _unused.remove(id);
    if (b == null) return;
    unusedBytes -= b;
    _unusedAt.remove(id);
  }

  /// Drops the prefetched [kind] (`chore`, `clip`) entry [key] (as
  /// [choreKey] / [clipKey] / [propClipKey] give it) if the game never
  /// asked for it, so a later ask parses the file again (the same data):
  /// the preloader frees the branches a dialog didn't take. True when it
  /// was dropped (or its prefetch in flight will be).
  bool evict(String kind, String key) {
    final id = '$kind $key';
    if (_inflight.containsKey(id)) return _dropped.add(id);
    final b = _unused.remove(id);
    if (b == null) return false;
    _unusedAt.remove(id);
    unusedBytes -= b;
    (kind == 'chore' ? _chores : _clips).remove(key);
    return true;
  }

  /// Whether the [kind] entry [key] was prefetched and the game hasn't
  /// asked for it yet.
  bool isUnused(String kind, String key) => _unused.containsKey('$kind $key');

  /// [anm]'s clip for the skeleton [stem], parsed on a worker.
  Future<void> prefetchClip(
    String stem,
    String anm, {
    JobPriority priority = JobPriority.preload,
  }) {
    final key = '$stem/${lowerName(anm)}';
    if (_clips.containsKey(key) || _reviveClip(key) != null) {
      return Future.value();
    }
    return _prefetch(
      'clip',
      key,
      _clips,
      () => _find('animations/$stem', '${SliceIndex._stem(anm)}.glb'),
      SliceIndex._loadClip,
      priority,
    );
  }

  /// [anm]'s prop clip (a skeleton-less agent's), parsed on a worker.
  Future<void> prefetchPropClip(
    String anm, {
    JobPriority priority = JobPriority.preload,
  }) {
    final key = '_props/${lowerName(anm)}';
    if (_clips.containsKey(key) || _reviveClip(key) != null) {
      return Future.value();
    }
    return _prefetch(
      'clip',
      key,
      _clips,
      () => _find('animations/_props', '${SliceIndex._stem(anm)}.json'),
      SliceIndex._propLoader(SliceIndex._stem(anm)),
      priority,
    );
  }

  Future<void> _prefetch<T>(
    String kind,
    String key,
    Map<String, T?> cache,
    GameFile? Function() resolve,
    T? Function(GameFile f) load,
    JobPriority priority,
  ) {
    final pool = jobs;
    final id = '$kind $key';
    if (pool == null) return Future.value();
    final running = _inflight[id];
    if (running != null) return running;
    final file = resolve();
    if (file == null) return Future.value();
    final run = pool.run(
      SliceIndex._job(load, file),
      priority: priority,
      label: id,
    );
    _queuedRuns[id] = run;
    final f = run
        .then<void>(
          (r) {
            // A pool replaced or closed since (the session went), or
            // evicted while in flight: drop it.
            if (_dropped.remove(id)) return;
            if (!identical(jobs, pool)) return;
            if (cache.containsKey(key)) {
              // A synchronous load won the race: the game holds that entry
              // (never unused), but what it chains is still due, as if the
              // prefetch had stored it (perf: a recap chore Lua read early
              // never chained its nested chores, loaded at its play).
              final have = cache[key];
              onPrefetched?.call(
                kind,
                key,
                have is ChoreData ? have : null,
                priority,
              );
              return;
            }
            if (r is Clip) _changedClip(key, r)!.settle();
            if (r is ChoreData) _noteLeftOut(r);
            cache[key] = r;
            final bytes = _bytes(file);
            _unused[id] = bytes;
            _unusedAt[id] = _clipEpoch;
            unusedBytes += bytes;
            onPrefetched?.call(kind, key, r is ChoreData ? r : null, priority);
          },
          // A bad file caches nothing: the sync getter raises its error
          // where the game asks for it, as before.
          onError: (Object _) {},
        )
        .whenComplete(() {
          // (A block body: remove() returns this very future, and
          // whenComplete would wait on it.)
          _inflight.remove(id);
          _queuedRuns.remove(id);
        });
    _inflight[id] = f;
    return f;
  }

  /// The result of the prefetch [id] run on this isolate while its job still
  /// waits for a worker, else null. Its landing then finds the entry cached,
  /// as after a synchronous load that won the race.
  ({T? value})? _runHere<T>(String id) {
    final run = _queuedRuns[id];
    if (run == null) return null;
    return jobs?.runHere(run as Future<T?>);
  }

  /// Runs [load] of [file] on the pool and hands its result to [land]
  /// (nothing when the pool is gone or the load fails: the synchronous
  /// getter then loads it where the game asks).
  void _prefetchInto<T>(
    String id,
    GameFile file,
    T? Function(GameFile f) load,
    void Function(T? r) land,
    JobPriority priority,
  ) {
    final pool = jobs;
    if (pool == null || _inflight.containsKey(id)) return;
    final f = pool
        .run(SliceIndex._job(load, file), priority: priority, label: id)
        .then<void>((r) {
          if (identical(jobs, pool)) land(r);
        }, onError: (Object _) {})
        .whenComplete(() {
          _inflight.remove(id);
        });
    _inflight[id] = f;
  }

  /// The manifest entries of [agents] not decoded yet, decoded on a worker
  /// and kept (perf: a scene's entries decode in 5–20 ms; ScenePreload asks
  /// for them ahead of the scene's setup). [then] runs once they have landed,
  /// or at once without a job pool or when there is nothing to decode. The
  /// entries are the same either way: an entry read before its decode lands
  /// decodes itself (and the landing keeps that one).
  /// [spawn]: without a job pool, a one-off isolate decodes them (a
  /// player's scene host, whose index has no pool).
  Future<void> prefetchAgentJson(
    Iterable<SliceAgent> agents, {
    JobPriority priority = JobPriority.preload,
    void Function()? then,
    bool spawn = false,
  }) {
    final pool = jobs;
    final pending = [
      for (final a in agents)
        if (a._json == null && a._scan != null) a,
    ];
    if ((pool == null && !spawn) || pending.isEmpty) {
      then?.call();
      return Future.value();
    }
    final job = _decodeJob([
      for (final a in pending)
        Uint8List.fromList(
          Uint8List.sublistView(a._scan!.bytes, a._start, a._end),
        ),
    ]);
    final run = pool == null
        ? Isolate.run(job, debugName: 'agent entries')
        : pool.run(job, priority: priority, label: 'agent entries');
    return run
        .then<void>((maps) {
          if (!identical(jobs, pool)) return;
          for (var i = 0; i < pending.length && i < maps.length; i++) {
            pending[i]._json ??= maps[i];
          }
        }, onError: (Object _) {})
        .whenComplete(() => then?.call());
  }

  /// The worker's half of [prefetchAgentJson] (static: it must not capture
  /// this index).
  static List<Map<String, Object?>> Function() _decodeJob(
    List<Uint8List> entries,
  ) => () {
    final strings = <String, String>{};
    return [
      for (final e in entries)
        internJson(jsonDecode(utf8.decode(e)), strings)!
            as Map<String, Object?>,
    ];
  };

  /// [agentValueOf] of each of [agents] for each of [keys], computed on a
  /// worker from the manifest entries and the prop files (perf: what a
  /// scene's setup will play, known before the game loads its props); null
  /// without a pool. Values are the slice's JSON, as [agentValueOf] gives.
  Future<List<List<Object?>>>? agentValuesOnWorker(
    List<SliceAgent> agents,
    List<String> keys, {
    JobPriority priority = JobPriority.preload,
  }) {
    final pool = jobs;
    if (pool == null) return null;
    final job = _agentValuesJob(
      SliceSeed.of(root),
      [
        for (final a in agents)
          (
            (a.json['keys'] as Map?) ?? const {},
            [...(a.json['props'] as List? ?? const []).whereType<String>()],
          ),
      ],
      [for (final k in keys) (k, symbolOf(k))],
    );
    return pool.run(job, priority: priority, label: 'agent values');
  }

  /// The worker's half of [agentValuesOnWorker] (a static closure: it must
  /// not capture this index).
  static List<List<Object?>> Function() _agentValuesJob(
    SliceSeed seed,
    List<(Map<Object?, Object?>, List<String>)> agents,
    List<(String, String)> keys,
  ) => () {
    final root = seed.adopt();
    Map<String, GameFile>? listing;
    final merged = <String, Map<String, Object?>?>{};
    GameFile? find(String file) {
      final exact = sliceGameFile(root, 'json/prop/$file.json');
      if (exact != null) return exact;
      listing ??= {
        for (final f in sliceFiles(root, 'json/prop'))
          f.baseName.toLowerCase(): f,
      };
      return listing!['$file.json'.toLowerCase()];
    }

    // [SliceIndex._prop]: the parents' keys, then the file's own.
    Map<String, Object?>? prop(String file, Set<String> seen) {
      if (!seen.add(file.toLowerCase())) return null;
      final f = find(file);
      if (f == null) return null;
      final set =
          (jsonDecode(f.readAsString()) as Map)['root'] as Map? ?? const {};
      final out = <String, Object?>{};
      for (final p in (set['parents'] as List? ?? const []).cast<Map>()) {
        if (p['file'] case final String parent when parent.isNotEmpty) {
          out.addAll(prop(parent, seen) ?? const {});
        }
      }
      for (final p in (set['props'] as List? ?? const []).cast<Map>()) {
        out[(p['key'] as Map)[r'$sym'] as String] = p['value'];
      }
      return out;
    }

    return [
      for (final (own, props) in agents)
        [
          for (final (key, sym) in keys)
            () {
              if (own.containsKey(key)) return own[key];
              if (own.containsKey(sym)) return own[sym];
              for (final file in props) {
                final p = merged[file.toLowerCase()] ??= prop(file, {});
                if (p != null && p.containsKey(sym)) return p[sym];
              }
              return null;
            }(),
        ],
    ];
  };

  T _timed<T>(String kind, String name, T Function() load) {
    final f = onLoad, h = warm ? onHitch : null;
    if (f == null && h == null) return load();
    final sw = Stopwatch()..start();
    final r = load();
    final ms = sw.elapsedMicroseconds / 1000;
    f?.call(kind, name, ms);
    h?.call(kind, name, ms);
    return r;
  }

  void _askClip(String key) {
    if (_clipAsked[key] != _clipEpoch) _clipAsked[key] = _clipEpoch;
  }

  /// [key]'s clip let go and still alive, held again.
  Clip? _reviveClip(String key) {
    if (_looseClips.isEmpty) return null;
    final c = _looseClips.remove(key)?.target;
    if (c != null) _clips[key] = c;
    return c;
  }

  /// [key]'s chore let go and still alive, held again.
  ChoreData? _reviveChore(String key) {
    if (_looseChores.isEmpty) return null;
    final c = _looseChores.remove(key)?.target;
    if (c != null) _chores[key] = c;
    return c;
  }

  // alloc-cold: once per scene close.
  /// A shown 3D scene closed: the clips and chores the game has not asked
  /// for since the close before are let go (held weakly: [_looseClips],
  /// [_looseChores]; one a running chore holds comes back as itself), as the
  /// exe lets a closed scene's animations and chores go. Prefetched ones not
  /// asked for yet stay (the preloader's), and so do chores Lua changed and
  /// chores the game made ([putChore]). How many.
  int loosenClips() {
    _looseClips.removeWhere((_, w) => w.target == null);
    _looseChores.removeWhere((_, w) => w.target == null);
    final since = _clipEpoch++;
    var n = 0;
    _clips.removeWhere((key, c) {
      if (c == null || (_clipAsked[key] ?? -1) >= since) return false;
      if (_unused.containsKey('clip $key')) return false;
      _clipAsked.remove(key);
      _looseClips[key] = WeakReference(c);
      n++;
      return true;
    });
    _chores.removeWhere((key, c) {
      if (c == null || c.edited || _putChores.contains(key)) return false;
      if ((_choreAsked[key] ?? -1) >= since) return false;
      if (_unused.containsKey('chore $key')) return false;
      _choreAsked.remove(key);
      // Changed by Lua while let go (reached some other way than by name):
      // held again for good.
      c.onEdited ??= _pinEdited(key);
      _looseChores[key] = WeakReference(c);
      n++;
      return true;
    });
    return n;
  }

  // alloc-cold: once per chore let go.
  void Function(ChoreData) _pinEdited(String key) => (c) {
    _looseChores.remove(key);
    _chores[key] = c;
  };

  /// Let-gos so far ([loosenClips] counts them): shown scenes' closes and a
  /// long scene's every five minutes.
  int get closeCount => _clipEpoch;

  // alloc-cold: once per scene close.
  /// The prefetched entries the game has not asked for (`<kind> <key>`,
  /// as [evict] takes them) prefetched before close [count].
  List<String> unusedBefore(int count) => [
    for (final MapEntry(:key, :value) in _unusedAt.entries)
      if (value < count) key,
  ];

  /// [file]'s chore if it is loaded (never loads; the preloader's audio
  /// asks of chores already parsed).
  ChoreData? cachedChore(String file) {
    final key = lowerName(file);
    return _chores[key] ?? _looseChores[key]?.target;
  }

  /// Registers a chore the game builds at run time under [file], so it plays
  /// by name like a sliced one (a dialog Exchange's generated chore).
  void putChore(String file, ChoreData chore) {
    _chores[lowerName(file)] = chore;
    _putChores.add(lowerName(file));
  }

  Clip? _propClip(String anm) {
    final f = _find('animations/_props', '${SliceIndex._stem(anm)}.json');
    if (f == null) return null;
    try {
      return Clip.sidecarOnly(
        SliceIndex._stem(anm),
        jsonDecode(f.readAsString()) as Map<String, Object?>,
      );
    } on Object catch (e) {
      throw FormatException('$f: bad prop clip ($e)');
    }
  }

  /// The slice's chore files (`x.chore`) whose lower-case names start with
  /// [prefix] (lower case), from the folder's listing (read once).
  List<String> choresWithPrefix(String prefix) {
    _find('json/chore', '');
    return [
      for (final MapEntry(:key, :value) in _dirIndex['json/chore']!.entries)
        if (key.startsWith(prefix) && key.endsWith('.chore.json'))
          value.baseName.replaceFirst(
            RegExp(r'\.json$', caseSensitive: false),
            '',
          ),
    ];
  }

  static int _bytes(GameFile f) {
    try {
      return f.length;
    } on Object {
      return 0;
    }
  }
}
