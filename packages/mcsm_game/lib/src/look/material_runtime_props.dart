import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:prismarine_jobs/prismarine_jobs.dart';

import '../lua/objects.dart' show symbolOfLua;

/// The runtime property sets an agent's T3 meshes give it: each material
/// instance's `<material name>_runtime.prop` (the T3MaterialData's
/// `mRuntimePropertiesName`) holds its runtime keys (`mRuntimeName`, the
/// material name with ` - ` and the parameter's own name, such as
/// `material_skM1_jesse201_body_skM1_jesse201_clothesA_M - Diffuse
/// Texture`) at the material's values, and becomes a parent of the agent's
/// properties when its meshes are set up. Lua finds and sets them there
/// (PlayerChoice_SetAllTextures), and a set reaches the draw through the
/// material's watch of the runtime key on the agent
/// (formats/s2/materials.md "Runtime properties").
class MaterialRuntimeProps {
  MaterialRuntimeProps(this.runtime)
    : _assets = SliceAssets(runtime.slice.root);
  final Runtime runtime;
  final SliceAssets _assets;

  /// The runtime sets by material name (16 hex digits): one per material
  /// instance name, shared by the agents that draw it, as the exe's named
  /// resource is.
  final _sets = <String, PropSet?>{};

  /// Reads the slice's rigs' material props ahead, off this isolate
  /// (SliceAssets.warmRigs): the first scene's character materials need
  /// them.
  void warmRigs() => _assets.warmRigs();

  /// [entry]'s meshes' stems, in its mesh order.
  /// [entry]'s mesh stems as its manifest lists them.
  static Iterable<String> stemsOf(SliceAgent entry) => _stems(entry);

  static Iterable<String> _stems(SliceAgent entry) sync* {
    for (final m in (entry.json['meshes'] as List?) ?? const []) {
      if (m is! Map || m['mesh'] is! String) continue;
      yield (m['mesh'] as String).replaceFirst(_d3dmesh, '');
    }
  }

  static final _d3dmesh = RegExp(r'\.d3dmesh$', caseSensitive: false);

  static final _meshKey = symbolOfLua('D3D Mesh');
  static final _meshListKey = symbolOfLua('D3D Mesh List');

  /// The mesh stems [props] name: `D3D Mesh`, then each of `D3D Mesh List`
  /// (handles with their file, or the file name itself).
  static Iterable<String> _propStems(PropSet props) sync* {
    String? stem(Object? v) => switch (v) {
      {'file': final String f} => f.replaceFirst(_d3dmesh, ''),
      final String f when f.contains('.') => f.replaceFirst(_d3dmesh, ''),
      _ => null,
    };
    if (stem(props.get(_meshKey)?.value) case final s?) yield s;
    if (props.get(_meshListKey)?.value case final List<Object?> list) {
      for (final v in list) {
        if (stem(v) case final s?) yield s;
      }
    }
  }

  /// Reads [entry]'s meshes and materials as [attach] will, and makes no
  /// set: a scene's preload reads them between frames, so its add finds
  /// them read, as the exe loads an added scene's resources in the
  /// background (formats/s2/exe.md "Background loads").
  void prefetch(SliceAgent entry) {
    for (final stem in _stems(entry)) {
      _runtimeOf(stem);
    }
  }

  /// Each mesh's materials as [attach] needs them, by stem: per material
  /// its name and its runtime keys at their values in its chain, in the
  /// material's order (null: none read); taken once, after which the
  /// mesh's material reads (its head's material records and embedded
  /// props, the compiled materials and their chains) go from [_assets]:
  /// a scene's read-ahead takes every mesh of every scene its dialogs may
  /// load, and their chains held the decoded material props (~400 MB by
  /// Ep202's menu).
  // alloc: the cache itself, made once with the session.
  final _meshes = <String, List<_MaterialRuntime?>?>{};

  // alloc-cold: a mesh's first ask.
  List<_MaterialRuntime?>? _runtimeOf(String stem) {
    if (_meshes.containsKey(stem)) return _meshes[stem];
    final handles = _assets.materialHandles(stem);
    if (handles == null) return _meshes[stem] = null;
    final out = <_MaterialRuntime?>[];
    for (var i = 0; i < handles.length; i++) {
      final found = _assets.materialOf(stem, handles, i);
      if (found == null) {
        out.add(null);
        continue;
      }
      final SliceMaterial(compiled: m, :chain) = found;
      out.add((
        name: m.name,
        values: [
          for (final MapEntry(key: name, value: runtimeName)
              in m.runtime.entries)
            if (chain(name) case final v?) (runtimeName, v),
        ],
        hasRuntime: m.runtime.isNotEmpty,
        diffuse: _diffuseOf(m.runtime, chain),
        moves: _movesOf(m.runtime),
      ));
    }
    _assets.forgetMaterials(stem, handles.length);
    return _meshes[stem] = out;
  }

