// The player side of the boundary (perf plan C2): a replica of what the
// player reads of the game, kept current by each FrameSnapshot and the sim's
// frame store. Its runtime is a replica Runtime over the player's own
// SliceIndex: properties, placement and the event log, with the anchors, the
// poses and the camera read from the store when the sim writes one. The rest
// (scenes, cameras, texts, cursor, overlay) is the snapshot's.
import 'dart:ffi';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart'
    show EnlightenDusterRequest, EnlightenMap, FinalAntiAliasing, ScreenQuad;
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:prismarine_ui/prismarine_ui.dart' show UiReplica;
import 'package:vector_math/vector_math.dart' show Matrix4;

import '../ecs/sim_store_reader.dart';
import '../ecs/store_world.dart';
import '../ext/extension.dart';
import '../session/session.dart' show CursorLook, TextureOverrides;
import '../ui/overlay.dart';
import 'frame.dart';
import 'packed_pose.dart';
import 'props_read_check.dart';
import 'snapshot_changes.dart';

/// A live agent of the game, as the player knows it.
final class ViewAgent {
  ViewAgent(this.data, this.sceneName);

  /// Its manifest entry (the player's slice).
  final SliceAgent data;

  /// Its scene file.
  final String sceneName;
  String get name => data.name;
}

/// What the player reads of the game: [apply] each frame's snapshot.
class GameView {
  /// The registered extensions' views of their frame parts, by id.
  final List<(String, ExtensionView)> extensionViews = [
    for (final e in GameExtensions.all)
      if (e.newView() case final v?) (e.id, v),
  ];

  /// The UI models of the painted frame that the player's UI layer draws,
  /// one per extension with screens, by the extension's id.
  late final List<(String, UiReplica)> shownUis = [
    for (final (id, v) in extensionViews)
      if (v.shownUi case final ui?) (id, ui),
  ];

  /// Brings what the extensions show to the frame [frame], whose picture
  /// the renderer paints now.
  void showFrame(int frame) {
    final i = frame & (_ring - 1);
    shownClock = _frameAt[i] == frame ? _clockAt[i] : clock;
    for (var i = 0; i < extensionViews.length; i++) {
      extensionViews[i].$2.show(frame);
    }
  }

  /// The game clock of the frame that [showFrame] showed last, the clock
  /// that the screens over the picture move by.
  double shownClock = 0;

  /// The clock of each recent frame by its number, in a ring longer than
  /// the frames that a picture lags.
  static const _ring = 32;
  final _clockAt = Float64List(_ring);
  final _frameAt = Int64List(_ring)..fillRange(0, _ring, -1);

  /// True while an extension draws scenes in the renderer's place.
  bool get scenesReplaced {
    for (var i = 0; i < extensionViews.length; i++) {
      if (extensionViews[i].$2.replacedScenes.isNotEmpty) return true;
    }
    return false;
  }

  bool _replaces(String nameLower) {
    for (var i = 0; i < extensionViews.length; i++) {
      if (extensionViews[i].$2.replacedScenes.contains(nameLower)) return true;
    }
    return false;
  }

  /// The agents' states as the player reads them: one per agent with a
  /// chore state, in the sim's order, with a mover mark while a chore moves
  /// it (no poses: they come with the world's delta). Made again only when
  /// the order or a mark changes.
  final _stateOf = <String, AgentState>{};
  final _records = PoseRecordReader();
  final _moved = <String>{};
  List<String> _stateOrder = const [];
  static final _movedMark = JointValue.identity();

  /// [agent]'s state as the player reads it ([_stateOf]).
  AgentState _stateFor(String agent) => AgentState(
    const {},
    const {},
    _moved.contains(agent) ? _movedMark : null,
  );

  /// [log]: the sim's own event log (one isolate), else a replica log whose
  /// adds are forwarded to the sim as [LogOp]s. With [store] the replica
  /// reads the anchors, the world poses and the camera from the sim's frame
  /// store and applies no records of them. A view with a [store] and without
  /// [plans] serves an isolate that builds no plans. It keeps no poses,
  /// skeletons, chore states or attachments and marks no changes.
  GameView(
    SliceIndex slice, {
    EventLog? log,
    SimStoreReader? store,
    bool plans = true,
  }) : this._(
         slice,
         log,
         store == null ? null : StoreWorld(store, slice),
         lean: store != null && !plans,
       );

