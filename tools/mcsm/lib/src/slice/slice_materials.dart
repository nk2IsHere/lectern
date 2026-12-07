part of 'slice_job.dart';

/// Every `T3MaterialData` value in [root]: `(where, key, value)`, `where`
/// naming the embedded resource that holds it (16 hex digits of its name)
/// or null for the file's own PropertySet.
List<(String?, int, MetaObject)> materialValues(Object? root) {
  final out = <(String?, int, MetaObject)>[];
  void visit(Object? v, String? where) {
    switch (v) {
      case final MetaPropertySet p:
        for (final g in p.groups) {
          for (final (k, value) in g.entries) {
            if (g.typeName == 'T3MaterialData' && value is MetaObject) {
              out.add((where, k, value));
            } else {
              visit(value, where);
            }
          }
        }
        visit(p.embedded, where);
      case final MetaObject o:
        for (final x in o.fields.values) {
          visit(x, where);
        }
        for (final x in o.extra.values) {
          // An S2 mesh's embedded resources: (name, type, value).
          if (x is List && x.every((e) => e is (MetaSymbol, String, Object?))) {
            for (final (MetaSymbol name, String _, Object? value)
                in x.cast<(MetaSymbol, String, Object?)>()) {
              visit(value, hex64(name.crc));
            }
          } else {
            visit(x, where);
          }
        }
      case final List l:
        for (final x in l) {
          visit(x, where);
        }
      case final MetaMap m:
        for (final (_, x) in m.entries) {
          visit(x, where);
        }
    }
  }

  visit(root, null);
  return out;
}

extension _SliceMaterials on SliceRun {
  /// S2's compiled materials (formats/s2/materials.md "In a slice"): each one's
  /// record of named values (materialRecord) in its mesh's glTF material, or
  /// in a materials-only `.gltf` for a material prop or a mesh with no file.
  /// S1 has no such values.
  Future<void> _materials() async {
    final names = [...?g.files['prop'], ...?g.files['d3dmesh']]..sort();
    // A file that does not read is left to its record or mesh asset. A file
    // without materials has no asset.
    await pool.run(
      names.length,
      (i) => PoolJob('material', const [], (names[i], dir)),
      (i, out, error, stack) {
        if (error == null && out!.value == null) return;
        asset(names[i], 'material', () {
          if (error != null) Error.throwWithStackTrace(error, stack!);
          final (rel, bytes) = out!.files.single;
          write(rel, bytes);
          materialCrcs.addAll(out.value! as List<int>);
          return [rel];
        });
      },
    );
  }

  /// Whether a mesh file is lightmapped in the slice's scenes: its name CRC
  /// in a MeshSceneLightmapData of an agent's own keys or its props.
  bool Function(String) _lightmapped() {
    final roots = <Object?>[
      for (final a in g.agents) ...[
        a.localProps,
        for (final p in a.props) input.root(p),
      ],
    ];
    final crcs = lightmappedMeshes(roots);
    return (mesh) => crcs.contains(crc64OfName(mesh));
  }

  /// S2's translated shaders for the slice's materials and the frame
  /// (slice_shaders.dart); the bundle is built after the slice
  /// (shader_bundle.dart).
  void _shaders() {
    if (!SliceSeason.of(inst.profile).shaders) return;
    asset('shaders', 'shaders', () {
      final s = writeEffectShaders(
        vfs: vfs,
        dir: dir,
        materialCrcs: materialCrcs,
        drawable: drawablePasses(dir, lightmapped: _lightmapped()),
      );
      for (final MapEntry(key: id, value: why) in s.failed.entries) {
        warnings.add('shader $id not translated: $why');
      }
      for (final what in s.refused) {
        warnings.add('not native yet: $what');
      }
      return ['shaders/programs'];
    });
  }

  /// The translated programs out of the slice once the materials stage has
  /// read their bodies: into the oracle folder ([oracleShaders]) with the
  /// list of the stages that are not native, else away. The slice keeps
  /// the keys of its programs and the frame buffers' layout.
  void _translatedOut() {
    for (final rel in const ['shaders/programs', 'shaders/not_native.txt']) {
      final from = '$dir/$rel';
      final type = FileSystemEntity.typeSync(from);
      if (type == FileSystemEntityType.notFound) continue;
      if (oracleShaders case final oracle?) {
        final to = '$oracle/${dir.split('/').last}/$rel';
        if (FileSystemEntity.typeSync(to) != FileSystemEntityType.notFound) {
          Directory(to).existsSync()
              ? Directory(to).deleteSync(recursive: true)
              : File(to).deleteSync();
        }
        Directory(to).parent.createSync(recursive: true);
        type == FileSystemEntityType.directory
            ? Directory(from).renameSync(to)
            : File(from).renameSync(to);
      } else {
        type == FileSystemEntityType.directory
            ? Directory(from).deleteSync(recursive: true)
            : File(from).deleteSync();
      }
    }
  }

  /// The glTF form of S2's materials beside their records
  /// (formats/port/material-extension.md), from the Mesh bodies that
  /// [_shaders] wrote.
  void _gltfMaterials() {
    final textures = {
      for (final t in g.files['d3dtx'] ?? const <String>{}) t.toLowerCase(): t,
    };
    int? samplerState(String file) {
      final name = textures[file.toLowerCase()];
      if (name == null) return null;
      return (texInfo[name.toLowerCase()] ??= TextureFlagsOf.of(
        TextureInfo.fromMeta(need(name)),
      )).sampler;
    }

    if (!SliceSeason.of(inst.profile).shaders) {
      // S1's meshes and rigs, from its material classification.
      asset('materials', 'gltf materials', () {
        // The glbs are the meshes' and the rigs' outputs.
        writeD3dMeshGltfMaterials(
          dir,
          write: write,
          samplerState: samplerState,
        );
        return const [];
      });
      return;
    }
    asset('materials', 'gltf materials', () {
      final s = writeGltfMaterials(
        dir,
        write: write,
        propRoot: (prop) {
          try {
            // Through JSON text, as the record that the player reads.
            final f = need(prop);
            final json =
                jsonDecode(
                      jsonText(
                        metaFileToJson(
                          f,
                          names: fileSymbolNames(f, recordNames),
                        ),
                      ),
                    )
                    as Map;
            return (json['root'] as Map).cast<String, Object?>();
          } on TelltaleFormatError {
            return null;
          }
        },
        samplerState: samplerState,
        name: (key) => recordNames.nameOf(hexToInt(key)),
      );
      for (final m in s.missing) {
        warnings.add('material $m: no record or chain');
      }
      return [...s.surfaces, ...s.valueFiles];
    });
  }
}
