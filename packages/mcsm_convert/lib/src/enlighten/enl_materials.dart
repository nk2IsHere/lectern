import 'package:telltale/telltale.dart';

/// The Enlighten keys of a mesh material, as the exe's material instance
/// reads them (formats/s2/enlighten.md "Materials"), with their slice names.
const enlightenMaterialKeys = {
  'albedoColor': 'Material - Enlighten Albedo Color',
  'albedoIntensity': 'Material - Enlighten Albedo Intensity',
  'emissiveColor': 'Material - Enlighten Emissive Color',
  'emissiveIntensity': 'Material - Enlighten Emissive Intensity',
  'transparency': 'Material - Enlighten Transparency',
};

final _materialData = crc64OfName('__T3MaterialData__');

MetaObject? _t3Material(MetaPropertySet p) {
  for (final g in p.groups) {
    for (final (k, v) in g.entries) {
      if (k == _materialData && v is MetaObject) return v;
    }
  }
  return null;
}

/// The runtime name of [key] for a material: its own T3MaterialData's
/// runtime properties, else each parent that has a T3MaterialData, depth
/// first in parent order; 0 for none.
int _runtimeName(
  MetaObject? own,
  List<int> parents,
  int key,
  MetaPropertySet? Function(int crc) load,
) {
  for (final rp in (own?['mRuntimeProperties'] as List? ?? const [])) {
    if (rp is MetaObject && (rp['mName'] as MetaSymbol?)?.crc == key) {
      return (rp['mRuntimeName'] as MetaSymbol?)?.crc ?? 0;
    }
  }
  for (final p in parents) {
    final ps = load(p);
    final md = ps == null ? null : _t3Material(ps);
    if (md == null) continue;
    final n = _runtimeName(md, ps!.parents, key, load);
    if (n != 0) return n;
  }
  return 0;
}

Object? _json(Object? v) => switch (v) {
  final List l => [for (final x in l) (x as num).toDouble()],
  final num n => n.toDouble(),
  _ => null,
};

/// The material property sets a D3DMesh embeds: (resource Symbol, set),
/// in file order (the resource is the mesh material's `mhMaterial`).
List<(int, MetaPropertySet)> meshMaterialSets(Object? root) {
  final out = <(int, MetaPropertySet)>[];
  if (root is! MetaObject) return out;
  for (final x in root.extra.values) {
    if (x is! List || !x.every((e) => e is (MetaSymbol, String, Object?))) {
      continue;
    }
    for (final (MetaSymbol name, String _, Object? value)
        in x.cast<(MetaSymbol, String, Object?)>()) {
      if (value is MetaPropertySet && _t3Material(value) != null) {
        out.add((name.crc, value));
      }
    }
  }
  return out;
}

/// One mesh material's Enlighten entry for the slice: per key the value
/// through the material's property chain and, when a T3MaterialData of the
/// chain maps the key to a runtime name, that name (the agent's value under
/// it wins at run time).
Map<String, Object?> enlightenMaterialEntry(
  int resource,
  MetaPropertySet set,
  MetaPropertySet? Function(int crc) load,
) {
  final chain = PropChain(load);
  final own = _t3Material(set);
  return {
    'material': hex64(resource),
    for (final MapEntry(key: name, value: key) in enlightenMaterialKeys.entries)
      name: {
        'value': _json(chain.lookup(set, key)?.value),
        if (_runtimeName(own, set.parents, crc64OfName(key), load) case final r
            when r != 0)
          'runtime': hex64(r),
      },
  };
}

/// A scene's Enlighten material table (`enlighten/<scene>/materials.json`,
/// formats/port/slice.md "Enlighten"): for each mesh agent the scene's
/// systems name (by its name's Symbol), the Enlighten entries of every
/// material of its meshes.
Map<String, Object?> enlightenMaterials({
  required Set<int> instances,
  required Iterable<(String agent, List<String> meshes)> agents,
  required Object? Function(String mesh) meshRoot,
  required MetaPropertySet? Function(int crc) load,
}) {
  final out = <String, Object?>{};
  for (final (agent, meshes) in agents) {
    if (!instances.contains(crc64OfName(agent))) continue;
    final entries = [
      for (final m in meshes)
        for (final (res, set) in meshMaterialSets(meshRoot(m)))
          enlightenMaterialEntry(res, set, load),
    ];
    if (entries.isNotEmpty) out[agent] = entries;
  }
  return {'format': 'mcsm.enlighten-materials/1', 'agents': out};
}