  GameView._(this.slice, EventLog? log, this._store, {required bool lean})
    : _lean = lean,
      // The UI binds each frame as it comes. The build keeps one more.
      props = PropsReader(keepMost: lean ? 1 : 2),
      runtime = Runtime.replica(slice, eventLog: log, nodes: _store?.nodes) {
    if (_store case final s?) {
      runtime.world.poseOf = s.poseOf_;
      s.nodes.props = props;
    }
    // The build and the UI read the values of the sets in the property
    // store's bound frame.
    runtime.props.backing = props;
    if (log == null) {
      runtime.log.forward = (t, type, fields) =>
          onInput?.call(LogOp(t, type, fields));
    }
    runtime.onTouch = (kind, agent, entry) =>
        onInput?.call(TouchOp(kind, agent, entry?.index));
    slice.liveAgent = (k) => k < _found.length ? _found[k]?.data : null;
    slice.liveAgentReportsChanges = true;
  }

  /// The player's slice (the same slice on disk as the sim's).
  final SliceIndex slice;

  /// The replica's reads of the sim's frame store, null for a replica that
  /// applies every record.
  final StoreWorld? _store;

  /// The reader of the sim's frame store, null for a replica that applies
  /// every record.
  SimStoreReader? get store => _store?.store;

  /// The reader of the sim's property store, which binds the store's frame
  /// of each snapshot applied. Null for a view without a store reader.
  final PropsReader? props;

  /// True for a view over a store whose isolate builds no plans.
  final bool _lean;

  /// Returns null when the slots of [f]'s store frame and property store
  /// frame are bound or kept, or when the view reads no store. Otherwise
  /// applies [f]'s tables and returns a wait for the slots of at most a
  /// second each. A store attached with a snapshot sends its slots after
  /// it.
  Future<bool>? slotArrival(FrameSnapshot f) {
    final p = props;
    if (p != null && f.propsFrame != 0) {
      p.apply(f.propsTables);
      if (!p.has(f.propsStore, f.propsFrame)) {
        return _bothArrived(f);
      }
    }
    final s = _store?.store;
    if (s == null || f.storeFrame == 0) return null;
    s.apply(f.store);
    if (s.has(f.storeFrame)) return null;
    return s.arrival(f.storeFrame, const Duration(seconds: 1));
  }

  // alloc-cold: a wait after a store's attach
  Future<bool> _bothArrived(FrameSnapshot f) async {
    const wait = Duration(seconds: 1);
    final props = await this.props!.arrival(f.propsStore, f.propsFrame, wait);
    final s = _store?.store;
    if (s == null || f.storeFrame == 0) return props;
    s.apply(f.store);
    return await s.arrival(f.storeFrame, wait) && props;
  }

  // alloc-cold: a snapshot applied outside the frames' steps
  /// Applies [f] once the slot of its store frame has arrived
  /// ([slotArrival]).
  Future<void> applyArrived(FrameSnapshot f) async {
    if (slotArrival(f) case final w?) await w;
    apply(f);
  }

  /// Writes the world matrix of [agent] into [out] and returns it, from the
  /// sim's store for a live name, else from the replica's world.
  Matrix4 worldInto(String agent, Matrix4 out) =>
      _store?.worldInto(agent, out) ?? false
      ? out
      : runtime.world.worldInto(agent, out);

  /// The replica runtime: properties, states, placement, log, time, camera.
  final Runtime runtime;

  /// Ops the replica owes the sim (touches; log lines with a replica log).
  void Function(InputOp op)? onInput;

  int frame = 0;
  double clock = 0;
  bool rendered = true;
  String? sliceEnded;
  bool focused = false, godMode = false;

  /// The exe's render quality level and the prefs' Render Quality, echoed
  /// from the sim.
  int renderQuality = 0, renderQualityPref = 7;

