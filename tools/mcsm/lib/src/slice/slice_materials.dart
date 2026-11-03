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
  /// S2's compiled materials, as their typed mirror (materialToJson,
  /// formats/s2/materials.md "The mirror"): one `materials/<file>.json` per
  /// prop or mesh that holds any, which the look's shaders read. S1 has no
  /// such values.
  void _materials() {
    final names = [...?g.files['prop'], ...?g.files['d3dmesh']]..sort();
    for (final n in names) {
      final MetaFile f;
      try {
        f = need(n);
      } on TelltaleFormatError {
        continue; // the record or mesh asset reports it
      }
      final found = materialValues(f.root);
      if (found.isEmpty) continue;
      asset(n, 'material', () {
        final symbols = fileSymbolNames(f, recordNames);
        final rel = 'materials/${safeFileName(n)}.json';
        write(
          rel,
          utf8.encode(
            jsonText({
              'source': n,
              'materials': [
                for (final (where, key, value) in found)
                  {
                    'resource': ?where,
                    'resourceName': ?(where == null
                        ? null
                        : symbols.nameOf(_hexToInt(where))),
                    'key': symbols.nameOf(key) ?? hex64(key),
                    'material': materialToJson(value, names: symbols),
                  },
              ],
            }),
          ),
        );
        return [rel];
      });
    }
  }
}
