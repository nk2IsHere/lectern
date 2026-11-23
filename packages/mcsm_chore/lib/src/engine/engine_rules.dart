/// Where the two exes' engines behave differently, one named rule each,
/// read by the chore engine, the audio bridge and the game; a session picks
/// its exe's preset ([gameApp], [minecraft2]) once. A rule's source is the
/// trace its doc cites; a rule not traced in an exe keeps that exe's
/// behaviour as it was ported.
final class EngineRules {
  const EngineRules._({
    required this.floatControllerClock,
    required this.controllerPassVisitsAdded,
    required this.linesEndWithChore,
    required this.mirroredAbsoluteMovers,
    required this.exactJointSlerp,
    required this.soundFrame,
    required this.exactParameterSkip,
    required this.lineSoundsFollowBlock,
    required this.musicPausesOffBottomScene,
    required this.listedPathMovers,
    required this.pathWalkRadius,
    required this.walkBoxesSingle,
    required this.cameraCutKeyFlush,
    required this.cameraLayerAtNextFlush,
    required this.blendGraphWalkers,
    required this.hiddenAgentsGetNoForward,
    required this.walkSpeedWithoutSource,
    required this.skeletonsMixWhenDrawn,
    required this.disabledTriggersExit,
    required this.mapperNotesPressed,
    required this.styleIdleGuides,
    required this.idlesMoveNothing,
    required this.preloadEndCallbacks,
    required this.sceneAgentPriorities,
    required this.aspectSetForces,
    required this.textShrinksToFit,
    required this.dialogNodeItems,
    required this.immediateStops,
    required this.attachesInOwnScene,
    required this.keyCallbacksDieWithAgent,
    required this.voicelessLinesSilent,
    required this.nestedPlaysMasterCut,
    required this.moverAdditiveMasks,
    required this.transientUnderPersistent,
    required this.cutsTakeOwnerRules,
    required this.skeletonsKeepMeshJoints,
    required this.camelAudioInterfaces,
  });

  /// Controllers step their time in float (Controller.advance's
  /// `floatTime`; formats/s2/chores.md "The controller's time").
  final bool floatControllerClock;

  /// The controller pass walks the list as it grows: a chore played from
  /// an end callback in the pass is visited in it, which clears its fresh
  /// flag (formats/s2/chores.md "The controller pass") [ORACLE2 ep201
  /// Treasure Room, the first choice's timeout].
  final bool controllerPassVisitsAdded;

  /// A root chore's lines end when it goes (formats/s2/chores.md "A line
  /// ends with its chore").
  final bool linesEndWithChore;

  /// A mirrored resource's (mFlags & 0x10000) absolute mover is mirrored
  /// too, after its targeted blocking, when one applies; an unwrapped clip
  /// mover stays as the clip has it (formats/s2/chores.md "Mirrored
  /// movers").
  final bool mirroredAbsoluteMovers;

  /// Additive rotations scale by their weight with the slerp's own formula,
  /// skeleton joints and movers alike, in both exes (formats/s2/chores.md
  /// "Additive weights"; formats/telltale/chore-values.md "Additive
  /// weights"); off, by axis and angle, which loses the size of a tiny
  /// rotation.
  final bool exactJointSlerp;

  /// The sound frame: the modules' play lists, footsteps and Lua's plays go
  /// out at the next frame, an emitter's setup and play take their turn in
  /// the play list, a fade's stop and a fresh music fade-in come a frame
  /// later (formats/s2/sound-frame.md).
  final bool soundFrame;

  /// A sound's agent parameters skip the reserved names by exact match
  /// rather than by suffix (formats/s2/sound-frame.md "Values").
  final bool exactParameterSkip;

  /// A chore line's channel starts with its block's contribution, a
  /// millisecond into its block, and a sound event strictly after its
  /// block's start (formats/s2/chores.md "Chore sounds") [ORACLE2 ep201
  /// Treasure Room branches].
  final bool lineSoundsFollowBlock;

  /// A music or ambience track pauses while its scene is not the bottom
  /// scene, besides at time scale 0 (formats/telltale/sound-runtime.md;
  /// formats/s2/sound-frame.md "Music and ambience").
  final bool musicPausesOffBottomScene;

