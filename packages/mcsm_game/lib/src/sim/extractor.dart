// The sim side of the boundary (perf plan C2): after each game tick, what
// the player reads of the game, as a FrameSnapshot of changes; before the
// next tick, the player's FrameInput applied in order.
import 'dart:io' show Platform;
import 'dart:typed_data' show Uint8List;

import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:prismarine_kept/prismarine_kept.dart';

import '../api/rest.dart' show cameraFarOf, cameraFov, cameraNearOf;
import '../ecs/sim_store.dart';
import '../enlighten/enlighten_update.dart' show enlightenOf;
import '../lua/objects.dart' show symbolOfLua;
import '../persist/user_store.dart' show UserStore;
import '../scenes/scenes.dart';
import '../session/session.dart';
import '../ui/overlay.dart' show OverlayModel;
import '../ui/text2.dart' show textLineProgress;
import 'enlighten_draw.dart';
import 'event_ring.dart';
import 'frame.dart';
import 'packed_pose.dart';
import 'part_clock.dart';
import 'pose_store.dart';
import 'props_read_check.dart';

/// Builds each frame's [FrameSnapshot] from [game] (whose property store it
/// tracks from now on).
///
/// The player's reads are done here ([extractDraw]), for the scenes it
/// draws: each drawn scene's camera (`Scene::GetCamera` caches its answer;
/// the tick's camera check already asked every active scene) and each world
/// text's string (resolved by the tick itself, so nothing here moves the
/// game: a route replays the same whatever the player loaded when).
class FrameExtractor {
  FrameExtractor(
    this.game, {
    this.shareLog = false,
    bool eventRing = false,
    bool packPoses = true,
    bool? poseStore,
    bool? frameStore,
    bool? records,
  }) : _packer = packPoses
           ? PosePacker(
               store:
                   (poseStore ??
                       Platform.environment['MCSM_POSE_STORE'] != 'off')
                   ? PoseStore()
                   : null,
             )
           : null {
    final packer = _packer;
    if (packer != null &&
        (frameStore ?? Platform.environment['MCSM_ECS'] != 'off')) {
      simStore = SimStore(
        game,
        checked: Platform.environment['MCSM_ECS_CHECK'] == '1',
      )..parts = _parts;
    }
    this.records = records ?? simStore == null;
    if (_parts.on) game.runtime.props.publishLap = _parts.lap;
    // alloc: the event ring, once per extractor
    if (eventRing && !shareLog) ring = EventRing();
    game.onCursorSet = (x, y) => _cursorSets.add((x, y));
    game.onGameSaved = (bundle) {
      if (game.store case final store? when store.writable) {
        _savePreviews.add(UserStore.previewPath(store.dir, bundle));
      }
    };
    // The player's release of a frame (ReleaseOp): its poses' blocks that
    // later frames replaced come back.
    game.onPoseRelease = (frame) => _packer?.store?.release(frame);
  }

  /// The snapshot's poses' blocks (null: poses as lists of their own, or
  /// the engine's maps).
  PoseStore? get poseStore => _packer?.store;

  /// The frame store that each frame's extraction writes, null with
  /// `MCSM_ECS=off` or without packed poses.
  SimStore? simStore;

  /// True when the snapshots carry the anchor and pose records, the chore
  /// states and the camera beside the store. A replica without the store
  /// reads them. By default only an extractor without a store sends them.
  late final bool records;

  /// Ends the frame store.
  void close() => simStore?.close();

  final GameSession game;

  final _parts = PartClock();

  /// The ring that holds the frames' one-shot events for a player on
  /// another isolate, which reads them with an [EventRingReader]. Null: the
  /// frame message holds them.
  EventRing? ring;

  /// True with `MCSM_EXTRACT_PARTS=1`, which times the extraction's parts.
  bool get timesParts => _parts.on;

  /// The shown scene's Enlighten maps in the draw answers.
  final _enlighten = EnlightenDraws();

  /// One isolate: the player reads the sim's own event log (no tail sent).
  final bool shareLog;

  /// Packs the snapshot's poses (into [poseStore]'s blocks unless
  /// `MCSM_POSE_STORE=off`); null sends the engine's own maps.
  final PosePacker? _packer;

  Map<String, JointValue>? _packOne(String _, Map<String, JointValue>? v) =>
      v == null ? null : _packer!.pack(v);
  late final _packOne_ = _packOne;

