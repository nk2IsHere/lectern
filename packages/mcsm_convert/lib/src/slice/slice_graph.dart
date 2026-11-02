part of 'slice_walk.dart';

/// Where a slice walk reads game files from.
abstract interface class SliceInput {
  /// The parsed MetaFile root of [name], or null when it isn't available.
  /// May throw [TelltaleFormatError] for an unparseable file, and
  /// [ExeCannotLoadError] for one the exe can't load.
  Object? root(String name);

  /// The file name whose `crc64OfName` is [crc] (the install's file dictionary).
  String? nameOf(int crc);
}

enum AgentKind { character, mesh, light, camera, scene, other }

/// A scene agent with its prop chain resolved (docs/formats/narrative.md "Scene").
class SliceAgent {
  SliceAgent({
    required this.name,
    required this.kind,
    required this.attachAgent,
    required this.attachNode,
    required this.rotation,
    required this.translation,
    required this.startVisible,
    required this.meshes,
    required this.skeleton,
    required this.meshProp,
    required this.props,
    required this.localProps,
    this.scene,
  });
  final String name;

  /// The overlay scene the agent comes from (e.g. `ui_overlay.scene`), or
  /// null for the main scene's agents.
  final String? scene;
  final AgentKind kind;

  /// Attachment target; [attachNode] == crc64OfName(attachAgent) means its root node.
  final String? attachAgent;
  final int attachNode;

  /// Local transform in the Telltale frame (right-handed): x, y, z, w and x, y, z.
  final List<double> rotation, translation;
  final bool startVisible;

  /// `D3D Mesh` + `D3D Mesh List`, with `Mesh <stem> - Visible` (default true).
  final List<(String, bool)> meshes;

  /// `Skeleton File`.
  final String? skeleton;

  /// The `.prop` that defines the agent's meshes (`D3D Mesh List`, else `D3D Mesh`);
  /// names the rig. Null when the scene itself sets them.
  final String? meshProp;

  /// Parent props in lookup order.
  final List<String> props;

  /// The agent's own (scene-level) PropertySet; resolve keys through its prop chain.
  final MetaPropertySet localProps;
}

/// One animation to convert against one skeleton (null: a prop clip for a
/// skeleton-less agent, sidecar only), and why.
class AnimBinding {
  AnimBinding(this.animation, this.skeleton, this.agent, this.via);
  final String animation, agent;
  final String? skeleton;

  /// `chore:<chore>#<resource>@<agent>` or `lipsync:<line id>@<agent>`.
  final String via;
}

/// A reference to something that isn't a file (an FMOD event, a procedural look-at, …).
class SliceReference {
  SliceReference(this.ref, this.kind, this.from);

  /// Hex name CRC; [kind] is the object's class (e.g. `SoundEventData`).
  final String ref, kind, from;
}

/// A reference the walk could not follow. Recorded, never dropped.
class Unresolved {
  Unresolved(this.ref, this.kind, this.from, this.reason);
  final String ref, kind, from, reason;
}

/// A clip the game can play that the slice has no binding for: [animation]
/// on [agent] (whose skeleton is unknown: the agent isn't in the scene), by
/// [via], and why.
class ClipGap {
  ClipGap(this.animation, this.agent, this.via, this.reason);
  final String animation, agent, via, reason;
}

class SliceGraph {
  SliceGraph(
    this.scene,
    this.agents,
    this.files,
    this.animations,
    this.references,
    this.unresolved, {
    this.gaps = const [],
  });
  final String scene;
  final List<SliceAgent> agents;

  /// Extension → file names in the transitive closure.
  final Map<String, Set<String>> files;
  final List<AnimBinding> animations;
  final List<SliceReference> references;
  final List<Unresolved> unresolved;

  /// The plays whose agent the walk could not find, one per (animation,
  /// agent, via): their clips are converted for no skeleton.
  final List<ClipGap> gaps;
}