  /// The frame's final anti-aliasing (from the prefs and the level).
  FinalAntiAliasing antiAliasing = FinalAntiAliasing.smaa;
  ({double x, double y}) cursor = (x: 0, y: 0);
  bool cursorHidden = false;

  /// The screen's aspect and force flag (DrawFrame).
  double aspect = 16 / 9;
  bool forceAspect = false;

  /// A replaying route's recorded screen in device pixels, 0 when live
  /// (DrawFrame.routeScreenWidth).
  int routeScreenWidth = 0, routeScreenHeight = 0;
  CursorLook? cursorLook;

  /// The screen overlays' quads this frame.
  List<ScreenQuad> screenQuads = const [];

  /// The shown scene's Enlighten maps this frame (DrawFrame.enlighten),
  /// kept objects whose texels are the sim's blocks read in place.
  List<EnlightenMap> enlightenMaps = const [];
  final _maps = <EnlightenMap>[];

  /// Each block's view by address (the sim's blocks come back and go out
  /// again, so the views repeat).
  final _mapViews = <int, Uint8List>{};

  /// The shown scene's probe-lit agents' SH this frame by entry index.
  Map<int, Float32List> probeSH = const {};

  /// The shown scene's duster passes due this frame, with each scene's
  /// points as the sim sent them once.
  List<EnlightenDusterRequest> dusterRequests = const [];
  final _dusterPoints = <String, List<Float32List>>{};
  OverlayModel overlayModel = OverlayModel(const []);

  /// The active scenes in order.
  List<SceneFrame> active = const [];

  /// [active] as the renderer draws them: a scene that the UI draws in its
  /// place ([UiReplica.replaced]) is hidden.
  List<SceneFrame> drawn = const [];

  void _setDrawn() {
    var any = false;
    for (var i = 0; i < active.length && !any; i++) {
      any = _taken(active[i]);
    }
    if (!any) {
      drawn = active;
      return;
    }
    // alloc: only when the scenes or the replaced ones change
    drawn = [
      for (final s in active)
        _taken(s)
            ? SceneFrame(
                s.name,
                hidden: true,
                renderPriority: s.renderPriority,
                runtimeAgents: s.runtimeAgents,
              )
            : s,
    ];
  }

  bool _taken(SceneFrame s) => !s.hidden && _replaces(s.name.toLowerCase());

  /// The last draw frame's answers: the shown scene's camera view and
  /// hidden flag, the drawn UI scenes' camera views (by lower-cased file).
  CameraView? shownCamera;
  bool shownHidden = false;
  Map<String, CameraView?> cameras = const {};

  /// The runtime's property agents (the sim's views, in creation order).
  final propertyAgents = <String>[];

  /// Agents whose visibility the game changed and scenes it asked to
  /// preload, since the player last drained them.
  final visibilityChanged = <String>{};
  final preloadRequests = <String>[];

  /// Scenes the game is about to open (FrameSnapshot.upcoming), since the
  /// player last drained them.
  final upcoming = <String>[];

  /// Scenes with the game time the game needs them (FrameSnapshot
  /// .scheduled), since the player last drained them.
  final scheduled = <({String scene, double at})>[];

  /// FrameSnapshot.sceneEndsIn of the last frame applied.
  double sceneEndsIn = -1;

  /// Lua's cursor moves of the last frame.
  List<(double, double)> cursorSets = const [];

  /// FrameSnapshot.savePreviews since the player last drained them.
  final savePreviews = <String>[];

  final _byName = <String, List<ViewAgent>>{};

  /// [_byName]'s lists by agent key.
  final _byKey = <List<ViewAgent>?>[];

  /// The live agent that each agent key finds: the one of the scene with the
  /// highest agent priority, the first of a tie, as the game's scenes pick.
  final _found = <ViewAgent?>[];
  final _foundPriority = <int?>[];
  final _poses = PoseBinder();
  final _byEntry = <int, ViewAgent>{};
  final texts = <int, String>{};
  int textureOverrideVersion = 0;
  Map<int, TextureOverrides> _textures = const {};

