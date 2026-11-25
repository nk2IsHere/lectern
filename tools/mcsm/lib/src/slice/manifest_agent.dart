import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';

/// A scene agent's manifest entry (formats/port/slice.md "agents[]"): the
/// slicer's, and the cook's when it reads an episode's agents from its
/// records. [names] names the record values' symbols, [nameOf] the prop
/// files; [rig] is the agent's rig output, else [meshOutputs] its meshes'
/// files and [altMeshOutputs] the other members of their Lua-built
/// families.
Map<String, Object?> manifestAgent(
  SliceAgent a, {
  required PropChain chain,
  required SymbolNames names,
  required String? Function(int crc) nameOf,
  required String? rig,
  required List<String> meshOutputs,
  required List<String> altMeshOutputs,
}) => {
  'name': a.name,
  'kind': a.kind.name,
  'scene': ?a.scene,
  'attachAgent': a.attachAgent,
  'attachNode': hex64(a.attachNode),
  'rotation': a.rotation,
  'translation': a.translation,
  'startVisible': a.startVisible,
  'meshes': [
    for (final (m, v) in a.meshes) {'mesh': m, 'visible': v},
  ],
  'skeleton': a.skeleton,
  'meshProp': a.meshProp,
  'props': a.props,
  'parents': [for (final p in a.localProps.parents) nameOf(p) ?? hex64(p)],
  'localKeys': {
    for (final g in a.localProps.groups)
      for (final (k, v) in g.entries)
        hex64(k): {'type': g.typeName, 'value': metaToJson(v, names: names)},
  },
  // Effective values (whole prop chain) where the .fscene needs them;
  // every other agent carries the props its scene sets on it (the runtime
  // reads the rest through `props`).
  'keys': {
    for (final MapEntry(key: crc, value: v)
        in (const {
                  AgentKind.light,
                  AgentKind.camera,
                  AgentKind.scene,
                }.contains(a.kind)
                ? chain.flatten(a.localProps)
                : chain.flattenLocal(a.localProps))
            .entries)
      names.nameOf(crc) ?? hex64(crc): metaToJson(v.value, names: names),
  },
  'outputs': rig != null
      ? {'rig': rig}
      : {
          'meshes': meshOutputs,
          // The other members of a mesh's Lua-built family (its "D3D Mesh"
          // can be set to them at run time).
          if (altMeshOutputs.isNotEmpty) 'altMeshes': altMeshOutputs,
        },
};