  /// Writes a changed pose from the world's delta into the records and into
  /// the pose store, whose slot holds the block for this frame. A pose not
  /// over a skeleton goes into this frame's other poses.
  void _onPose(String key, Map<String, JointValue>? value, bool absolute) {
    final packer = _packer!, store = packer.store!, f = game.frame;
    final slot = absolute
        ? _worldAbsSlots[key] ??= store.slot('wa:$key')
        : _worldSlots[key] ??= store.slot('w:$key');
    if (value == null) {
      store.holdAt(slot, 0, f);
      _records.add(key, -1, 0, 0, absolute);
      return;
    }
    final skeleton = packer.packToStore(value);
    if (skeleton < 0) {
      store.holdAt(slot, 0, f);
      final other = absolute
          ? _otherAbsolute ??= <String, Map<String, JointValue>?>{}
          : _otherPoses ??= <String, Map<String, JointValue>?>{};
      other[key] = packer.pack(value);
      return;
    }
    store.holdAt(slot, packer.lastAddress, f);
    _records.add(
      key,
      skeleton,
      packer.lastAddress,
      packer.lastFloats,
      absolute,
    );
  }

  late final _onPose_ = _onPose;

  /// The world poses not over a skeleton that changed since the last
  /// frame, packed for the snapshot, as the store holds no joint names for
  /// them. Null when none.
  Map<String, Map<String, JointValue>?>? _storeOtherPoses() {
    final noted = simStore!.otherPoses;
    if (noted.isEmpty) return null;
    Map<String, Map<String, JointValue>?>? other;
    final world = game.runtime.world;
    for (var i = 0; i < noted.length; i++) {
      final pose = world.pose(noted[i]);
      if (pose == null || poseSkeleton(pose) != null) continue;
      // alloc: a frame that sends a pose not over a skeleton
      (other ??= {})[noted[i]] = _packer!.pack(pose);
    }
    noted.clear();
    return other;
  }

  // [extract]'s walk over the states: whether their order changed and whose
  // movers started or stopped.
  bool _orderChanged = false;
  int _orderAt = 0;
  Map<String, bool>? _moved;
  late final _stateOne_ = _stateOne;

  void _stateOne(String key, AgentState value) {
    if (!_orderChanged && _order[_orderAt] != key) _orderChanged = true;
    _orderAt++;
    final m = value.mover != null || value.moverAdditive != null;
    if (m != _sentMoved.contains(key)) {
      (_moved ??= {})[key] = m;
      m ? _sentMoved.add(key) : _sentMoved.remove(key);
    }
  }

  // A tear-off made once (perf: a closure a frame).
  late final _visitAnchors_ = _visitAnchors;

  void _visitAnchors(AnchorWriter w) {
    final scenes = game.scenes;
    for (final named in scenes.liveAgentsByName) {
      // A name sends one anchor, the first visited: the agent that the name
      // finds goes first.
      if (named.length > 1) {
        if (scenes.findAgentByKey(named[0].data.key) case final a?) {
          a.anchorKey = w.visitKey(a.anchorKey, a.name, a.localTransform);
        }
      }
      for (var i = 0; i < named.length; i++) {
        final a = named[i];
        a.anchorKey = w.visitKey(a.anchorKey, a.name, a.localTransform);
      }
    }
  }

  Map<String, Map<String, JointValue>?>? _otherPoses, _otherAbsolute;

  final _cursorSets = <(double, double)>[];
  final _savePreviews = <String>[];
  int _liveVersion = -1, _textureVersion = -1;
  int _propertyAgentsSent = 0, _logSent = 0, _entriesSent = -1;
  List<String> _order = const [];

  /// The active scenes as last sent ([extract]).
  List<SceneFrame>? _sentScenes;

  /// [GameScenes.liveVersion] at the last walk of the active scenes'
  /// agents. Their run-time agents change only with a new version.
  int _scenesLive = -1;

  /// A scene drawn hidden, as the game hides it or as one of the game's UI
  /// (`ui_*`) in a session of scenery only ([GameSession.sceneryOnly]).
  bool _hidden(bool hidden, String name) =>
      hidden ||
      (game.sceneryOnly &&
          name.length > 3 &&
          name.codeUnitAt(0) | 0x20 == 0x75 &&
          name.codeUnitAt(1) | 0x20 == 0x69 &&
          name.codeUnitAt(2) == 0x5f);