  static final _diffuseKey = symbolOfLua('Material - Diffuse Texture');
  static final _visibleKey = symbolOfLua('Material - Visible');
  static final _colorKey = symbolOfLua('Material - Diffuse Color');

  /// The stem of the texture that [runtime]'s material draws as its diffuse
  /// texture in [chain], with the keys of its runtime properties for that
  /// texture, for the material's visibility and for its diffuse colour, null
  /// for none.
  // alloc-cold: a mesh's first ask.
  static _Diffuse? _diffuseOf(
    Map<String, String> runtime,
    Object? Function(String) chain,
  ) {
    String? texture;
    int? textureKey, visibleKey, colorKey;
    for (final MapEntry(key: name, value: runtimeName) in runtime.entries) {
      final key = PropertyStore.parseKey(name);
      if (key == _visibleKey) visibleKey = PropertyStore.parseKey(runtimeName);
      if (key == _colorKey) colorKey = PropertyStore.parseKey(runtimeName);
      if (key != _diffuseKey) continue;
      texture = _stemOf(chain(name));
      textureKey = PropertyStore.parseKey(runtimeName);
    }
    return texture == null ? null : (texture, textureKey, visibleKey, colorKey);
  }

  static final _moveNames = [
    symbolOfLua('Material - Diffuse Move U'),
    symbolOfLua('Material - Diffuse Move V'),
    symbolOfLua('Material - Diffuse Scale U'),
    symbolOfLua('Material - Diffuse Scale V'),
  ];

  /// The keys of [runtime]'s properties that move its diffuse texture along
  /// u and v and scale it along u and v, 0 for one it lacks, null for none
  /// [LOCAL S2 ui_quicktimeEvent_promptKeyboardQ.d3dmesh,
  /// ui_quicktimeEvent_promptShowTimedKeyboardLeft.chore].
  // alloc-cold: a mesh's first ask.
  static List<int>? _movesOf(Map<String, String> runtime) {
    List<int>? keys;
    for (final MapEntry(key: name, value: runtimeName) in runtime.entries) {
      final i = _moveNames.indexOf(PropertyStore.parseKey(name));
      if (i < 0) continue;
      (keys ??= List<int>.filled(4, 0))[i] = PropertyStore.parseKey(
        runtimeName,
      );
    }
    return keys;
  }

  /// The keys that move and scale the diffuse texture of each material of
  /// mesh [stem] that has them ([_movesOf]), with that texture's stem. Null
  /// when the slice has no material records for the mesh.
  // alloc-cold: a mesh's first ask, the list made once per agent read.
  List<(String, List<int>)>? diffuseMoves(String stem) {
    final materials = _runtimeOf(stem);
    if (materials == null) return null;
    // alloc: the list, once per agent read
    final out = <(String, List<int>)>[];
    for (final m in materials) {
      final d = m?.diffuse, k = m?.moves;
      // alloc: a material's entry, once per agent read
      if (d != null && k != null) out.add((d.$1, k));
    }
    return out;
  }

  static String? _stemOf(Object? v) {
    final f = switch (v) {
      {'file': final String f} => f,
      _ => null,
    };
    if (f == null) return null;
    final dot = f.lastIndexOf('.');
    return dot < 0 ? f : f.substring(0, dot);
  }

  /// The diffuse texture of each material of mesh [stem], by its stem,
  /// with the keys of the runtime properties that set it, that show or
  /// hide the material and that set its diffuse colour (null without one). Null when the slice has no
  /// material records for the mesh.
  // alloc-cold: a mesh's first ask, the list made once per agent read.
  List<(String, int?, int?, int?)>? diffuseTextures(String stem) {
    final materials = _runtimeOf(stem);
    if (materials == null) return null;
    // alloc: the list, once per agent read
    return [for (final m in materials) ?m?.diffuse];
  }

