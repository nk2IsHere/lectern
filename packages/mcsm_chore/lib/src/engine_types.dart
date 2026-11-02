part of 'engine.dart';

/// One agent's evaluated chore output for a frame.
class AgentState {
  AgentState(
    this.pose,
    this.properties,
    this.mover, [
    this.moverWeight = 1,
    this.moverAdditive,
    Map<String, JointValue>? absolutePose,
    this.transientProperties = const {},
    this.relative,
    this.relativeWeight = 0,
    this.moverTransient,
    this.moverTransientWeight = 0,
    this.moverTransientAdditive,
  ]) : absolutePose = absolutePose ?? pose;

  /// Every joint of the agent's skeleton by name, in local space; joints no
  /// chore drives are at rest.
  final Map<String, JointValue> pose;

  /// [pose] without the additive layers (the look-at's stage-0 source,
  /// REPORT-lookat §2.4).
  final Map<String, JointValue> absolutePose;

  /// Persistent property values chores write this frame, by name (16 hex
  /// when the name is unknown), e.g. `Speaker - Mouth Shape`: written into
  /// the agent's runtime props, where they stay (AnimationManager map +0x38).
  final Map<String, Object?> properties;

  /// Transient property values (value flag 0x100000), e.g. most
  /// `Runtime: Visible` and `Active Camera` tracks: written into the
  /// agent's transient props E, whose key goes when no chore drives it any
  /// more (map +0x44; REPORT-property-restore Q1–Q2). Mixed apart from the
  /// persistent values of the same key.
  final Map<String, Object?> transientProperties;


  /// The mover (`absoluteNode` blocking tracks, clip movers), when driven.
  final JointValue? mover;

  /// How much of [mover] applies this frame. The Mover (0x7daf10) moves its
  /// persistent anchor that far toward [mover] (REPORT-transform-values.md §4).
  final double moverWeight;

  /// The mover's additive part (additive `absoluteNode` clip values, composed
  /// in priority order): the Mover composes it onto its anchor after the
  /// absolute lerp, and keeps it there (anchor ∘ additive, 0x7daf10 step 3).
  final JointValue? moverAdditive;

  /// The Mover's velocity mixer +0x78 (`relativeNode` values, and every
  /// kind-4 value under a relative resource, mFlags & 0x20000; AddAnimation
  /// 0x95fae0 → 0x7da840): a translation velocity (m/s) the Mover
  /// integrates in the node's frame before the absolute mix (0x7daf10
  /// step 1), its rotation dropped. Null when nothing drives it.
  final JointValue? relative;

  /// How much of [relative] applies (its translation weight).
  final double relativeWeight;

  /// The Mover's transient mixer +0x74 (`absoluteNode`/`pathDistanceNode`
  /// values with flag 0x100000, Mover::AddController 0x7da840 at
  /// 0x7da99a–0x7da9b4): mixed on top of the anchor for this frame only
  /// (0x7daf10 step 4), never persisted; when the chore ends (0x7daad0
  /// empties the mixer) the node returns to the anchor. Null when nothing
  /// drives it.
  final JointValue? moverTransient;

  /// How much of [moverTransient] applies over the anchor.
  final double moverTransientWeight;

  /// The transient mixer's additive part (composed onto this frame's
  /// result, not persisted).
  final JointValue? moverTransientAdditive;
}

/// A voice, sound or snapshot resource starting or ending.
sealed class ChoreEvent {
  ChoreEvent(
    this.binding,
    this.chore,
    this.agent,
    this.nameCrc,
    this.kind,
    this.choreTime,
    this.resourceTime,
  );

  /// The resource binding: its controls hold the resource's audio parameters
  /// (value kinds 33+: pan, pitch, reverb, volume…) at [ResourceBinding.time].
  final ResourceBinding binding;

  /// The chore holding the resource (a nested chore's own name).
  final String chore;

  /// The scene agent it plays on.
  final String agent;
  final String nameCrc;
  final ResourceKind kind;

  /// The root chore's time and the resource's time.
  final double choreTime, resourceTime;
}

class ResourceStarted extends ChoreEvent {
  ResourceStarted(
    super.binding,
    super.chore,
    super.agent,
    super.nameCrc,
    super.kind,
    super.choreTime,
    super.resourceTime,
  );
}

class ResourceEnded extends ChoreEvent {
  ResourceEnded(
    super.binding,
    super.chore,
    super.agent,
    super.nameCrc,
    super.kind,
    super.choreTime,
    super.resourceTime,
  );
}

/// One texture-instance value of a frame: the [texture] the instance is
/// known by (its own texture's name, e.g. `obj_screenBadlandsTown_default
/// .d3dtx`), its [kind] (0x10–0x1f), the mixed [value] and the mix's
/// [coverage] (the weight the render object's update 0x6a7c00 compares with
/// 0.5 for the texture and visibility kinds).
class TextureValue {
  const TextureValue(this.texture, this.kind, this.value, this.coverage);
  final String texture;
  final int kind;
  final Object? value;
  final double coverage;
}

/// A chore agent's attachment written as its `Scene: Location Info` when its
/// root chore plays, or the detach when it stops (0x7deb10).
class AttachmentEvent {
  AttachmentEvent(this.agent, this.info);
  final String agent;
  final LocationInfo info;
}

/// Property names the engine reports by name even when the slice JSON only
/// carries their Symbol (clip sidecars).
const knownPropertyNames = [
  'Speaker - Mouth Shape',
  'Runtime: Visible',
  'Active Camera',
  'Lens - Current Lens',
  'Lens - Focal Length',
];