  /// Whether the active scenes differ from [_sentScenes]: names, hidden,
  /// render priorities and their run-time agents in order.
  bool _scenesChanged() {
    final active = game.scenes.active, sent = _sentScenes;
    if (sent == null || sent.length != active.length) return true;
    for (var i = 0; i < active.length; i++) {
      final s = active[i], f = sent[i];
      if (f.name != s.name ||
          f.hidden != _hidden(s.hidden, s.name) ||
          f.renderPriority != s.renderPriority) {
        return true;
      }
    }
    final live = game.scenes.liveVersion;
    if (live == _scenesLive) return false;
    _scenesLive = live;
    for (var i = 0; i < active.length; i++) {
      final s = active[i], f = sent[i];
      final had = f.runtimeAgents;
      var k = 0;
      for (final a in s.agents) {
        if (!a.alive || !_slice.isRuntimeKey(a.data.key)) continue;
        if (k >= had.length || had[k] != a.data.index) return true;
        k++;
      }
      if (k != had.length) return true;
    }
    return false;
  }

  /// The state agents the player was last told a chore moves.
  final _sentMoved = KeptSet<String>();
  final _texts = <int, String>{};

  /// The pose store's slots of the world's poses by lower-cased agent name.
  final _worldSlots = <String, PoseSlot>{},
      _worldAbsSlots = <String, PoseSlot>{};

  SliceIndex get _slice => game.slice;
  bool get _episode => _slice.isEpisode;