  // alloc-cold: once per scene preloaded or read ahead.
  /// Reads [entries]' meshes' glb heads on [pool]'s workers, a few dozen
  /// meshes a job, for [attach] to find: a scene add's agent setup reads
  /// every mesh's head (BeaconTown: ~2,400 meshes, ~58 MB of JSON), which
  /// the exe reads on its loading thread while the shown scene plays
  /// (formats/s2/exe.md "Background loads").
  Future<void> prefetchOnWorkers(
    Iterable<SliceAgent> entries,
    JobPool pool, {
    JobPriority priority = JobPriority.preload,
  }) {
    final jobs = <Future<void>>[];
    final stems = <String>[];
    for (final stem in {for (final e in entries) ..._stems(e)}) {
      if (_assets.hasHead(stem)) continue;
      // A head a read-ahead has on the workers already is waited for, not
      // read again.
      if (_reading[stem] case final job?) {
        jobs.add(job);
      } else {
        stems.add(stem);
      }
    }
    final seed = SliceSeed.of(runtime.slice.root);
    for (var at = 0; at < stems.length; at += 48) {
      final part = stems.sublist(at, math.min(at + 48, stems.length));
      late final Future<void> job;
      job = pool
          .run(_headsJob(seed, part), priority: priority, label: 'mesh heads')
          .then((heads) {
            for (var i = 0; i < part.length; i++) {
              if (heads[i] case final h?) {
                final bones = h.remove('bones')! as List;
                runtime.slice.seedMeshBones(part[i], {
                  for (final b in bones) b as String,
                });
                _assets.seedHead(part[i], h);
              }
            }
          }, onError: (Object _) {})
          .whenComplete(() {
            _loading.remove(job);
            for (final stem in part) {
              _reading.remove(stem);
            }
          });
      if (priority != JobPriority.background) _loading.add(job);
      for (final stem in part) {
        _reading[stem] = job;
      }
      jobs.add(job);
    }
    return Future.wait(jobs);
  }

  /// A preloaded [scene]'s reads ahead of its add (ScenePreload): its
  /// agents' entries decoded, their meshes' heads read on [pool]'s workers
  /// ([prefetchOnWorkers]), then their materials read between frames
  /// ([defer]: the preloader's pump), so the add reads none; [loading]
  /// covers them.
  void preloadScene(
    String scene,
    JobPool pool,
    void Function(void Function() work) defer,
  ) {
    final slice = runtime.slice;
    final agents = [...slice.sceneAgents(scene)];
    late final Future<void> chain;
    chain = slice
        .prefetchAgentJson(agents)
        .then((_) => prefetchOnWorkers(agents, pool))
        .then((_) {
          for (final a in agents) {
            defer(() => prefetch(a));
          }
        }, onError: (Object _) {})
        .whenComplete(() => _loading.remove(chain));
    _loading.add(chain);
  }

  final _loading = <Future<void>>{};

  /// The heads on the workers now, by mesh stem.
  final _reading = <String, Future<void>>{};

  /// The scenes [readAhead] began, by lower-case name.
  final _readAhead = <String>{};

  /// [scene]'s reads as [preloadScene] makes them, begun once the scene
  /// whose dialogs load it is opened or added
  /// (GameSessionReadAhead.readAheadFrom), long before its ScenePreload
  /// asks one frame ahead of its add: the heads on one background worker,
  /// then the materials between frames ([defer]).
  /// Nothing waits on them; the scene's own preload later waits for the
  /// heads still on the workers and reads only what is left. They fill
  /// caches only, as the exe's loading thread reads a scene's resources
  /// while the shown scene plays (formats/s2/exe.md "Background loads").
  void readAhead(
    String scene,
    JobPool pool,
    void Function(void Function() work) defer,
  ) {
    if (!_readAhead.add(scene.toLowerCase())) return;
    final slice = runtime.slice;
    final agents = [...slice.sceneAgents(scene)];
    if (agents.isEmpty) return;
    slice
        .prefetchAgentJson(agents, priority: JobPriority.background)
        .then(
          (_) =>
              prefetchOnWorkers(agents, pool, priority: JobPriority.background),
        )
        .then((_) {
          for (final a in agents) {
            defer(() => prefetch(a));
          }
        }, onError: (Object _) {});
  }

  // alloc-cold: a diagnostics line now and then.
  /// Its caches' sizes, for the player's memory census (MCSM_MEM_LOG).
  String get census =>
      'material meshes ${_meshes.length}, sets ${_sets.length}, read ahead '
      '${_readAhead.length}; ${_assets.census}';

  /// The head reads [prefetchOnWorkers] has running; null when none.
  Future<void>? get loading => _loading.isEmpty
      ? null
      : Future.wait(_loading.toList()).then((_) {}, onError: (Object _) {});

  /// The worker's half of [prefetchOnWorkers] (static: it must not capture
  /// the runtime): each mesh's head cut to what the material reads take,
  /// with its bone list.
  static List<Map<String, Object?>?> Function() _headsJob(
    SliceSeed seed,
    List<String> stems,
  ) => () {
    final root = seed.adopt();
    return [
      for (final stem in stems)
        switch (sliceGameFile(root, 'meshes/$stem.glb')) {
          final f? => cutHead(f),
          null => null,
        },
    ];
  };

