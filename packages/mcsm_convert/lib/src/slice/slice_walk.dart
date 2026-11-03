import 'package:telltale/telltale.dart';

part 'slice_graph.dart';
part 'slice_names.dart';
part 'walk_agents.dart';
part 'walk_binds.dart';
part 'walk_closure.dart';
part 'walk_lua.dart';
part 'walk_props.dart';
part 'walk_scenes.dart';

/// The WalkAnimator's base-layer keys: their chores play with the agent's
/// "Idle Agent Remap" (Runtime.walkAnimatorRemap, the WalkAnimator's remap
/// at this+0xc0).
final _baseLayerKeys = {
  for (final k in const [
    'Walk Animation - Idle',
    'Walk Animation - Idle Face',
    'Walk Animation - Eyes',
    'Walk Animation - Forward',
  ])
    crc64OfName(k),
};

/// Resource classes that name something other than a file.
const _nonFile = {
  'SoundEventData',
  'SoundEventSnapshotData',
  'Procedural_LookAt',
};

/// `mResourceProperties` key: nested-chore agent renames (parent agent → nested agent).
const _remapKey = 0xd3f307f7bc0feea8;

/// Files whose contents can reference other files.
const _parsed = {
  'scene',
  'prop',
  'chore',
  'dlog',
  'landb',
  'd3dmesh',
  'sprite',
  'style',
};

/// Extensions a Lua string names a file by, given or appended (as the
/// slicer's Lua-named roots). Walk boxes too: a dialog script switches a
/// scene's boxes by name (`SceneSetWalkBoxes("adv_farlandsMaze.scene",
/// "adv_farlandsMazeTop.wbox")`, Ep104's maze-top free walk).
const _luaNamedExts = ['.prop', '.chore', '.dlog', '.anm', '.imap', '.wbox'];

String _ext(String n) =>
    n.contains('.') ? n.substring(n.lastIndexOf('.') + 1).toLowerCase() : '';
String _stem(String n) =>
    n.contains('.') ? n.substring(0, n.lastIndexOf('.')) : n;

/// Walks a scene's references (research/2026-10-10/REPORT-slice-2d.md; plan 2d-1).
class SliceWalk {
  SliceWalk(this.input, {this.language = 'english', this.outsideBoot});
  final SliceInput input;
  final String language;

  /// Names files that exist in the install but not in this boot (another
  /// episode's archives), so unresolved references say so instead of "not in
  /// install". [SliceInput.nameOf] still resolves only what the boot loads.
  final String? Function(int crc)? outsideBoot;

  /// [overlayScenes] are scenes the game adds over every scene (UI.lua
  /// `SceneAdd("ui_overlay")`): their files are walked and their agents,
  /// except each scene's own agent, follow the main scene's.
  ///
  /// [addedScenes] are scenes the game's Lua adds (`SceneAdd`: logic, UI):
  /// walked the same way, but every agent is kept, the scene's own agent
  /// included (kind scene), each tagged with its scene.
  ///
  /// [extraRoots] are other files the game's Lua names (the boot's project
  /// props): walked with their closure, adding no agents.
  ///
  /// [sceneSet] (episode mode, plan episode-m0a): the 3D scenes walked like
  /// [sceneName] (which is one of them), every agent tagged with its scene;
  /// chores bind within their scene, from [dialogScenes] (lowercased dialog
  /// → scene, "Dialog to Scene Map"), else the chore's `mChoreSceneFile`
  /// when it names a scene of the set, else the agent's own scene for what
  /// its props name. Empty: one untagged main scene, as before.
  /// A dialog also plays in every 3D scene whose scene agent's
  /// `Scene - Dialog` names it (Ep102's adv_templeHubDusk runs
  /// env_templeHub.dlog) and in the scenes its node chains preload
  /// ([dialogChainScenes], SceneLoader.lua); of those, a chore binds in the
  /// scenes holding the most of its agents (Game.lua plays the scene
  /// dialog in whichever of them is open).
  ///
  /// [luaCallbacks] (prop callbacks): a global Lua function's name → the
  /// chores its defining script names. An agent whose props hold the
  /// name as a String value ("Combat Enemy - Hit Function" = "ZombieHit")
  /// is the agent that script plays those chores on as `default`
  /// (CombatZombieAI.lua: `ChorePlay(kHitReactChore, 70, "default",
  /// agentName)`): each such chore with a `default` agent is walked with
  /// `default` bound to it, instead of once with `default` runtime-only.
  ///
  /// [animCover] (the share of a skeleton's joints an animation moves) lets
  /// agents the Lua picks at run time bind their clips: see "Agents the Lua
  /// picks" below.
  SliceGraph walk(
    String sceneName, {
    List<String> overlayScenes = const [],
    List<String> addedScenes = const [],
    List<String> extraRoots = const [],
    List<String> sceneSet = const [],
    Map<String, String> dialogScenes = const {},
    Map<String, List<String>> dialogChainScenes = const {},
    Map<String, Set<String>> luaCallbacks = const {},
    double Function(String animation, String skeleton)? animCover,
  }) {
    return _Walk(
      this,
      sceneName,
      overlayScenes: overlayScenes,
      addedScenes: addedScenes,
      extraRoots: extraRoots,
      sceneSet: sceneSet,
      dialogScenes: dialogScenes,
      dialogChainScenes: dialogChainScenes,
      luaCallbacks: luaCallbacks,
      animCover: animCover,
    ).run();
  }
}

