part of 'session.dart';

extension GameSessionResources on GameSession {
  /// The slice's walk boxes named [name] (`json/wbox/<name>.json`), loaded
  /// once; null when missing or unreadable.
  WalkBoxes? walkBoxesNamed(String name) =>
      _walkBoxes.putIfAbsent(name.toLowerCase(), () {
        final files = _wboxFiles ??= {
          for (final f in sliceFiles(slice.root, 'json/wbox'))
            f.baseName.toLowerCase(): f,
        };
        final f = files['${name.toLowerCase()}.json'];
        if (f == null) {
          // The Lua or a prop names boxes the slice lacks: pathing and
          // direct control get none (PosOnWalkBoxes → (0,0,0)).
          runtime.log.add(runtime.time, 'warning', {
            'what': 'walk boxes $name not in the slice',
          });
          return null;
        }
        try {
          return WalkBoxes.load(
            (jsonDecode(f.readAsString()) as Map)['root'] as Map,
            single: runtime.engine.rules.walkBoxesSingle,
          );
        } on Object catch (e) {
          log('ScriptError: $name: unreadable walk boxes: $e');
          return null;
        }
      });

  /// The scene's walk boxes: its scene agent's "Walk Boxes" handle
  /// (scene+0x134, set by that key's callback).
  WalkBoxes? sceneWalkBoxes(GameScene sc) {
    final name = GameSession._handleFile(
      agentProps(sc.name).get(symbolOfLua('Walk Boxes'))?.value,
    );
    return name == null ? null : walkBoxesNamed(name);
  }

  /// The walk boxes [a] paths on: its "Walk Animator - Walk Boxes" if that
  /// loads, else its scene's (see formats/telltale/engine-api/walking.md,
  /// "Walk boxes").
  String? walkBoxesNameOf(GameAgent a) {
    final own = GameSession._handleFile(
      propsOf(a).get(symbolOfLua('Walk Animator - Walk Boxes'))?.value,
    );
    if (own != null && walkBoxesNamed(own) != null) return own;
    final scene = GameSession._handleFile(
      agentProps(a.scene.name).get(symbolOfLua('Walk Boxes'))?.value,
    );
    return scene != null && walkBoxesNamed(scene) != null ? scene : null;
  }

  /// The slice's fonts by file (`fonts/<stem>.json`), null when missing.
  TextFont? fontOf(String file) => _fonts.putIfAbsent(file.toLowerCase(), () {
    final dot = file.lastIndexOf('.');
    final stem = dot < 0 ? file : file.substring(0, dot);
    final f = sliceGameFile(slice.root, 'fonts/$stem.json');
    if (f == null) return null;
    return TextFont.fromJson(
      jsonDecode(f.readAsString()) as Map<String, Object?>,
    );
  });

  /// A slice texture's size in texels (sliceTextureInfo), null when
  /// missing: Text2's inline images take it.
  (double, double)? textureSize(String file) =>
      _textureSizes.putIfAbsent(file.toLowerCase(), () {
        final dot = file.lastIndexOf('.');
        final stem = dot < 0 ? file : file.substring(0, dot);
        final j = sliceTextureInfo(slice.root, stem);
        if (j == null) return null;
        return (
          (j['width'] as num? ?? 0).toDouble(),
          (j['height'] as num? ?? 0).toDouble(),
        );
      });

  WalkBoxes? walkBoxesOf(GameAgent a) {
    final n = walkBoxesNameOf(a);
    return n == null ? null : walkBoxesNamed(n);
  }

  /// The store's own resources (bundles, created files) in [location]
  /// (lower-case, e.g. `<user>`), else all; a bundle with no location is a
  /// `<User>` file, a sub-bundle lives in its parent.
  Iterable<String> storeNames([String? location]) sync* {
    final nested = {for (final k in resources.bundleChildren.values) ...k};
    for (final n in {
      ...resources.bundles.keys,
      ...resources.createdResources,
    }) {
      if (nested.contains(n)) continue;
      final loc =
          resources.resourceLocations[n] ??
          (n.endsWith('.bundle') ? '<user>' : null);
      if (location != null && loc != location) continue;
      yield fileOfCrc(symbolOfLua(n)) ?? n;
    }
  }

  /// Makes [file], put at [address], findable by Symbol, with its location.
  void registerResource(String file, String address) {
    _files[symbolOfLua(file)] = file;
    resources.registeredFiles.add(file);
    final loc = RegExp(r'^logical:(<[^>]*>)').firstMatch(address)?[1];
    if (loc != null) {
      resources.resourceLocations[file.toLowerCase()] = loc.toLowerCase();
    }
  }

  /// Resource files the slice has, by Symbol (props, scenes, dialogs, chores
  /// and scripts), plus those `Create` made.
  Map<int, String> get _files => resources._filesMade ??= () {
    final m = <int, String>{};
    void dir(String d, String suffix, [String ext = '']) {
      for (final e in sliceFiles(slice.root, d)) {
        final n = e.baseName;
        if (!n.endsWith(suffix)) continue;
        final name = n.substring(0, n.length - suffix.length) + ext;
        m[symbolOfLua(name)] = name;
      }
    }

    dir('json/prop', '.json');
    dir('json/chore', '.json');
    dir('json/wbox', '.json');
    dir('flows', '.flow.json', '.dlog');
    dir('scripts', '.luac', '.lua');
    dir('scripts', '.lua', '.lua');
    for (final sc in scenes.scenes) {
      m[symbolOfLua(sc.name)] = sc.name;
    }
    return m;
  }();

