part of 'engine.dart';

/// One agent's evaluated chore output for a frame.
class AgentState {
  AgentState(
    Map<String, JointValue> pose,
    this._properties,
    this._mover, [
    this._moverWeight = 1,
    this._moverAdditive,
    Map<String, JointValue>? absolutePose,
    this._transientProperties = const {},
    this._relative,
    this._relativeWeight = 0,
    this._moverTransient,
    this._moverTransientWeight = 0,
    this._moverTransientAdditive,
  ]) : _pose = pose,
       _absolute = absolutePose ?? pose;

  /// Every field given, positional: AOT passes optional parameters' doubles
  /// boxed, and the engine makes a state per agent a frame (perf).
  AgentState.of(
    Map<String, JointValue> pose,
    this._properties,
    this._mover,
    this._moverWeight,
    this._moverAdditive,
    Map<String, JointValue> absolutePose,
    this._transientProperties,
    this._relative,
    this._relativeWeight,
    this._moverTransient,
    this._moverTransientWeight,
    this._moverTransientAdditive,
  ) : _pose = pose,
      _absolute = absolutePose;

  /// The maps a kept state's properties are refilled into ([_finish]).
  KeptMap<String, Object?>? _ownProps, _ownTransient;

  /// The values a kept state's movers are copied into (_withMoversOf; the
  /// arena's go at the frame's end, and a copy per mover a frame was
  /// garbage). Nothing keeps a state's mover past the state (the world
  /// copies the one it keeps: AgentWorld._move).
  JointValue? _ownMover, _ownMoverAdditive, _ownRelative;
  JointValue? _ownTransientMover, _ownTransientAdditive;

  /// [AgentState.of]'s fields written into this one (the engine's kept
  /// states, [ChoreEngine._stateFor]).
  AgentState _refill(
    Map<String, JointValue> pose,
    Map<String, Object?> properties,
    JointValue? mover,
    double moverWeight,
    JointValue? moverAdditive,
    Map<String, JointValue> absolutePose,
    Map<String, Object?> transientProperties,
    JointValue? relative,
    double relativeWeight,
    JointValue? moverTransient,
    double moverTransientWeight,
    JointValue? moverTransientAdditive,
  ) {
    _pose = pose;
    _properties = properties;
    _mover = mover;
    _moverWeight = moverWeight;
    _moverAdditive = moverAdditive;
    _absolute = absolutePose;
    _transientProperties = transientProperties;
    _relative = relative;
    _relativeWeight = relativeWeight;
    _moverTransient = moverTransient;
    _moverTransientWeight = moverTransientWeight;
    _moverTransientAdditive = moverTransientAdditive;
    return this;
  }

  /// Every joint of the agent's skeleton by name, in local space; joints no
  /// chore drives are at rest.
  Map<String, JointValue> get pose => _pose;
  Map<String, JointValue> _pose;

  /// [pose] without the additive layers (the look-at's stage-0 source).
  Map<String, JointValue> get absolutePose => _absolute;
  Map<String, JointValue> _absolute;

  /// The evaluation that made this state's values ([ChoreEngine._evals]):
  /// the poses pass of the same evaluation sets its pose in place instead
  /// of copying it (perf: an AgentState per agent a frame). Not part of
  /// its value.
  int _made = -1;

  /// Persistent property values chores write this frame, by name (16 hex
  /// when the name is unknown), e.g. `Speaker - Mouth Shape`: written into
  /// the agent's runtime props, where they stay.
  Map<String, Object?> get properties => _properties;
  Map<String, Object?> _properties;

  /// Transient property values (value flag 0x100000), e.g. most
  /// `Runtime: Visible` and `Active Camera` tracks: written into the
  /// agent's transient props E, whose key goes when no chore drives it any
  /// more. Mixed apart from the persistent values of the same key.
  Map<String, Object?> get transientProperties => _transientProperties;
  Map<String, Object?> _transientProperties;

  /// The mover (`absoluteNode` blocking tracks, clip movers), when driven.
  /// Owned by the state and refilled with it: copy what outlives the frame.
  JointValue? get mover => _mover;
  JointValue? _mover;

  /// How much of [mover] applies this frame. The Mover moves its persistent
  /// anchor that far toward [mover] (see formats/telltale/chore-values.md,
  /// "The Mover").
  double get moverWeight => _moverWeight;
  double _moverWeight;

  /// The mover's additive part (additive `absoluteNode` clip values, composed
  /// in priority order): the Mover composes it onto its anchor after the
  /// absolute lerp, and keeps it there (anchor ∘ additive).
  JointValue? get moverAdditive => _moverAdditive;
  JointValue? _moverAdditive;

  /// The Mover's velocity mixer (`relativeNode` values, and every kind-4
  /// value under a relative resource, mFlags & 0x20000): a translation
  /// velocity (m/s) the Mover integrates in the node's frame before the
  /// absolute mix, its rotation dropped. Null when nothing drives it (see
  /// formats/telltale/engine-api/walking.md, "The Mover's relativeNode").
  JointValue? get relative => _relative;
  JointValue? _relative;

  /// How much of [relative] applies (its translation weight).
  double get relativeWeight => _relativeWeight;
  double _relativeWeight;

  /// The Mover's transient mixer (`absoluteNode`/`pathDistanceNode` values
  /// with flag 0x100000): mixed on top of the anchor for this frame only,
  /// never persisted; when the chore ends the node returns to the anchor.
  /// Null when nothing drives it (see formats/telltale/chore-values.md,
  /// "Transient movers").
  JointValue? get moverTransient => _moverTransient;
  JointValue? _moverTransient;

  /// How much of [moverTransient] applies over the anchor.
  double get moverTransientWeight => _moverTransientWeight;
  double _moverTransientWeight;

  /// The transient mixer's additive part (composed onto this frame's
  /// result, not persisted).
  JointValue? get moverTransientAdditive => _moverTransientAdditive;
  JointValue? _moverTransientAdditive;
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
/// [coverage] (the weight the render object's update compares with 0.5 for
/// the texture and visibility kinds).
class TextureValue {
  const TextureValue(this.texture, this.kind, this.value, this.coverage);
  final String texture;
  final int kind;
  final Object? value;
  final double coverage;
}

/// A chore agent's attachment written as its `Scene: Location Info` when its
/// root chore plays, or the detach when it stops.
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