  /// Hear each snapshot and draw answer just before this replica applies
  /// it, so another replica can be kept in step (the player's build
  /// isolate).
  void Function(FrameSnapshot f)? onApply;
  void Function(DrawFrame d)? onApplyDraw;

  /// The agents that each applied snapshot changed.
  final changes = SnapshotChanges();

  /// Hear each snapshot once this replica applied it (S1's plan maker steps
  /// its particle emitters on it).
  void Function(FrameSnapshot f)? onApplied;

  /// The bytes of the extensions' frame parts applied since the profile
  /// last read them, such as the UI model's deltas.
  int extensionBytes = 0;

  /// Brings the replica to [f]'s frame.
  void apply(FrameSnapshot f) {
    onApply?.call(f);
    final changes = this.changes..begin();
    final store = _store;
    store?.bind(f.store, f.storeFrame);
    props
      ?..apply(f.propsTables)
      ..bind(f.propsStore, f.propsFrame);
    if (f.propsCheck case final m? when props != null) {
      checkPropsReads(props!, m, f.frame, _lean ? 'ui' : 'build');
    }
    final lean = _lean;
    final located =
        f.world.locations.isNotEmpty || f.world.removedLocations.isNotEmpty;
    if (!lean &&
        (f.runtimeEntries.isNotEmpty ||
            f.liveAgents != null ||
            f.skeletons.isNotEmpty ||
            f.scenes != null ||
            f.textures != null ||
            f.textureVersion != textureOverrideVersion ||
            f.propsTables?.descriptor != null ||
            located && store == null)) {
      changes.every();
    }
    final replacedBefore = scenesReplaced;
    final parts = f.extensions;
    for (var i = 0; i < extensionViews.length; i++) {
      final (id, v) = extensionViews[i];
      final part = parts?[id];
      if (part != null) extensionBytes += part.length;
      v.apply(part, f.frame);
    }
    for (final (name, json, key) in f.runtimeEntries) {
      final a = slice.addRuntimeAgent(name, json);
      if (a.key != key) {
        throw StateError(
          'The replica gave run-time agent $name the key ${a.key}, the sim $key.',
        );
      }
    }
    if (f.liveAgents case final live?) {
      _byName.clear();
      _byEntry.clear();
      _byKey
        ..clear()
        ..length = slice.agentKeyCount;
      _found
        ..clear()
        ..length = slice.agentKeyCount;
      _foundPriority
        ..clear()
        ..length = slice.agentKeyCount;
      for (final (:entry, :scene, :priority) in live) {
        final a = ViewAgent(slice.agentAt(entry), scene);
        final k = a.data.key;
        final l = _byName.putIfAbsent(a.name.toLowerCase(), () => [])..add(a);
        _byKey[k] = l;
        _byEntry[entry] = a;
        if (_found[k] == null || priority > _foundPriority[k]!) {
          _found[k] = a;
          _foundPriority[k] = priority;
        }
      }
      slice.liveAgentsChanged();
    }
    // The view reads the property store in place and takes the frame's
    // changes from its tables.
    if (f.propsFrame != 0) runtime.props.applyTables(f.propsTables);
    if (!lean) _applyWorld(f, store, changes);
    runtime
      ..time = f.time
      ..camera.current = store == null ? f.cameraCurrent : store.camera();
    if (f.logTail case final tail?) runtime.log.append(tail);
    frame = f.frame;
    clock = f.clock;
    _frameAt[frame & (_ring - 1)] = frame;
    _clockAt[frame & (_ring - 1)] = clock;
    rendered = f.rendered;
    sliceEnded = f.sliceEnded;
    focused = f.focused;
    godMode = f.godMode;
    renderQuality = f.renderQuality;
    renderQualityPref = f.renderQualityPref;
    antiAliasing = f.antiAliasing;
    if (f.scenes case final scenes?) active = scenes;
    if (f.scenes != null ||
        parts != null && (replacedBefore || scenesReplaced)) {
      _setDrawn();
    }
    propertyAgents.addAll(f.propertyAgents);
    visibilityChanged.addAll(f.visibilityChanged);
    preloadRequests.addAll(f.preloadRequests);
    upcoming.addAll(f.upcoming);
    if (f.scheduled.isNotEmpty) scheduled.addAll(f.scheduled);
    sceneEndsIn = f.sceneEndsIn;
    cursorSets = f.cursorSets;
    if (f.savePreviews.isNotEmpty) savePreviews.addAll(f.savePreviews);
    textureOverrideVersion = f.textureVersion;
    if (f.textures case final t?) _textures = t;
    // The replica no longer names what this snapshot replaced: those pose
    // blocks go back to the sim with the next request (the binding reads
    // this frame's, which stay held).
    onInput?.call(ReleaseOp(f.frame));
    onApplied?.call(f);
  }