  /// PathMovers are a list of their own, updated before the script step,
  /// their places reaching the walker at the Movers; a PathTo places and
  /// faces at once and, when the agent was already pathing, runs a whole
  /// update (formats/s2/bindings.md "Pathing and movers"); else they are
  /// Periodics (step 19) ahead of the DlgManager.
  final bool listedPathMovers;

  /// PathTo builds its path with the agent's "Walk Radius" (else 0)
  /// (formats/s2/bindings.md "Pathing and movers").
  final bool pathWalkRadius;

  /// The walk boxes' closest-point and nearest-point queries run in single
  /// precision with the exe's own formulas: a point the position query
  /// puts on a long edge lands inside its tri, as the path's end must
  /// (formats/s2/bindings.md "Pathing and movers").
  final bool walkBoxesSingle;

  /// A chore camera cut's change callbacks run in a key-callback flush
  /// before the NavCams update (formats/telltale/engine-api/walking.md "In
  /// Minecraft2.exe") [ORACLE2 Cave Wonders first chored walk].
  final bool cameraCutKeyFlush;

  /// The Chore camera layer's callbacks run at the next callback flush,
  /// not inside the chore's play (formats/telltale/engine-api/scenes.md
  /// "The Chore camera layer").
  final bool cameraLayerAtNextFlush;

  /// Walk animators drive "Locomotion Blend Graph Manager" walkers with a
  /// pre-pass before the Movers (formats/s2/walk-animator.md "The frame").
  final bool blendGraphWalkers;

  /// A hidden agent's WalkAnimator makes no forward; the show's callbacks
  /// make it (formats/s2/chores.md "The walk animator's forward").
  final bool hiddenAgentsGetNoForward;

  /// `AgentGetForwardAnimVelocity` without a velocity source
  /// (formats/s2/chores.md "The walk animator's forward").
  final double walkSpeedWithoutSource;

  /// A skeleton mixes only in a render step where its agent drew last
  /// frame or passes the view test, and a held frame skips the render step
  /// (formats/s2/frame.md "Skeletons mix only for drawn agents", "Held
  /// frames").
  final bool skeletonsMixWhenDrawn;

  /// A disabled trigger still walks its targets and sends Exit to those
  /// inside, as if none overlapped (formats/telltale/engine-api/walking.md
  /// "Triggers").
  final bool disabledTriggersExit;

  /// The input mapper notes each event's code as pressed or released
  /// before the maps see it (formats/s2/bindings.md "Input").
  final bool mapperNotesPressed;

  /// Style idles come from `<guide>-IDLES.prop` guides with transition
  /// resources, each starting at priority −600 (formats/s2/chores.md
  /// "Style idles") [ORACLE2 ep201 Treasure Room Intro].
  final bool styleIdleGuides;

  /// Idles move no agent: a style idle's movers (ChoreInst.dropsMovers) and
  /// an animation base layer's (`Walk Animation - Idle` as an `.anm`) never
  /// reach the Mover, so an idle clip's `absoluteNode` key at the origin
  /// (Jack's ArmsOut, Nurm's ArmsTogether) doesn't place its agent where a
  /// cutscene drives nothing (formats/s2/chores.md "Idles move nothing")
  /// [ORACLE2 ep201 Map Shop, cs_hiJack_10]; GameApp.exe's base layers'
  /// movers reach the Mover (formats/telltale/chore.md "Animations owned
  /// by props").
  final bool idlesMoveNothing;

  /// ScenePreload's end callback runs at the end of the call's frame
  /// (formats/s2/bindings.md "Scene swaps").
  final bool preloadEndCallbacks;

  /// Scenes order their agents by `SceneSetAgentPriorities`
  /// (formats/s2/bindings.md "On the treasure room's path").
  final bool sceneAgentPriorities;

  /// `RenderSetAspectRatio` forces the aspect (formats/s2/bindings.md "The
  /// boot").
  final bool aspectSetForces;

  /// Text2 shrinks a text to fit its box (formats/telltale/visual/text.md).
  final bool textShrinksToFit;