/// One walk of [SliceWalk.walk]: the closure, the agents and the clip
/// bindings its phases build, in the order the phases run.
class _Walk {
  _Walk(
    this.w,
    this.sceneName, {
    required this.overlayScenes,
    required this.addedScenes,
    required this.extraRoots,
    required this.sceneSet,
    required this.dialogScenes,
    required this.dialogChainScenes,
    required this.luaCallbacks,
    required this.animCover,
  });
  final SliceWalk w;
  final String sceneName;
  final List<String> overlayScenes, addedScenes, extraRoots, sceneSet;
  final Map<String, String> dialogScenes;
  final Map<String, List<String>> dialogChainScenes;
  final Map<String, Set<String>> luaCallbacks;
  final double Function(String animation, String skeleton)? animCover;

  SliceInput get input => w.input;
  String get language => w.language;
  String? Function(int crc)? get outsideBoot => w.outsideBoot;

  late final tagged = sceneSet.isNotEmpty;
  late final threeD = [
    if (tagged &&
        !sceneSet.any((s) => s.toLowerCase() == sceneName.toLowerCase()))
      sceneName,
    if (tagged) ...sceneSet else sceneName,
  ];
  late final threeDKeys = {for (final s in threeD) s.toLowerCase()};
  late final dialogScene = {
    for (final MapEntry(:key, :value) in dialogScenes.entries)
      key.toLowerCase(): value,
  };
  final files = <String, Set<String>>{};
  final canonical = <String, String>{}; // lowercased → name as found
  final referrers = <String, Set<String>>{};
  final roots = <String, Object?>{};
  final unnamed = <int, (String, int)>{}; // crc → (first referrer, type crc)
  final embedded =
      <int>{}; // name CRCs of embedded chores (no file of their own)
  final unresolved = <Unresolved>[];
  final queue = <String>[];
  final lines = <int, (int, MetaObject)>{};
  final references = <SliceReference>[];
  late final chain = PropChain(loadProp);
  late final List<SliceAgent> agents;
  final gaps = <ClipGap>[];
  late final Map<String, SliceAgent> byName;
  final byScene = <String, Map<String, SliceAgent>>{};
  final liveWith = <String, List<String>>{};
  final bindings = <AnimBinding>[];
  final attempted = <String>{}; // every animation something tried to play
  // Style guides (REPORT-style): an agent a chore or its props set a
  // "Style Guide" on plays the guide's idle chores and animations, the
  // chores with default/Default/DEFAULT → the agent (style.dart _apply,
  // 0x61a2d0). Chores a guide bound to an agent (lowercased).
  final styleBound = <String>{};
  final styled = <String>{};
  final visited = <String>{};
  final dialogSceneSets = <String, List<String>>{};
  final callbackPlays = <(String, MetaObject, SliceAgent)>[];
  late final Set<String> callbackBound;
  final bulkPlays = <(String, MetaObject, SliceAgent)>[];
  late final Set<String> bulkBound;
  final styleOnly = <String>[];

  SliceGraph run() {
    _closure();
    _handles();
    _agents();
    _dialogScenes();
    _callbacks();
    _bulkIdles();
    _choreRoots();
    _agentProps();
    _styleOnly();
    _dialogItems();
    _luaPicked();
    _unplayed();
    return _graph();
  }

  void add(String name, String? from) {
    final low = name.toLowerCase();
    if (from != null) (referrers[low] ??= {}).add(from);
    if (canonical.containsKey(low)) return;
    canonical[low] = name;
    (files[_ext(name)] ??= {}).add(name);
    queue.add(name);
  }

  MetaPropertySet? loadProp(int crc) {
    final n = input.nameOf(crc);
    if (n == null) return null;
    final r = roots[n.toLowerCase()] ?? _tryRoot(n);
    return r is MetaPropertySet ? r : null;
  }
}