  /// Applies the skeletons, the poses or the store's changes, the chore
  /// states and the attachments of [f], which a view that serves plans keeps.
  void _applyWorld(
    FrameSnapshot f,
    StoreWorld? store,
    SnapshotChanges changes,
  ) {
    changes.addSets(runtime, runtime.props.applied);
    if (f.skeletons.isNotEmpty) _poses.addSkeletons(f.skeletons);
    for (final p in f.world.poses.values) {
      _poses.bind(p);
    }
    for (final p in f.world.absolutePoses.values) {
      _poses.bind(p);
    }
    f.world.poses.forEach(_changedKey_);
    f.world.absolutePoses.forEach(_changedKey_);
    f.world.anchors.forEach(_changedKey_);
    if (store != null) {
      store
        ..notePoses(f.world.poses)
        ..mark(changes);
    } else {
      if (f.world.anchorRecords case final r?) {
        for (var i = 0; i < r.keys.length; i++) {
          changes.add(lowerName(r.keys[i]));
        }
        for (var i = 0; i < r.removed.length; i++) {
          changes.add(lowerName(r.removed[i]));
        }
      }
      // The packed poses as records: this replica's kept pose objects moved.
      if (f.world.poseRecords case final PoseRecords r) {
        _records.read(r, _poses);
        runtime.world.applyPoses(_records.poses, _records.absolutePoses);
        for (var i = 0; i < r.agents.length; i++) {
          changes.add(lowerName(r.agents[i]));
        }
      }
    }
    if (f.moved != null || f.stateOrder != null) {
      f.moved?.forEach((agent, m) {
        m ? _moved.add(agent) : _moved.remove(agent);
        _stateOf.remove(agent);
      });
      if (f.stateOrder case final order?) _stateOrder = order;
      runtime.states = {
        for (final k in _stateOrder) k: _stateOf[k] ??= _stateFor(k),
      };
    }
    // The sim's store gives the runtime attachments and the worlds of
    // attached agents. A change of attachments then changes the agents that
    // it names and those that hang from them, which the frame source finds
    // by name.
    store?.applyAttachments(runtime.world, changes);
    runtime.world.applyDelta(f.world);
  }

  void _changedKey(String agent, Object? _) => changes.add(lowerName(agent));
  late final _changedKey_ = _changedKey;

  /// Takes the game's answers for drawing this frame.
  void applyDraw(DrawFrame d) {
    onApplyDraw?.call(d);
    shownCamera = d.shownCamera;
    shownHidden = d.shownHidden;
    cameras = d.cameras;
    texts.addAll(d.texts);
    textLines = d.textLines;
    cursor = d.cursor;
    cursorHidden = d.cursorHidden;
    cursorLook = d.cursorLook;
    screenQuads = d.screenQuads;
    overlayModel = d.overlay;
    aspect = d.aspect;
    forceAspect = d.forceAspect;
    routeScreenWidth = d.routeScreenWidth;
    routeScreenHeight = d.routeScreenHeight;
    enlightenMaps = _enlightenOf(d.enlighten);
    probeSH = d.probeSH;
    _dusterPoints.addAll(d.dusterPoints);
    dusterRequests = d.dusters.isEmpty ? const [] : _requests(d.dusters);
  }

