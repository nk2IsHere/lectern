import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';

/// The runtime property sets an S2 agent's meshes give it: each material
/// instance's `<material name>_runtime.prop` (the T3MaterialData's
/// `mRuntimePropertiesName`) holds its runtime keys (`mRuntimeName`, the
/// material name with ` - ` and the parameter's own name, such as
/// `material_skM1_jesse201_body_skM1_jesse201_clothesA_M - Diffuse
/// Texture`) at the material's values, and becomes a parent of the agent's
/// properties when its meshes are set up. Lua finds and sets them there
/// (PlayerChoice_SetAllTextures), and a set reaches the draw through the
/// material's watch of the runtime key on the agent
/// (formats/s2/materials.md "Runtime properties").
class S2MaterialRuntime {
  S2MaterialRuntime(this.runtime) : _assets = S2SliceAssets(runtime.slice.root);
  final Runtime runtime;
  final S2SliceAssets _assets;

  /// The runtime sets by material name (16 hex digits): one per material
  /// instance name, shared by the agents that draw it, as the exe's named
  /// resource is.
  final _sets = <String, PropSet?>{};

  /// Adds the runtime sets of [entry]'s meshes to [props], in mesh then
  /// material order. [EXE2 0x140363ea0, 0x14067e680]
  void attach(SliceAgent entry, PropSet props) {
    for (final m in (entry.json['meshes'] as List?) ?? const []) {
      if (m is! Map || m['mesh'] is! String) continue;
      final stem = (m['mesh'] as String).replaceFirst(
        RegExp(r'\.d3dmesh$', caseSensitive: false),
        '',
      );
      final streams = _assets.streams(stem);
      if (streams == null) continue;
      for (var i = 0; i < streams.materialHandles.length; i++) {
        final found = _assets.material(stem, streams, i);
        if (found == null) continue;
        final (material, chain) = found;
        final set = _sets.putIfAbsent(
          material.name,
          () => _build(material, chain),
        );
        if (set != null) props.addParent(set);
      }
    }
  }

  /// Material [m]'s runtime set: each runtime key at the value its
  /// parameter has in the material's chain; null without runtime keys.
  PropSet? _build(S2Material m, S2KeyValue chain) {
    if (m.runtime.isEmpty) return null;
    final set = runtime.props.named('material-runtime:${m.name}');
    for (final MapEntry(key: name, value: runtimeName) in m.runtime.entries) {
      final v = chain(name);
      if (v == null) continue;
      set.put(
        PropertyStore.parseKey(runtimeName),
        PropValue(inferPropType(v), v),
      );
    }
    return set;
  }
}