  /// A rule item named by a braced GUID is a dialog node's execution count
  /// (formats/telltale/dialog-runtime.md, "Dialog-node items").
  final bool dialogNodeItems;

  /// A channel's stop is FMOD's immediate stop, never through `Stop
  /// Trigger` (a one-shot with under 0.5 s left still rings out;
  /// formats/s2/sound-frame.md "Stops and start positions").
  final bool immediateStops;

  /// An agent's `Scene: Location Info` finds its parent among its own
  /// scene's agents first: a scene added beside another with agents of the
  /// same names hangs its props on its own characters (the sea temple
  /// centre's soldiers' swords while the interior is open;
  /// formats/s2/bindings.md "Scene swaps") [ORACLE2 ep201 Sea Temple
  /// Interior, the centre's add]. GameApp.exe's lookup is not traced.
  final bool attachesInOwnScene;

  /// The key callbacks Lua put on an agent's props (`PropertyAddKeyCallback`
  /// on `agent.mProps`) go when the agent is destroyed, though the props
  /// outlive it: a reopened scene's agent runs only the callbacks its new
  /// setup adds, none of CameraLens.lua's earlier ones, whose context holds
  /// the destroyed camera (formats/s2/bindings.md "Scene swaps")
  /// [ORACLE2 ep202 the recap's debug start, a counting callback on the
  /// recap camera's lens keys]. GameApp.exe is not traced.
  final bool keyCallbacksDieWithAgent;

  /// A line with no voice recording starts no voice event (the speaker's
  /// Dialog Event or the low-level channel): its block still runs its
  /// length (formats/telltale/sound-runtime.md "Voice") [ORACLE2 ep202
  /// Wonderland Forest, Wonderland, the hub and the spire: ten such lines].
  /// GameApp.exe is not traced.
  final bool voicelessLinesSilent;

  /// A nested chore resource naming another chore file plays that file's
  /// master cut, as `Chore::Play` does, not its top level; a cut's own
  /// original (mFlags & 0x2000) plays its top level (formats/s2/chores.md
  /// "Nested chores play their master cut") [ORACLE2 ep202 Ride C,
  /// cs_tubeRiders_6 on Lukas's path]. GameApp.exe's nested instancing
  /// keeps the top level (formats/telltale/chore.md "Master cuts").
  final bool nestedPlaysMasterCut;

  /// A clip's absolute mover entry masks the additive movers of lower
  /// priorities as its resource's `additive` curve says, as pose entries
  /// mask additive layers (formats/telltale/chore-mixing.md "Additive
  /// masks"): Jesse's chorecorded fall in Ride C's pressure plate cutscene
  /// (additive 1, priority 9999) keeps the 3 m `absoluteNode` of
  /// `skM1_minecraftGM_runFlail_add` (priority 160) off him (formats/s2/
  /// chores.md "Additive masks reach the Mover") [ORACLE2 ep202 Ride C,
  /// cs_pressurePlate_1]. GameApp.exe is not traced.
  final bool moverAdditiveMasks;

  /// A persistent mover entry masks the transient (0x100000) entries of
  /// lower priorities, as one priority walk would: Jesse's blocking track
  /// (priority 100000) back at full contribution from 18.844 s in Ep203's
  /// `cs_welcomeToPrison_1` keeps him on the ground, under the transient
  /// targeted mover of his stumble clip (priority 140, 3 m below at its
  /// end) (formats/s2/chores.md "Blocking masks transient movers")
  /// [ORACLE2 ep203 the recap's debug start, cs_welcomeToPrison_1]. GameApp.exe lays
  /// the transient mix over the anchor whatever the priorities
  /// (formats/telltale/chore-values.md "Transient movers").
  final bool transientUnderPersistent;

  /// A master cut's chore agent whose enabled rule is empty takes the rule
  /// of its owner's agent of that name when the cut plays: Ep203's hallway
  /// `cs_oxbloodReturns_20` keeps the Cow (enabled when "1 - Sheared
  /// Mooshroom") out of its `(Timing Edit)` cut, whose own agents have no
  /// rules, and Geoff walks alone (formats/s2/chores.md "Master cuts test
  /// their owner's rules") [ORACLE2 ep203 Prison Hallway,
  /// cs_oxbloodReturns_20]. GameApp.exe is not traced.
  final bool cutsTakeOwnerRules;