  /// The 3D scene the player shows after its host sync: the first 3D
  /// scene in the exe's draw order (a single-scene slice's main scene).
  String? get _target => firstDrawn3dScene(_slice, [
    for (final s in game.scenes.active)
      (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
  ]);

  /// Whether the player's host sync after this frame shows another 3D scene
  /// than the one it showed when it asked ([req], asked ahead), or draws a
  /// 3D scene it has no host for yet (one SceneAdd put over or under it):
  /// the player may have to load that scene's host first, and the game's
  /// audio and draw answers wait for it (as one isolate ran them: after the
  /// sync).
  bool switchesShown(DrawRequest req) {
    if (!req.predictShown) return false;
    final t = _target;
    final target = t == null ? null : lowerName(t);
    final shown = req.shown;
    if (target != (shown == null ? null : lowerName(shown))) return true;
    for (final s in game.scenes.active) {
      final key = s.nameLower;
      if (s.hidden || key == target || req.hosts.contains(key)) continue;
      if (isHosted3d(_slice, s.name)) return true;
    }
    return false;
  }

  CameraView? _view(GameAgent? cam) {
    if (cam == null) return null;
    return CameraView(
      cam.name,
      cameraFov(game, cam),
      near: cameraNearOf(game, cam),
      far: cameraFarOf(game, cam),
    );
  }

  /// Each scene's world-text candidates: its entries with
  /// `module_text2.prop` (a single-scene slice: every agent, as the player
  /// listed them first).
  /// The lists by scene index, of scenes asked for by their own name; the
  /// others by lower-cased name.
  final _textCandidates = <List<SliceAgent>?>[];
  final _textCandidatesApart = <String, List<SliceAgent>>{};
  List<SliceAgent> _candidates(GameScene? scene, String name) {
    if (scene != null && scene.index >= 0 && name == scene.name) {
      final by = _textCandidates, i = scene.index;
      if (i >= by.length) by.length = i + 1;
      return by[i] ??= _newCandidates(scene.nameLower);
    }
    final lower = lowerName(name);
    return _textCandidatesApart[lower] ??= _newCandidates(lower);
  }

  // alloc-cold: a scene's first world texts.
  List<SliceAgent> _newCandidates(String lower) {
    bool text(SliceAgent a) => (a.json['props'] as List? ?? const []).any(
      (p) => '$p'.toLowerCase() == 'module_text2.prop',
    );
    return [
      if (_episode)
        for (final e in _slice.allAgents)
          if ((e.scene ?? _slice.sceneName ?? '').toLowerCase() == lower &&
              text(e))
            e,
      if (!_episode)
        for (final e in _slice.agents)
          if (text(e)) e,
    ];
  }

  /// The scene that the scene manager finds by [s]'s name.
  GameScene? _byName(GameScene s) =>
      s.index < 0 ? game.scenes.scene(s.name) : s.byName;

  static final _textString = symbolOfLua('Text String');

  /// The drawn host of [scene] lays out its world texts: each live
  /// candidate's dialog text resolved, its string sent when it changed.
  void _textsOf(GameScene? s, String scene, Map<int, String> out) {
    final ui = s != null && scene == s.name
        ? s.ui
        : lowerName(scene).startsWith('ui_');
    // The candidates, then the runtime agents with a "Text String" (cloned
    // menu labels), all picked before any is read, in kept scratch.
    final entries = _entriesScratch
      ..clear()
      ..addAll(_candidates(s, scene));
    if (s != null && s.active) {
      final agents = s.agents;
      for (var i = 0; i < agents.length; i++) {
        final a = agents[i];
        if (a.alive &&
            _slice.isRuntimeKey(a.data.key) &&
            game.propsOf(a).get(_textString) != null) {
          entries.add(a.data);
        }
      }
    }
    for (var k = 0; k < entries.length; k++) {
      final e = entries[k];
      final a = e.scene == null
          ? game.scenes.findAgentByKey(e.key)
          : game.scenes.agentOf(e);
      if (a == null || !a.alive || a.scene.nameLower.startsWith('ui_') != ui) {
        continue;
      }
      // Read only: the game resolved its shown texts at the end of the tick
      // (GameSession.tick). A resolve here, for the hosts the player happens
      // to have, would move the game with the player's loads.
      final text = game.textOf(a);
      final i = a.data.index;
      if (_texts[i] != text) out[i] = _texts[i] = text;
    }
  }

  final _drawnScratch = KeptList<GameScene>();
  final _entriesScratch = KeptList<SliceAgent>();
  final _textsScratch = KeptMap<int, String>();
  final _linesScratch = KeptMap<int, double>();

  /// The playback progress of [s]'s texts linked to a subtitle line into
  /// [out].
  static void _linesOf(GameScene? s, Map<int, double> out) {
    if (s == null) return;
    final agents = s.agents;
    for (var i = 0; i < agents.length; i++) {
      final a = agents[i];
      if (a.textLine == null || !a.alive) continue;
      out[a.data.index] = textLineProgress(a)!;
    }
  }

  /// The frame just ticked, for the player: the state it mirrors.
  FrameSnapshot extract({
    double dt = 0,
    List<(String, double)> phases = const [],
    List<(String, double)> timings = const [],
  }) {
    final rt = game.runtime;
    final parts = _parts..start(timings);
    // Run-time entries first: the replica's slice resolves them by name.
    final all = _slice.allAgents;
    if (_entriesSent < 0) _entriesSent = _slice.manifestCount;
    // Made only when an entry is new (perf: an empty list a frame).
    var entries = const <(String, Map<String, Object?>, int)>[];
    if (_entriesSent < all.length) {
      entries = [
        for (var i = _entriesSent; i < all.length; i++)
          (
            _slice.agentAt(i).name,
            _slice.agentAt(i).json,
            _slice.agentAt(i).key,
          ),
      ];
    }
    _entriesSent = all.length;
    // The active scenes only when they changed since the last sent (perf:
    // the list, a frame per scene and its agents' list each frame, copied
    // to the player and on to the builder).
    final List<SceneFrame>? scenes = _scenesChanged()
        ? _sentScenes = [
            for (final s in game.scenes.active)
              SceneFrame(
                s.name,
                hidden: _hidden(s.hidden, s.name),
                renderPriority: s.renderPriority,
                runtimeAgents: [
                  for (final a in s.agents)
                    if (a.alive && _slice.isRuntimeKey(a.data.key))
                      a.data.index,
                ],
              ),
          ]
        : null;

    // The states as the player reads them: their agents' order when it
    // changed, and whose movers started or stopped (perf: a packed copy of
    // every changed state, sent and copied again, each frame).
    // Walked through a tear-off made once, the walk's state in fields
    // (perf: a closure and its context a frame).
    final records = this.records;
    _orderChanged = records && rt.states.length != _order.length;
    _orderAt = 0;
    _moved = null;
    if (records) rt.states.forEach(_stateOne_);
    final orderChanged = _orderChanged;
    var moved = _moved;
    _moved = null;
    final sentMoved = _sentMoved;
    final order = orderChanged ? [...rt.states.keys] : null;
    if (order != null) {
      _order = order;
      // An agent gone from the states is no longer moved.
      if (sentMoved.isNotEmpty) {
        final now = order.toSet();
        for (final k in [...sentMoved]) {
          if (now.contains(k)) continue;
          sentMoved.remove(k);
          (moved ??= {})[k] = false;
        }
      }
    }

    List<LiveAgent>? live;
    if (game.scenes.liveVersion != _liveVersion) {
      _liveVersion = game.scenes.liveVersion;
      final prio = game.scenes.agentPriorityOf;
      live = [
        for (final a in game.scenes.liveAgents)
          (
            entry: a.data.index,
            scene: a.scene.name,
            priority: prio == null ? 0 : prio(a.scene),
          ),
      ];
    }

    Map<int, TextureOverrides>? textures;
    if (game.textureOverrideVersion != _textureVersion) {
      _textureVersion = game.textureOverrideVersion;
      textures = {
        for (final a in game.scenes.liveAgents)
          a.data.index: ?game.textureOverridesOf(a),
      };
    }

    // The list that only grows: no copy of every view per frame.
    final views = rt.propertyAgentList;
    final newViews = views.length == _propertyAgentsSent
        ? const <String>[]
        : views.sublist(_propertyAgentsSent);
    _propertyAgentsSent = views.length;

    // By position: a windowed log drops lines the replica has been sent.
    final log = rt.log, end = log.end;
    List<Map<String, Object?>>? tail;
    if (shareLog) {
      tail = null;
    } else if (_logSent >= end) {
      tail = const [];
    } else {
      final got = log.since(_logSent);
      tail = identical(got, log.lines) ? List.of(got) : got;
    }
    _logSent = end;
    if (!shareLog) log.trim(end);

    // Copied only when not empty (perf: three lists a frame, most empty).
    var visibility = game.visibilityChanged.isEmpty
        ? const <String>[]
        : [...game.visibilityChanged];
    game.visibilityChanged.clear();
    var preloads = game.preloadRequests.isEmpty
        ? const <String>[]
        : [...game.preloadRequests];
    game.preloadRequests.clear();
    var upcoming = game.upcoming.isEmpty
        ? const <String>[]
        : [...game.upcoming];
    game.upcoming.clear();
    final scheduler = game.scheduler;
    var scheduled = scheduler == null || scheduler.scenesChanged.isEmpty
        ? const <({String scene, double at})>[]
        : scheduler.takeChanged();
    var cursorSets = _cursorSets.isEmpty
        ? const <(double, double)>[]
        : [..._cursorSets];
    _cursorSets.clear();
    var savePreviews = _savePreviews.isEmpty
        ? const <String>[]
        // alloc: the frame of a game save, a few per scene
        : [..._savePreviews];
    _savePreviews.clear();
    parts.lap('x.head');

    // Placement: anchors of every live agent (the first of a name), only
    // the changed ones as values.
    final packer = _packer;
    final store = packer?.store;
    // With the pose store, poses go into it and out as records as the world
    // finds them changed (perf: per animated agent a pose object, a record
    // and map entries, copied by every send on the way to the builder).
    // Without records the frame store alone holds the anchors and the poses.
    if (store != null || !records) {
      _records.begin();
      _otherPoses = _otherAbsolute = null;
    }
    var world = rt.world.takeDelta(
      anchorsInto: records ? _visitAnchors_ : null,
      sendsAnchors: records,
      // The frame store's Attachment rows carry the attachments.
      sendsLocations: records || simStore == null,
      sendsPoses: records,
      onPose: records && store != null ? _onPose_ : null,
    );
    parts.lap('x.world');
    // The records carry every pose, the ones not over a skeleton too.
    if (records) simStore?.otherPoses.clear();
    List<(int, List<String>)> skeletons = const [];
    if (packer != null) {
      if (!records) {
        if (_storeOtherPoses() case final other?) {
          // alloc: a frame that sends a pose not over a skeleton
          world = WorldDelta(
            locations: world.locations,
            poses: other,
            removedLocations: world.removedLocations,
          );
        }
      } else if (store != null) {
        final poseRecords = _records.take(store, game.frame);
        if (poseRecords != null ||
            _otherPoses != null ||
            _otherAbsolute != null) {
          world = WorldDelta(
            locations: world.locations,
            poses: _otherPoses ?? const {},
            absolutePoses: _otherAbsolute ?? const {},
            anchors: world.anchors,
            removedLocations: world.removedLocations,
            poseRecords: poseRecords,
            anchorRecords: world.anchorRecords,
          );
        }
      } else {
        // Packed in place: the delta's maps are its own, made this frame
        // (AgentWorld._diff; perf: a map per delta and a delta a frame).
        if (world.poses.isNotEmpty) world.poses.updateAll(_packOne_);
        if (world.absolutePoses.isNotEmpty) {
          world.absolutePoses.updateAll(_packOne_);
        }
      }
      skeletons = packer.takeNewSkeletons();
      packer.endFrame();
    }
    parts.lap('x.other');

    // The frame store after the world's delta and before the property
    // store's publish. Nothing between them writes the game.
    final sim = simStore?..write();
    // The parts of the store's write that the tick's end made, as `w.*`.
    if (sim != null && sim.tickParts.isNotEmpty) {
      for (final (k, v) in sim.tickParts) {
        // alloc: a part's name, with MCSM_EXTRACT_PARTS
        timings.add(('w.${k.substring(2)}', v));
      }
      sim.tickParts.clear();
    }
    parts.lap('x.store');
    // The property store's frame ends here, and its readers read it in
    // place. A write after it lands in the next frame. The tables come
    // first, as their first take makes the store again with the readers'
    // slots. A publish that finds every slot held makes a new store, whose
    // tables come next frame.
    rt.props.encodePending();
    parts.lap('x.bytes');
    final propsTables = rt.props.takeTables();
    parts.lap('x.tables');
    final propsStore = rt.props.storesMade;
    final propsFrame = rt.props.publish();
    parts.lap('x.props');
    // The one-shot events go into the ring when it has room for them.
    var events = const FrameEventsAt(0, 0, 0);
    if (ring case final r?) {
      final json = encodeFrameEvents(
        log: tail,
        visibility: visibility,
        preloads: preloads,
        upcoming: upcoming,
        scheduled: scheduled,
        cursorSets: cursorSets,
        savePreviews: savePreviews,
      );
      final end = json == null ? 0 : r.write(game.frame, json);
      if (end > 0) {
        // alloc: a frame whose events went into the ring
        events = r.at(end);
        tail = const [];
        visibility = preloads = upcoming = savePreviews = const [];
        scheduled = const [];
        cursorSets = const [];
      }
    }
    final snapshot = FrameSnapshot(
      time: rt.time,
      frame: game.frame,
      clock: game.clock,
      dt: dt,
      propsTables: propsTables,
      propsCheck:
          propsReadCheckEvery > 0 && game.frame % propsReadCheckEvery == 0
          ? propsReadHashes(rt.props)
          : null,
      propsStore: propsStore,
      propsFrame: propsFrame,
      stateOrder: order,
      moved: moved,
      world: world,
      skeletons: skeletons,
      scenes: scenes,
      liveAgents: live,
      runtimeEntries: entries,
      propertyAgents: newViews,
      visibilityChanged: visibility,
      preloadRequests: preloads,
      upcoming: upcoming,
      scheduled: scheduled,
      sceneEndsIn: game.sceneEnd.endsIn,
      cameraCurrent: records ? rt.camera.current : null,
      rendered: game.render.drawn,
      sliceEnded: game.sliceEnded,
      focused: game.controls.focused,
      godMode: game.godMode,
      renderQuality: game.display.renderQuality,
      renderQualityPref: game.renderQualityPref,
      antiAliasing: game.finalAntiAliasing,
      textureVersion: game.textureOverrideVersion,
      textures: textures,
      cursorSets: cursorSets,
      savePreviews: savePreviews,
      logTail: tail,
      phases: phases,
      timings: timings,
      extensions: _extensionsFrame(parts),
      storeFrame: sim?.lastFrame ?? 0,
      store: sim?.takeTables(),
      events: events,
    );
    parts
      ..lap('x.rest')
      ..stop();
    return snapshot;
  }

  /// The extensions' frame parts after their tick, timed as `x.ext`.
  Map<String, Uint8List>? _extensionsFrame(PartClock parts) {
    parts.lap('x.fields');
    final frame = (game.extensions..afterTick(game)).takeFrame();
    parts.lap('x.ext');
    return frame;
  }

  /// What the player draws, for the hosts it has ([req]): the cameras of
  /// the shown scene and of each other drawn scene (unhidden, with a host:
  /// UI scenes, other 3D scenes), then the world texts of those scenes and
  /// of the shown scene, the cursor and the overlay — read in the order the
  /// player read them in one isolate (a scene's camera and a text's resolve
  /// change the game).
  DrawFrame extractDraw(
    DrawRequest req, {
    List<(String, double)> timings = const [],
    bool replaying = false,
  }) {
    final shownName = req.predictShown ? _target : req.shown;
    final shown = shownName == null ? null : game.scenes.scene(shownName);
    final shownCamera = _view(shown?.camera);
    final cameras = <String, CameraView?>{};
    final drawn = _drawnScratch..clear();
    final shownKey = (shownName == null ? null : lowerName(shownName));
    final active = game.scenes.active;
    for (var i = 0; i < active.length; i++) {
      final s = active[i];
      final key = s.nameLower;
      if (s.hidden || key == shownKey || !req.hosts.contains(key)) continue;
      final cam = s.camera;
      cameras[key] = _view(cam);
      if (cam != null) drawn.add(s);
    }
    // The changed texts and the lines' progress gathered in kept maps and
    // sent as maps of their own only when there are some.
    final texts = _textsScratch..clear();
    if (req.texts) {
      for (var i = 0; i < drawn.length; i++) {
        final s = drawn[i];
        _textsOf(_byName(s), s.name, texts);
      }
      if (shownName case final sh?) _textsOf(shown, sh, texts);
    }
    // Texts linked to a subtitle line pace their playback by its time.
    final textLines = _linesScratch..clear();
    for (var i = 0; i < drawn.length; i++) {
      _linesOf(_byName(drawn[i]), textLines);
    }
    _linesOf(shown, textLines);
    final (dusters, dusterPoints) = _enlighten.dusters(game, shown);
    return DrawFrame(
      shownCamera: shownCamera,
      shownHidden: shown?.hidden ?? false,
      cameras: cameras,
      texts: texts.isEmpty ? const {} : Map.of(texts),
      textLines: textLines.isEmpty ? const {} : Map.of(textLines),
      cursor: game.controls.cursor,
      cursorHidden: game.controls.cursorHidden,
      cursorLook: game.controls.cursorLook,
      screenQuads: game.screenOverlays.quads,
      overlay: req.overlay ? game.overlay() : _noOverlay,
      timings: timings,
      aspect: game.display.renderAspect,
      forceAspect: game.display.forceAspect,
      routeScreenWidth: replaying ? game.display.renderWidth : 0,
      routeScreenHeight: replaying ? game.display.renderHeight : 0,
      enlighten: _enlighten.maps(game, shown, poseStore, game.frame),
      probeSH: _enlighten.probes(game, shown),
      dusters: dusters,
      dusterPoints: dusterPoints,
    );
  }
}

/// Applies the player's [ops] to [game] in order, before its next tick.
/// Returns the flags the player set (`autopilot`).
Map<String, bool> applyInput(GameSession game, Iterable<InputOp> ops) {
  final flags = <String, bool>{};
  final rt = game.runtime;
  for (final op in ops) {
    switch (op) {
      case KeyOp(:final vk, :final down):
        down
            ? game.controls.keysDown.add(vk)
            : game.controls.keysDown.remove(vk);
      case PostOp():
        game.post(op.event((x, y) => game.pick(x, y)));
      case PadOp(:final state):
        game.controls.pad = state;
      case HostCursorOp(:final x, :final y):
        game.controls.hostCursor = (x: x, y: y);
      case WindowOp(:final width, :final height):
        game.setDevice(width, height);
      case FocusOp(:final focused):
        game.controls.focused = focused;
      case ReleaseOp(:final frame):
        game.onPoseRelease?.call(frame);
      case DusterOp(:final scene, :final light, :final system, :final words):
        enlightenOf(game).deliverDust(scene, light, system, words, op.at);
      case TouchOp(:final kind, :final agent, :final entry):
        // Recorded with the frame (a route replays it).
        game.touch(kind, agent, entry);
      case LogOp(:final t, :final type, :final fields):
        rt.log.add(t, type, fields);
      case RenderQualityOp(:final value):
        game.hostRenderQuality(value);
      case PrefOp(:final key, :final value):
        game.hostPref(key, value);
      case ExtensionOp(:final id, :final event):
        game.postExtension(id, event);
      case FlagOp(:final name, :final value):
        if (name == 'godMode') {
          game.godMode = value;
        } else {
          flags[name] = value;
        }
    }
  }
  return flags;
}

/// The [PoseStore] block [pose] names (0: none).
final _records = PoseRecordWriter();

/// The overlay model of a draw that asked for none.
final _noOverlay = OverlayModel(const []);