  /// The file a resource Symbol names, or null.
  String? fileOfCrc(int crc) => _files[crc];

  /// `Create(path)`: a new empty resource at the path's file name; false
  /// when it exists.
  bool createResource(String path) {
    final file = resourceFileOf(path);
    if (resourceName(file) != null) return false;
    final lower = file.toLowerCase();
    if (lower.endsWith('.prop')) {
      runtime.props.create(file);
    } else if (lower.endsWith('.bundle')) {
      resources.bundles.putIfAbsent(lower, () => {});
    } else {
      resources.createdResources.add(lower);
    }
    registerResource(file, path);
    return true;
  }

  /// A loadable resource's stored file name (with extension), or null:
  /// scenes, `.prop` sets, chores and scripts the slice has.
  String? resourceName(String address) {
    // An address names its file last (`logical:<User>/x.bundle`,
    // `ttcache://x.prop`).
    final name = resourceFileOf(address);
    final lower = name.toLowerCase();
    if (resources.createdResources.contains(lower) ||
        resources.bundles.containsKey(lower)) {
      return name;
    }
    if (lower.endsWith('.scene')) return scenes.sceneExact(name)?.name;
    if (lower.endsWith('.prop')) {
      return runtime.props.resource(name) == null ? null : name;
    }
    if (lower.endsWith('.chore')) {
      // A master cut is embedded: no name of its own [ORACLE].
      if (slice.masterCutOwner(name) != null) return null;
      return slice.chore(name) == null ? null : name;
    }
    if (lower.endsWith('.dlog')) return dialogs.byName(name)?.dlog;
    // The shipped choice logs (estores/); user stores are created ones.
    if (lower.endsWith('.estore')) {
      return events.store(name) == null ? null : name;
    }
    if (lower.endsWith('.wbox')) {
      return walkBoxesNamed(name) == null ? null : name;
    }
    if (lower.endsWith('.lua')) {
      return luaHost.readResource(name) == null ? null : name;
    }
    // Any other file the slice holds: a skeleton, mesh, texture or clip
    // named by a property handle. ResourceGetName loads the handle's object
    // and returns its name (see formats/telltale/engine-api/frame.md,
    // "ResourceGetName"); Mouth.lua builds its mouth keys
    // from the "Skeleton File" handle's name, MeshRandomizer.lua and
    // BlockBuilding.lua read "D3D Mesh List" names, Crafting.lua a texture's.
    return slice.fileNamed(name) ?? (_borrowed(name) ? name : null);
  }

  // alloc-cold: once per name that the slice lacks.
  /// Whether a mod borrows the mesh or the texture [name] for the slice, whose
  /// lists do not have it.
  bool _borrowed(String name) {
    final dot = name.lastIndexOf('.');
    if (dot < 0) return false;
    final stem = name.substring(0, dot);
    return switch (name.substring(dot).toLowerCase()) {
      '.d3dmesh' => sliceBorrows(slice.root, 'meshes/$stem.glb'),
      '.d3dtx' => sliceBorrows(slice.root, 'textures/$stem.ktx2'),
      _ => false,
    };
  }
}

/// The user store's bundles and saves, the agent locations a loaded save
/// still has to apply, and the files and resources Lua made.
class SessionResources {
  /// The user store's save bundles: bundle → resource name → set.
  final bundles = <String, Map<String, PropSet>>{};

  /// The entry count of each bundle map as the store loaded it (snapshots
  /// name an unchanged one by its bundle).
  final _storeBundleSizes = Expando<int>('store bundle size');

  /// Records [m] as the store loaded it ([bundles]).
  void snapStoreBundle(Map<String, PropSet> m) =>
      _storeBundleSizes[m] = m.length;

  /// Each bundle's `default.save` (SaveGame), by bundle.
  final saveGames = <String, SaveGame>{};

  /// The location `Create` put a resource in (`logical:<User>/x` →
  /// `<user>`), by lower-case name; a bundle with none is a `<User>` file.
  final resourceLocations = <String, String>{};

  /// Sub-bundles `BundleCreateResource` made, by parent bundle.
  final bundleChildren = <String, Set<String>>{};

  /// The loaded save's agent locations not yet applied (request +0x28):
  /// agent setup applies and drops them (see formats/telltale/engine-api/
  /// saves.md, "Loading").
  final pendingLocations = <SavedLocation>[];

  /// Runtime sets SaveGame marked unsaveable (PropertySet +0x4 bit 9):
  /// agents of an "Exclude From Save Games" scene, "Scene: Transient" ones.
  final noSaveSets = <String>{};

  /// The files [registerResource] added, in order (snapshots).
  final registeredFiles = <String>[];

  /// Resources `Create` made that aren't property sets (bundles), by
  /// lower-case name.
  final createdResources = <String>{};

  Map<int, String>? _filesMade;
}
