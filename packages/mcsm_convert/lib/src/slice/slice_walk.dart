import 'package:telltale/telltale.dart';

part 'slice_graph.dart';
part 'slice_names.dart';
part 'walk_agents.dart';
part 'walk_binds.dart';
part 'walk_closure.dart';
part 'walk_lua.dart';
part 'walk_props.dart';
part 'walk_scenes.dart';
part 'preload_packages.dart';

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
  // S2's preload packages list what a scene or dialog loads.
  'preloadpackagerts',
  'preloadpackagertd',
  // S2's overlays name their sprites and background textures.
  'overlay',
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

/// Walks a scene's references: the files the slice needs and the clips its
/// agents play.
class SliceWalk {
  SliceWalk(this.input, {this.language = 'english', this.outsideBoot});
  final SliceInput input;
  final String language;

  /// Names files that exist in the install but not in this boot (another
  /// episode's archives), so unresolved references say so instead of "not in
  /// install". [SliceInput.nameOf] still resolves only what the boot loads.
  final String? Function(int crc)? outsideBoot;

  /// Walks [sceneName]'s closure and binds the clips its chores, props,
  /// style guides and voice lines play. [overlayScenes] (UI.lua's overlay)
  /// and [addedScenes] (Lua's SceneAdd) are walked too, their agents tagged
  /// with their scene; [extraRoots] (files the Lua names) add their closure
  /// only. [sceneSet] (an episode's 3D scenes) tags every agent with its
  /// scene and binds a chore in its dialog's scenes ([dialogScenes],
  /// [dialogChainScenes]), else in its mChoreSceneFile, else in the agent's
  /// own scene. [luaCallbacks] maps a global Lua function to the chores its
  /// script plays, as `default`, on the agents whose props name it.
  /// [animCover] lets agents the Lua picks at run time bind their clips: how
  /// many of a skeleton's joints an animation moves, and how many it has.
  /// [preloadPackages] and [dialogHomes]: see preload_packages.dart. The rules are
  /// in docs/areas/pipeline.md "Slicing".
  SliceGraph walk(
    String sceneName, {
    List<String> overlayScenes = const [],
    List<String> addedScenes = const [],
    List<String> extraRoots = const [],
    List<String> sceneSet = const [],
    Map<String, String> dialogScenes = const {},
    Map<String, List<String>> dialogChainScenes = const {},
    Map<String, Set<String>> luaCallbacks = const {},
    (int, int) Function(String animation, String skeleton)? animCover,
    bool preloadPackages = false,
    Map<String, String> dialogHomes = const {},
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
      preloadPackages: preloadPackages,
      dialogHomes: dialogHomes,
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
    required this.preloadPackages,
    required this.dialogHomes,
  });
  final SliceWalk w;
  final String sceneName;
  final List<String> overlayScenes, addedScenes, extraRoots, sceneSet;
  final Map<String, String> dialogScenes;
  final Map<String, List<String>> dialogChainScenes;
  final Map<String, Set<String>> luaCallbacks;
  final (int, int) Function(String animation, String skeleton)? animCover;
  final bool preloadPackages;
  final Map<String, String> dialogHomes;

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
  late final dialogHome = {
    for (final MapEntry(:key, :value) in dialogHomes.entries)
      key.toLowerCase(): value,
  };
  late final walkedScenes = {
    for (final s in [...threeD, ...overlayScenes, ...addedScenes])
      s.toLowerCase(),
  };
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
  // Style guides: an agent a chore or its props set a "Style Guide" on plays
  // the guide's idle chores and animations, the chores with
  // default/Default/DEFAULT → the agent (see formats/telltale/engine-api/
  // walking.md "Style idles"). Chores a guide bound to an agent (lowercased).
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