  // alloc-cold: a worker's read of mesh heads.
  /// Mesh glb [f]'s head cut to what the material reads of this class take:
  /// the streams mesh's name and materials, each glTF material's compiled
  /// record (its `MCSM_telltale_material` extension) and embedded material
  /// props (`extras.material`), and the bone list under `bones`. Of an
  /// embedded compiled material (`__T3MaterialData__`) only its name is
  /// kept. The materials' looks, which these reads do not take, are left
  /// out, and a read of the cut head finds no look. The head is walked in
  /// place and only these members are decoded.
  static Map<String, Object?> cutHead(GameFile f) {
    final top = f.range(0, 20);
    final n = ByteData.sublistView(top).getUint32(12, Endian.little);
    final scan = JsonScan(f.range(20, n));
    Object? meshes, materials;
    scan.members(scan.skipWs(0), (key, s, e) {
      switch (key) {
        case 'meshes':
          meshes = scan.decode(s, e);
        case 'materials':
          materials = scan.decode(s, e);
      }
    });
    final ms = (meshes as List? ?? const []).cast<Map>();
    final mats = materials;
    return <String, Object?>{
      'meshes': [
        for (final m in ms)
          if ((m['name'] as String? ?? '').endsWith(' streams'))
            {
              'name': m['name'],
              'extras': {'materials': (m['extras'] as Map)['materials']},
            },
      ],
      if (mats is List) 'materials': [for (final m in mats) _cutMaterial(m)],
      // Its bone list, as SliceIndex.meshJoints reads it.
      'bones': [
        for (final m in ms)
          for (final b
              in ((m['extras'] as Map?)?['bones'] as List?) ?? const [])
            if (b is String) b,
      ],
    };
  }

  /// [cutHead]'s glTF material [m].
  static Object? _cutMaterial(Object? m) {
    if (m is! Map) return m;
    final record = (m['extensions'] as Map?)?[materialExtension];
    final embedded = (m['extras'] as Map?)?['material'];
    final props = embedded is Map ? embedded['properties'] : null;
    if (props is Map) {
      final data = props['__T3MaterialData__'];
      if (data is Map && data['value'] is Map) {
        props['__T3MaterialData__'] = <String, Object?>{
          'value': <String, Object?>{
            'mMaterialName': (data['value'] as Map)['mMaterialName'],
          },
        };
      }
    }
    return <String, Object?>{
      if (record != null) 'extensions': {materialExtension: record},
      if (embedded != null) 'extras': {'material': embedded},
    };
  }

  // alloc-cold: an agent's setup, not a steady frame
  /// Adds the runtime sets of [entry]'s meshes to [props], in mesh then
  /// material order. An agent the game makes at run time (AgentCreate: the
  /// menus' legend buttons) has no manifest mesh list; its meshes are its
  /// properties' `D3D Mesh`, then `D3D Mesh List`, as its render object's
  /// setup reads them, so its keys are there for its setup Lua too
  /// (LegendButton.lua's `material_ui_base - Move Mesh`).
  /// [formats/s2/materials.md]
  void attach(SliceAgent entry, PropSet props) {
    final listed = _stems(entry);
    for (final stem in listed.isEmpty ? _propStems(props) : listed) {
      final materials = _runtimeOf(stem);
      if (materials == null) continue;
      for (final m in materials) {
        if (m == null) continue;
        final set = _sets.putIfAbsent(m.name, () => _build(m));
        if (set != null) props.addParent(set);
      }
    }
  }

  /// Material [m]'s runtime set: each runtime key at the value its
  /// parameter has in the material's chain; null without runtime keys.
  PropSet? _build(_MaterialRuntime m) {
    if (!m.hasRuntime) return null;
    final name = 'material-runtime:${m.name}';
    // A restored session has the set from its snapshot, with the values
    // that Lua gave it since its build.
    if (runtime.props.namedOrNull(name) case final restored?) return restored;
    final set = runtime.props.named(name);
    for (final (runtimeName, v) in m.values) {
      set.put(
        PropertyStore.parseKey(runtimeName),
        PropValue(inferPropType(v), v),
      );
    }
    return set;
  }
}

/// A mesh material's name and its runtime keys at their values
/// (MaterialRuntimeProps._runtimeOf); [hasRuntime]: whether it names any.
typedef _MaterialRuntime = ({
  String name,
  List<(String, Object)> values,
  bool hasRuntime,
  _Diffuse? diffuse,
  List<int>? moves,
});

/// A material's diffuse texture by its stem, with the keys of the runtime
/// properties that set it, that show or hide the material and that set its
/// diffuse colour.
typedef _Diffuse = (String, int?, int?, int?);
