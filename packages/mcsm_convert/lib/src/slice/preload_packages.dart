part of 'slice_walk.dart';

/// The preload packages the exe loads beside a scene or a dialog: the
/// package named after the file, and its low-end variant for the lowest
/// render quality (`adv_x.scene.preloadpackagerts`,
/// `adv_x.scene_lowend.preloadpackagerts`; `x.dlog.preloadpackagertd`).
/// [LOCAL S2 archives: every scene and dialog package follows this naming]
List<String> _preloadPackageNames(String name, String ext) {
  final kind = switch (ext) {
    'scene' => 'preloadpackagerts',
    'dlog' => 'preloadpackagertd',
    _ => null,
  };
  if (kind == null) return const [];
  return ['$name.$kind', '${name}_lowend.$kind'];
}

/// The walk's S2 steps: S1 meshes embed no resources, and S1's slices
/// don't follow its preload packages (SliceSeason.preloadPackages).
extension _PreloadWalk on _Walk {
  /// An S2 mesh's embedded resources (its materials, PropertySets named by
  /// `mhMaterial`): their names are not files, and the textures they hold
  /// are followed as the mesh's own handles.
  void _meshResources(String name, MetaObject mesh) {
    final res = mesh.extra['internalResources'];
    if (res is! List) return;
    for (final (MetaSymbol sym, String _, Object? value)
        in res.cast<(MetaSymbol, String, Object?)>()) {
      embedded.add(sym.crc);
      for (final MapEntry(key: crc, value: type) in handleRefs(value).entries) {
        final n = input.nameOf(crc);
        if (n == null) {
          unnamed.putIfAbsent(crc, () => (name, type));
        } else {
          add(n, name);
        }
      }
    }
  }

  /// Adds the preload packages of a scene or dialog the boot holds. A
  /// dialog whose scene the walk lacks never runs in the slice (the slice
  /// ends where that scene opens), so its package stays out.
  void _addPreloadPackages(String name, String ext) {
    if (!preloadPackages) return;
    if (dialogHome[name.toLowerCase()] case final home?
        when ext == 'dlog' && !walkedScenes.contains(home.toLowerCase())) {
      return;
    }
    for (final p in _preloadPackageNames(name, ext)) {
      if (input.nameOf(crc64OfName(p)) case final String n) add(n, name);
    }
  }

  /// Every resource a preload package lists (`PreloadPackage::ResourceKey`
  /// anywhere in it): a file the boot holds joins the closure; an unknown
  /// name goes the way of an unnamed handle of its class (a sound event is
  /// a reference, anything else unresolved).
  void _preloadResources(String name, Object? root) {
    void visit(Object? v) {
      switch (v) {
        case final MetaObject o when o.type == 'PreloadPackage::ResourceKey':
          final sym = o['mResourceName'];
          final cls = o['mMetaClassDescriptionCrc'];
          if (sym is! MetaSymbol || sym.crc == 0) return;
          final n = input.nameOf(sym.crc);
          if (n != null) {
            add(n, name);
          } else {
            unnamed.putIfAbsent(
              sym.crc,
              () => (name, cls is MetaU64 ? cls.value : 0),
            );
          }
        case final MetaObject o:
          o.fields.values.forEach(visit);
          o.extra.values.forEach(visit);
        case final List l:
          l.forEach(visit);
        case final MetaMap m:
          for (final (k, val) in m.entries) {
            visit(k);
            visit(val);
          }
      }
    }

    visit(root);
  }
}