  /// An agent's run-time skeleton keeps only the joints its meshes name and
  /// their ancestors; no clip, chore pose or look-at moves the others, which
  /// keep their rest transforms (the wrists that props hang from, the
  /// heels): formats/s2/frame.md "Skeletons keep their meshes' joints".
  final bool skeletonsKeepMeshJoints;

  /// A chore agent no scene has whose name starts with the camel-case form
  /// of an audio interface prefix (`audio_sfxInterface_`) falls back to the
  /// bottom scene's interface of that form, its `adv_` dropped
  /// (`audio_sfxInterface_terminalMontage` in the Control Center →
  /// `audio_sfxInterface_terminalControlCenter`): formats/telltale/chore.md
  /// "Agents no scene has". GameApp.exe has only the snake-case prefixes.
  final bool camelAudioInterfaces;

  /// GameApp.exe's engine (S1).
  static const gameApp = EngineRules._(
    floatControllerClock: false,
    controllerPassVisitsAdded: false,
    linesEndWithChore: false,
    mirroredAbsoluteMovers: false,
    exactJointSlerp: true,
    soundFrame: false,
    exactParameterSkip: false,
    lineSoundsFollowBlock: false,
    musicPausesOffBottomScene: true,
    listedPathMovers: false,
    pathWalkRadius: false,
    walkBoxesSingle: false,
    cameraCutKeyFlush: false,
    cameraLayerAtNextFlush: false,
    blendGraphWalkers: false,
    hiddenAgentsGetNoForward: false,
    walkSpeedWithoutSource: 0,
    skeletonsMixWhenDrawn: false,
    disabledTriggersExit: false,
    mapperNotesPressed: false,
    styleIdleGuides: false,
    idlesMoveNothing: false,
    preloadEndCallbacks: false,
    sceneAgentPriorities: false,
    aspectSetForces: false,
    textShrinksToFit: false,
    dialogNodeItems: false,
    immediateStops: false,
    attachesInOwnScene: false,
    keyCallbacksDieWithAgent: false,
    voicelessLinesSilent: false,
    nestedPlaysMasterCut: false,
    moverAdditiveMasks: false,
    transientUnderPersistent: false,
    cutsTakeOwnerRules: false,
    skeletonsKeepMeshJoints: false,
    camelAudioInterfaces: false,
  );

  /// Minecraft2.exe's engine (S2).
  static const minecraft2 = EngineRules._(
    floatControllerClock: true,
    controllerPassVisitsAdded: true,
    linesEndWithChore: true,
    mirroredAbsoluteMovers: true,
    exactJointSlerp: true,
    soundFrame: true,
    exactParameterSkip: true,
    lineSoundsFollowBlock: true,
    musicPausesOffBottomScene: false,
    listedPathMovers: true,
    pathWalkRadius: true,
    walkBoxesSingle: true,
    cameraCutKeyFlush: true,
    cameraLayerAtNextFlush: true,
    blendGraphWalkers: true,
    hiddenAgentsGetNoForward: true,
    // f32(1.0805025100708008), the walker's constant forward speed.
    walkSpeedWithoutSource: 1.0805025100708008,
    skeletonsMixWhenDrawn: true,
    disabledTriggersExit: true,
    mapperNotesPressed: true,
    styleIdleGuides: true,
    idlesMoveNothing: true,
    preloadEndCallbacks: true,
    sceneAgentPriorities: true,
    aspectSetForces: true,
    textShrinksToFit: true,
    dialogNodeItems: true,
    immediateStops: true,
    attachesInOwnScene: true,
    keyCallbacksDieWithAgent: true,
    voicelessLinesSilent: true,
    nestedPlaysMasterCut: true,
    moverAdditiveMasks: true,
    transientUnderPersistent: true,
    cutsTakeOwnerRules: true,
    skeletonsKeepMeshJoints: true,
    camelAudioInterfaces: true,
  );
}