  /// [due] as requests, each kept by scene and light and its update moved.
  List<EnlightenDusterRequest> _requests(List<(String, String, int)> due) {
    final out = _due..clear();
    for (final (scene, light, at) in due) {
      final points = _dusterPoints[scene];
      if (points == null) continue;
      final r = (_keptRequests[scene] ??= {})[light] ??= _newRequest(
        scene,
        light,
        points,
      );
      out.add(r..at = at);
    }
    return out;
  }

  // alloc-cold: once per light whose duster pass comes due
  static EnlightenDusterRequest _newRequest(
    String scene,
    String light,
    List<Float32List> points,
  ) => EnlightenDusterRequest(scene, light, 0, points);

  final _due = <EnlightenDusterRequest>[];
  final _keptRequests = <String, Map<String, EnlightenDusterRequest>>{};

  List<EnlightenMap> _enlightenOf(List<EnlightenDraw> draws) {
    if (draws.isEmpty) return const [];
    for (var i = 0; i < draws.length; i++) {
      final e = draws[i];
      final n = e.width * e.height * 8;
      final texels = e.bytes ?? _mapView(e.address, n);
      if (_maps.length <= i) {
        // alloc: a kept map per system index, once
        _maps.add(EnlightenMap(e.system, e.width, e.height, texels));
      } else {
        _maps[i]
          ..system = e.system
          ..width = e.width
          ..height = e.height
          ..texels = texels;
      }
      _maps[i].version = e.version;
    }
    _maps.length = draws.length;
    return _maps;
  }

  Uint8List _mapView(int address, int n) {
    final had = _mapViews[address];
    if (had != null && had.length == n) return had;
    // The sim frees blocks idle for a while (PoseStore._freeIdle), so an
    // address can be another block's later: the views start over now and
    // then.
    if (_mapViews.length > 256) _mapViews.clear();
    // alloc: a view per block the sim sends, once
    return _mapViews[address] = Pointer<Uint8>.fromAddress(
      address,
    ).asTypedList(n);
  }

  /// `Agent::Find`: the live agent of [name] that the game's scenes find.
  ViewAgent? findAgent(String name) {
    final k = slice.agentKey(name);
    return k < 0 || k >= _found.length ? null : _found[k];
  }

  /// The live agents' names (lower-case).
  Iterable<String> get liveNames => _byName.keys;

  /// The live agent whose entry is [entry].
  ViewAgent? agentOf(SliceAgent entry) => _byEntry[entry.index];
  bool isLive(SliceAgent entry) => _byEntry.containsKey(entry.index);

  /// The active scene [name] (`.scene` added if missing), if active.
  SceneFrame? activeScene(String name) {
    final dot = name.lastIndexOf('.');
    final file = '${dot < 0 ? name : name.substring(0, dot)}.scene'
        .toLowerCase();
    for (final s in active) {
      if (s.name.toLowerCase() == file) return s;
    }
    return null;
  }

  /// The drawn texts linked to a subtitle line: each one's playback
  /// fraction this frame ([DrawFrame.textLines]).
  Map<int, double> textLines = const {};

  /// [a]'s linked line's playback fraction, null when it has no line.
  double? textLineOf(ViewAgent a) => textLines[a.data.index];

  /// The string [a] shows (its world text), "" when none was sent.
  String textOf(ViewAgent a) => texts[a.data.index] ?? '';

  /// One isolate: [a]'s dialog text resolved in the game now and its string
  /// (the player's layout resolves as it goes, as the game's layout does).
  String Function(ViewAgent a)? liveText;

  /// The string [a] shows as the player lays it out: [liveText], else the
  /// one the sim sent.
  String resolveText(ViewAgent a) => liveText?.call(a) ?? textOf(a);

  /// [a]'s texture overrides, if a Shader* call touched it.
  TextureOverrides? textureOverridesOf(ViewAgent a) => _textures[a.data.index];

  /// The bottom scene: the first active scene that isn't hidden.
  String? get bottomScene {
    for (final s in active) {
      if (!s.hidden) return s.name;
    }
    return null;
  }
}
