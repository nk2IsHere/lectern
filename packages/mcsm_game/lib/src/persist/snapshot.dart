// Game-state snapshots (formats/port/snapshot.md): the session's whole
// state between frames, written
// by the codecs of every package (Lua, chores, runtime, dialogs, game) and
// read into a fresh session built the same way (constructor only, no boot).
import 'dart:typed_data';

import 'package:mcsm_flow/mcsm_flow.dart' hide f32, hex64;
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:prismarine_replay/prismarine_replay.dart'
    show SnapshotTail, writeSnapshotTail;
import 'package:prismarine_snap/prismarine_snap.dart';

import '../api/chores.dart' show ControllerWait;
import '../api/combat.dart';
import '../api/dialog.dart' show DlgWait;
import '../api/idle.dart' show IdleSlotRef;
import '../api/saveload.dart' show SaveGame, SavedLocation, adoptSavedCopies;
import '../ext/session_extensions.dart';
import '../input/input.dart';
import '../input/pad.dart';
import '../lua/containers.dart';
import '../lua/objects.dart';
import '../lua/script_manager.dart';
import '../lua/script_thread.dart';
import '../scenes/resource_sets.dart';
import '../scenes/scenes.dart';
import '../session/session.dart';
import '../session/session_flow_host.dart';
import '../ui/style.dart';
import '../ui/subtitles.dart';
import '../ui/text2.dart';
import '../util/math3d.dart';
import '../walk/footsteps.dart';
import '../walk/locomotion.dart';
import '../walk/nav_cam.dart';
import '../walk/path_mover.dart';
import '../walk/triggers.dart';
import '../walk/walk_animator.dart';
import '../walk/walk_boxes.dart';
import 'event_log.dart';

/// Event-log lines only a real-time run writes (the preloader's `hitch`,
/// the player's `held` and `host`, `warning`): left out of event-log
/// comparisons and counts.
const realTimeLogLines = EventLog.realTimeTypes;

/// The event log's lines so far, and the ones that aren't real-time-only
/// ([realTimeLogLines]), counting those before a restored log's tail.
(int, int) eventLogCounts(EventLog log) {
  var kept = log.baseKept;
  for (final l in log.lines) {
    if (!realTimeLogLines.contains(l['type'])) kept++;
  }
  return (log.base + log.lines.length, kept);
}

/// The header flag of a snapshot with a UI mod's state in the format before
/// extensions. This build refuses it.
const _oldUiFlag = 4;

/// The header flag of a snapshot taken with extensions. The header lists
/// them. Their sections follow the known objects of a session without them.
const _extensionsFlag = 8;

/// The format version of a snapshot body.
const gameSnapshotVersion = 16;

/// How many of the event log's last lines a snapshot keeps (a restored
/// session's log starts with them, so a dump's log tail compares).
const snapshotLogTail = 400;

GameSession _session(SnapReader r) => r.env[GameSession]! as GameSession;

/// The reader's env key of the saves its store loaded.
const _storeSaves = 'game.storeSaves';

/// The codecs a game snapshot needs: every package's, the game's, and
/// [extra] (the host's: the audio bridge).
SnapRegistry gameSnapRegistry({void Function(SnapRegistry reg)? extra}) {
  final reg = SnapRegistry();
  registerLuaSnap(reg);
  registerRuntimeSnap(reg);
  registerFlowSnap(reg);
  registerFlowHostSnap(reg);
  registerStyleSnap(reg);
  registerExtensionSnap(reg);
  _registerGame(reg);
  // A scene set's value that is its manifest entry's own (the same object
  // as the entry's json holds): named by the entry and key.
  reg
    ..originOf = (w, o) {
      if (manifestValueOrigin(o) case (
        final a,
        final k,
        final local,
        final p,
      )) {
        return ('manifest', [a, k, local, p]);
      }
      if (flowValueOrigin(o) case (final doc, final i, final p)) {
        return ('flow', [doc, i, p]);
      }
      return null;
    }
    ..resolveOrigin = ((r, kind, args) => switch (kind) {
      'manifest' => (args[0]! as SliceAgent).manifestValue(
        args[1]! as String,
        args[2]! as bool,
        args[3]! as List,
      ),
      'flow' => flowValueAt(
        args[0]! as FlowDoc,
        args[1]! as int,
        args[2]! as List,
      ),
      _ => throw SnapError('origin $kind'),
    })
    ..originChanged = PropSet.valueMutated
    ..patchedOrigin = PropSet.markValueMutated;
  extra?.call(reg);
  return reg;
}

/// The objects a snapshot names on both sides (the fresh session has them):
/// their states are written in this order.
List<Object> _known(GameSession g, List<Object> extras) => [
  g.slice,
  g,
  g.runtime,
  g.runtime.props,
  g.runtime.engine,
  g.runtime.world,
  g.runtime.idle,
  g.runtime.camera,
  g.dlg,
  g.dlg.host,
  g.lua,
  g.lua.vm,
  g.lua.sm,
  g.lua.objects,
  g.lua.objects.cache,
  g.scenes,
  g.subtitles,
  g.rng,
  g.engineRng,
  g.controls.padPoll,
  ...g.extensions.snapObjects,
  ...extras,
];

/// A Lua state as the snapshot names it: its boot objects are the ones its
/// construction made, then (flag 1) its container metatable's; flag 2 marks
/// the session's first state (built over stubs of every engine name, as
/// later ones aren't).
LuaSnapState _luaState(LuaContext c) => LuaSnapState(c.vm, [
  ...c.bootObjects,
  ...c.objects.containerMetaObjects,
], flags: (c.objects.containerMetaMade ? 1 : 0) | (c.generation == 0 ? 2 : 0));

/// The writer's Lua env: the current state, and the session's closed ones
/// still in memory, so a snapshot that reaches one of their objects fails
/// (nothing of a closed state may outlive it: ScriptManager_Shutdown drops
/// the engine's refs before lua_close; see formats/telltale/engine-api/
/// scenes.md, "LoadScript and resets").
LuaSnapEnv _luaWriterEnv(GameSession g) => LuaSnapEnv.writer(
  _luaState(g.lua),
  closed: [
    for (final ref in g.luaStates)
      if (ref.target case final c? when !identical(c, g.lua)) _luaState(c),
  ],
);

/// The Lua state of [g] built for a snapshot's [flags]: the session's first
/// (its constructor's) or a new later one, with its container metatable
/// when the writer's had one.
LuaContext _luaFor(GameSession g, int flags) {
  final first = g.luaStates.first.target;
  final c = flags & 2 != 0 && first != null && identical(first, g.lua)
      ? first
      : LuaContext(g);
  if ((flags & 2 != 0) != (c.generation == 0)) {
    throw SnapError('no Lua state of the generation the snapshot needs');
  }
  if (flags & 1 != 0) c.objects.containerMeta;
  return c;
}

/// The bytes that check a state's boot objects are the writer's: their
/// count and a hash of their kinds and native names.
int _bootSignature(List<LuaObject> boot) {
  var h = 0xcbf29ce484222325;
  void add(int v) => h = (h ^ v) * 0x100000001b3;
  add(boot.length);
  for (final o in boot) {
    // The object's kind (a Type's hashCode differs between programs).
    add(switch (o) {
      LuaTable() => 1,
      LuaNative() => 2,
      LuaFunction() => 3,
      LuaUserdata() => 4,
      LuaThreadBase() => 5,
      _ => 6,
    });
    if (o is LuaNative) {
      for (final c in (o.name ?? '').codeUnits) {
        add(c);
      }
    }
  }
  return h;
}

/// Snapshot writing and reading for a [GameSession].
extension GameSessionSnapshots on GameSession {
  /// The session's state now (between frames) as a snapshot body. [extras]
  /// are the host's objects (the audio bridge), whose codecs [registry]
  /// holds; the reader passes the same objects of its own host.
  Uint8List writeSnapshot(
    SnapRegistry registry, {
    List<Object> extras = const [],
    Object? tail,
    bool trace = false,
    void Function(SnapWriter w)? inspect,
  }) {
    final w = SnapWriter(registry)..trace = trace;
    slice.snapResetKeys();
    w
      ..env[SliceIndex] = slice
      ..env[GameSession] = this
      ..env[Runtime] = runtime
      ..env[DlgManager] = dlg
      ..env[LuaSnapEnv] = _luaWriterEnv(this);
    final current = _luaState(lua);
    w
      ..uint(gameSnapshotVersion)
      ..int_(current.flags | (extensions.isEmpty ? 0 : _extensionsFlag));
    if (!extensions.isEmpty) extensions.writeHeader(w);
    w.int_(_bootSignature(current.boot));
    final known = _known(this, extras);
    for (final o in known) {
      w.known(o);
    }
    for (final o in known) {
      w.fillKnown(o);
    }
    w.finish();
    // The weak tables, for the keys the snapshot holds.
    w.sealStrong();
    snapWriteWeak(w);
    w.finish();
    // The event log's tail.
    final lines = runtime.log.lines;
    final from = lines.length > snapshotLogTail
        ? lines.length - snapshotLogTail
        : 0;
    var keptBefore = runtime.log.baseKept;
    for (var i = 0; i < from; i++) {
      if (!realTimeLogLines.contains(lines[i]['type'])) keptBefore++;
    }
    w.uint(runtime.log.base + from);
    w.uint(keptBefore);
    final tailLines = lines.sublist(from);
    w.uint(tailLines.length);
    for (var i = 0; i < tailLines.length; i++) {
      if (trace) w.traceMark('log line $i');
      w.value(tailLines[i]);
    }
    // The process counters last (the reader sets them after it made its
    // objects).
    final (nextId, randSeed) = luaSnapCounters();
    w
      ..int_(nextId)
      ..int_(randSeed)
      ..int_(GameAgent.nextSerial);
    w.finish();
    // A host object read later, after the reader's host makes it (the
    // audio bridge): its own section.
    writeSnapshotTail(w, tail);
    // The reverse indexes hold every chore and clip the slice let go but
    // the collector has not taken yet: kept to the next write, they would
    // hold them for good (rebuilt from the same still-live objects).
    slice.snapResetKeys();
    inspect?.call(w);
    return w.takeBytes();
  }

  /// Reads [bytes] (from [writeSnapshot]) into this fresh session (made by
  /// its constructor, not booted). [extras] are this host's objects that
  /// match the writer's.
  SnapshotTail readSnapshot(
    SnapRegistry registry,
    Uint8List bytes, {
    List<Object> extras = const [],
  }) {
    final r = SnapReader(registry, bytes);
    final version = r.uint();
    if (version != gameSnapshotVersion) {
      throw SnapError(
        'snapshot format $version, this build reads '
        '$gameSnapshotVersion',
      );
    }
    final flags = r.int_();
    if (flags & _oldUiFlag != 0) {
      throw SnapError(
        'the snapshot holds a UI mod in the format before extensions: '
        'take it again with this build',
      );
    }
    if (flags & _extensionsFlag != 0) {
      extensions.checkHeader(r);
    } else if (!extensions.isEmpty) {
      throw SnapError(
        'the snapshot was taken without the extensions '
        '${extensions.extensions.map((e) => e.id).join(', ')}, which this '
        'game folder has',
      );
    }
    lua = _luaFor(this, flags);
    if (_bootSignature(_luaState(lua).boot) != r.int_()) {
      throw SnapError('this build makes the Lua state differently');
    }
    r
      ..env[SliceIndex] = slice
      ..env[GameSession] = this
      ..env[Runtime] = runtime
      ..env[ChoreEngine] = runtime.engine
      ..env[DlgManager] = dlg
      ..env[FlowDocLookup] = dialogs.byName
      ..env[LuaSnapEnv] = LuaSnapEnv.reader(_luaState(lua));
    // The store's bundle sets as this fresh session loaded them (the
    // snapshot names the unchanged ones by their entry).
    final fromStore = <String, PropSet>{
      for (final b in resources.bundles.values)
        for (final set in b.values)
          if (set.snapOrigin case [_, final String name]) name: set,
    };
    r.env[_storeSaves] = {
      for (final e in resources.saveGames.entries)
        if (e.value.snapFromStore != null) e.value.snapFromStore!: e.value,
    };
    r.env[PropSetOrigins] = (List<String> origin) =>
        origin.length == 2 && origin[0] == 'store'
        ? fromStore[origin[1]]
        : null;
    final known = _known(this, extras);
    for (final o in known) {
      r.known(o);
    }
    for (final o in known) {
      r.fillKnown(o);
    }
    r.finish();
    snapReadWeak(r);
    r.finish();
    // The agents' joint values go into the pose store once every object is
    // read.
    runtime.engine.snapRestored();
    adoptSavedCopies(this);
    // The Style's idle chores move nothing again (not a snapshot field).
    style.markMoverless();
    runtime.log.base = r.uint();
    runtime.log.baseKept = r.uint();
    runtime.log.lines
      ..clear()
      ..addAll(r.list(() => r.value()! as Map<String, Object?>));
    final nextId = r.int_(), randSeed = r.int_(), serial = r.int_();
    r.finish();
    luaRestoreCounters((nextId, randSeed));
    GameAgent.nextSerial = serial;
    return SnapshotTail(r);
  }
}

void _registerGame(SnapRegistry reg) {
  snapListKind<GameAgent>();
  snapListKind<Controller>();
  snapListKind<SliceAgent>();
  snapMapKind<String, LuaTable>();
  reg
    // --- the session's own objects (the fresh one's) --------------------
    ..codec<GameSession>(
      'game.Session',
      write: (w, o) {
        o.snapWrite(w);
        w.strOrNull((o.dlg.host as SessionFlowHost).properties.gameLogicAgent);
      },
      read: (r, o) {
        o.snapRead(r);
        (o.dlg.host as SessionFlowHost).properties.gameLogicAgent = r
            .strOrNull();
      },
    )
    ..codec<SessionFlowHost>('game.FlowHost')
    ..codec<LuaContext>(
      'game.LuaContext',
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<LuaObjects>(
      'game.LuaObjects',
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<ObjectCache>(
      'game.ObjectCache',
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<ScriptManager>(
      'game.ScriptManager',
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<SceneManager>(
      'game.SceneManager',
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<SubtitleManager>(
      'game.Subtitles',
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<PadPoll>(
      'game.PadPoll',
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<Runtime>(
      'rt.Runtime',
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<PropertyStore>(
      'rt.Store',
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<ChoreEngine>(
      'chore.Engine',
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<AgentWorld>(
      'rt.World',
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<IdleManager>(
      'rt.Idle',
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<CameraDirector>(
      'rt.Camera',
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..add<SliceIndex>(
      FnCodec<SliceIndex>(
        'chore.Slice',
        write: (w, o) => o.snapWrite(w),
        read: (r, o) => o.snapRead(r),
      ),
      type: _sessionSliceType,
    )
    // --- the session's lazily made parts: the reader makes its own -------
    ..codec<ResourceSets>(
      'game.ResourceSets',
      writeNew: (w, o) {},
      make: (r) => _session(r).resourceSets,
      write: (w, o) => w.list(o.all, (s) {
        w
          ..str(s.name)
          ..int_(s.priority)
          ..boolean(s.enabled);
      }),
      read: (r, o) {
        final n = r.uint();
        if (n != o.all.length) throw SnapError('resource sets changed');
        for (final s in o.all) {
          if (r.str() != s.name) throw SnapError('resource sets changed');
          s
            ..priority = r.int_()
            ..enabled = r.boolean();
        }
      },
    )
    ..codec<InputMappers>(
      'game.Input',
      writeNew: (w, o) {},
      make: (r) => _session(r).input,
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<StyleSystem>(
      'game.Style',
      writeNew: (w, o) {},
      make: (r) => _session(r).style,
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<EventLogger>(
      'game.EventLogger',
      writeNew: (w, o) {},
      make: (r) => _session(r).events,
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<PhysicsWorld>(
      'game.Physics',
      writeNew: (w, o) {},
      make: (r) => PhysicsWorld.snapOf(_session(r)),
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    // --- scenes and agents ----------------------------------------------
    ..codec<GameScene>(
      'game.Scene',
      writeNew: (w, o) => w.str(o.name),
      make: (r) {
        final name = r.str();
        return _session(r).scenes.sceneExact(name) ??
            (throw SnapError('no scene $name'));
      },
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<GameAgent>(
      'game.Agent',
      writeNew: (w, o) {
        w.ref(o.data);
        w.ref(o.scene);
      },
      make: (r) => GameAgent(r.ref<SliceAgent>(), r.ref<GameScene>()),
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    // --- the Lua side's engine objects ------------------------------------
    ..codec<ScriptThread>(
      'game.ScriptThread',
      writeNew: (w, o) {
        w.ref(o.co);
        w.ref(o.handle);
      },
      make: (r) => ScriptThread(r.ref<LuaThread>(), r.ref<LuaTable>()),
      write: (w, o) {
        w
          ..int_(o.flags)
          ..int_(o.sleepCount)
          ..f64(o.timer)
          ..int_(o.frame)
          ..int_(o.callbackCount)
          ..value(o.detach)
          ..ref(o.prev)
          ..ref(o.next)
          ..boolean(o.linked);
      },
      read: (r, o) {
        o
          ..flags = r.int_()
          ..sleepCount = r.int_()
          ..timer = r.f64()
          ..frame = r.int_()
          ..callbackCount = r.int_()
          ..detach = r.ref<void Function()?>()
          ..prev = r.ref<ScriptThread?>()
          ..next = r.ref<ScriptThread?>()
          ..linked = r.boolean();
      },
    )
    ..codec<HandleRef>(
      'game.HandleRef',
      writeNew: (w, o) {
        w
          ..int_(o.crc)
          ..strOrNull(o.file)
          ..ref(o.owner);
      },
      make: (r) {
        final crc = r.int_(), file = r.strOrNull(), owner = r.value();
        return owner == null
            ? HandleRef(crc, file)
            : HandleRef.owned(crc, file, owner);
      },
    )
    ..codec<SymbolValue>(
      'game.Symbol',
      writeNew: (w, o) => w.int_(o.crc),
      make: (r) => SymbolValue(r.int_()),
    )
    ..codec<ContainerRef>(
      'game.ContainerRef',
      writeNew: (w, o) {
        w.str(o.type);
        w.value(o.value);
      },
      make: (r) => ContainerRef(r.str(), r.value()!),
    )
    ..codec<ContainerIterator>(
      'game.ContainerIterator',
      writeNew: (w, o) {
        w.ref(o.objects);
        w.ref(o.c);
      },
      make: (r) =>
          ContainerIterator(r.ref<LuaObjects>(), r.ref<ContainerRef>()),
      write: (w, o) {
        w
          ..int_(o.i)
          ..boolean(o.atEnd)
          ..value(o.node);
      },
      read: (r, o) {
        o
          ..i = r.int_()
          ..atEnd = r.boolean()
          ..node = r.value() as List?;
      },
    )
    ..codec<IdleSlotRef>(
      'game.IdleSlotRef',
      writeNew: (w, o) => w.int_(o.slot),
      make: (r) => IdleSlotRef(r.int_()),
    )
    ..codec<ControllerWait>(
      'game.ControllerWait',
      writeNew: (w, o) {
        w
          ..ref(o.sm)
          ..ref(o.thread)
          ..ref(o.controller);
      },
      make: (r) => ControllerWait(
        r.ref<ScriptManager>(),
        r.ref<ScriptThread>(),
        r.ref<Controller>(),
      ),
    )
    ..codec<DlgWait>(
      'game.DlgWait',
      writeNew: (w, o) {
        w.ref(o.sm);
        w.ref(o.thread);
      },
      make: (r) => DlgWait(r.ref<ScriptManager>(), r.ref<ScriptThread>()),
      write: (w, o) => w.boolean(o.live),
      read: (r, o) => o.live = r.boolean(),
    )
    // --- the session's subsystems ----------------------------------------
    ..codec<Subtitle>(
      'game.Subtitle',
      writeNew: (w, o) {
        w
          ..int_(o.id)
          ..ref(o.binding)
          ..ref(o.root)
          ..strOrNull(o.line?.nameCrc)
          ..int_(o.dialogInstance);
      },
      make: (r) {
        final id = r.int_();
        final binding = r.ref<ResourceBinding>();
        final root = r.ref<Controller>();
        final crc = r.strOrNull();
        return Subtitle(
          id,
          binding,
          root,
          crc == null ? null : _session(r).slice.line(crc),
          dialogInstance: r.int_(),
        );
      },
      write: (w, o) {
        w.boolean(o.active);
        w.boolean(o.shown);
      },
      read: (r, o) {
        o.active = r.boolean();
        o.shown = r.boolean();
      },
    )
    ..codec<AgentStyle>(
      'game.AgentStyle',
      writeNew: (w, o) => w.ref(o.agent),
      make: (r) => AgentStyle.snapNew(_session(r).style, r.ref<GameAgent>()),
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<WalkAnimator>(
      'game.WalkAnimator',
      writeNew: (w, o) => w.ref(o.agent),
      make: (r) => WalkAnimator.snapNew(_session(r), r.ref<GameAgent>()),
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<Locomotion>(
      'game.Locomotion',
      writeNew: (w, o) => w
        ..ref(o.agent)
        ..str(o.bgmFile),
      make: (r) => Locomotion.restore(_session(r), r.ref<GameAgent>(), r.str()),
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<PathMover>(
      'game.PathMover',
      writeNew: (w, o) => w.ref(o.agent),
      make: (r) => PathMover(_session(r), r.ref<GameAgent>()),
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<WalkPath>(
      'game.WalkPath',
      writeNew: (w, o) {
        w.list(o.segments, (s) {
          w
            ..ref(s.$1)
            ..ref(s.$2)
            ..int_(s.$3);
        });
        w.ref(o.start);
        w.ref(o.end);
      },
      make: (r) => WalkPath(
        r.list(() => (r.ref<Vec>(), r.ref<Vec>(), r.int_())),
        r.ref<Vec>(),
        r.ref<Vec>(),
      ),
    )
    ..codec<NavCam>(
      'game.NavCam',
      writeNew: (w, o) => w.ref(o.agent),
      make: (r) => NavCam.snapNew(_session(r), r.ref<GameAgent>()),
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<Trigger>(
      'game.Trigger',
      writeNew: (w, o) => w.ref(o.agent),
      make: (r) => Trigger(_session(r), r.ref<GameAgent>()),
      write: (w, o) => w.list(o.inside, w.ref),
      read: (r, o) => r.listInto(o.inside, r.ref<GameAgent>),
    )
    ..codec<AgentText>(
      'game.AgentText',
      writeNew: (w, o) => w.ref(o.agent),
      make: (r) => AgentText.snapNew(_session(r), r.ref<GameAgent>()),
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<TextureOverrides>(
      'game.TextureOverrides',
      writeNew: (w, o) {},
      make: (r) => TextureOverrides(),
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<Footsteps2>(
      'game.Footsteps',
      writeNew: (w, o) => w.ref(o.agent),
      make: (r) => Footsteps2(_session(r), r.ref<GameAgent>()),
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<InputEvent>(
      'game.InputEvent',
      writeNew: (w, o) {
        w
          ..int_(o.code)
          ..int_(o.type)
          ..f64(o.x)
          ..f64(o.y)
          ..int_(o.controller)
          ..ref(o.agent)
          ..value(o.targets);
      },
      make: (r) => InputEvent(
        r.int_(),
        r.int_(),
        x: r.f64(),
        y: r.f64(),
        controller: r.int_(),
        agent: r.ref<GameAgent?>(),
        targets: r.value() as Set<String>?,
      ),
    )
    ..codec<PadState>(
      'game.PadState',
      writeNew: (w, o) => w.ints(o.toJson()),
      make: (r) => PadState.fromJson(r.ints()),
    )
    ..codec<NamedEventLog>(
      'game.NamedEventLog',
      writeNew: (w, o) {
        w
          ..str(o.name)
          ..ref(o.store)
          ..iter(o.tags, w.int_);
      },
      make: (r) =>
          NamedEventLog(r.str(), r.ref<EventStore>(), r.ints().toSet()),
    )
    ..codec<EventStore>(
      'game.EventStore',
      writeNew: (w, o) => w.str(o.name),
      make: (r) => EventStore(r.str()),
      write: (w, o) {
        w
          ..int_(o.pageSize)
          ..int_(o.lastEventId)
          ..list(o.events, w.ref);
      },
      read: (r, o) {
        o
          ..pageSize = r.int_()
          ..lastEventId = r.int_();
        r.listInto(o.events, r.ref<LoggedEvent>);
      },
    )
    ..codec<LoggedEvent>(
      'game.LoggedEvent',
      writeNew: (w, o) {
        // An event read from a store file: its origin and index (the
        // reader's session reads the same files).
        final origin = eventOrigin(o);
        w.boolean(origin != null);
        if (origin != null) {
          w
            ..str(origin.$1)
            ..uint(origin.$2);
          return;
        }
        w.int_(o.id);
        w.list(o.data, (d) {
          w.int_(d.$1);
          w.list(d.$2, (v) {
            w.uint(v.kind);
            v.kind == 2 ? w.f64(v.value as double) : w.int_(v.value as int);
          });
        });
      },
      make: (r) => r.boolean()
          ? (r.env[GameSession]! as GameSession).events.snapEventAt(
              r.str(),
              r.uint(),
            )
          : LoggedEvent(
              r.int_(),
              r.list(
                () => (
                  r.int_(),
                  r.list(() {
                    final kind = r.uint();
                    return switch (kind) {
                      0 => LoggedValue.symbol(r.int_()),
                      1 => LoggedValue.integer(r.int_()),
                      _ => LoggedValue.number(r.f64()),
                    };
                  }),
                ),
              ),
            ),
    )
    ..codec<SaveGame>(
      'game.SaveGame',
      // A save as the store loaded it: the reader's own copy.
      writeNew: (w, o) => w.strOrNull(o.snapFromStore),
      make: (r) {
        final store = r.strOrNull();
        if (store == null) return SaveGame();
        final saves = r.env[_storeSaves]! as Map<String, SaveGame>;
        return saves[store] ?? (throw SnapError('no store save $store'));
      },
      write: (w, o) {
        if (o.snapFromStore != null) return;
        w
          ..str(o.script)
          ..list(o.locations, w.ref)
          ..map(o.runtimeSets, w.str, w.str)
          ..strs(o.resourceSets);
      },
      read: (r, o) {
        if (o.snapFromStore != null) return;
        o.script = r.str();
        r.listInto(o.locations, r.ref<SavedLocation>);
        r.mapInto(o.runtimeSets, r.str, r.str);
        r.listInto(o.resourceSets, r.str);
      },
    )
    ..codec<SavedLocation>(
      'game.SavedLocation',
      writeNew: (w, o) {
        w
          ..str(o.name)
          ..doubles(o.position)
          ..doubles(o.rotation)
          ..strOrNull(o.parent)
          ..strOrNull(o.node);
      },
      make: (r) => SavedLocation(
        r.str(),
        r.doubles(),
        r.doubles(),
        parent: r.strOrNull(),
        node: r.strOrNull(),
      ),
    )
    ..codec<PhysicsMover>(
      'game.PhysicsMover',
      writeNew: (w, o) => w.ref(o.agent),
      make: (r) => PhysicsMover.snapNew(r.ref<GameAgent>()),
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<ExchangeController>(
      'game.ExchangeController',
      writeNew: (w, o) => w.ref(o.controller),
      make: (r) => ExchangeController(r.ref<Controller>()),
    )
    ..codec<Vec>(
      'game.Vec',
      writeNew: (w, o) {
        w
          ..f64(o.x)
          ..f64(o.y)
          ..f64(o.z);
      },
      make: (r) => Vec(r.f64(), r.f64(), r.f64()),
    )
    ..codec<Quat>(
      'game.Quat',
      writeNew: (w, o) {
        w
          ..f64(o.x)
          ..f64(o.y)
          ..f64(o.z)
          ..f64(o.w);
      },
      make: (r) => Quat(r.f64(), r.f64(), r.f64(), r.f64()),
    )
    // --- closures -------------------------------------------------------
    ..fn(
      'game.agentKey',
      (a) => (a[0]! as GameSession).snapAgentKey(
        a[1]! as GameAgent,
        a[2]! as int,
        a[3]! as int,
      ),
    )
    ..fn('game.footsteps', (a) {
      final f = a[0]! as Footsteps2;
      return snapFn(f.update, 'game.footsteps', [f]);
    })
    ..fn('game.navCamKey', (a) => NavCam.snapKey(a[0]! as NavCam, a[1]! as int))
    ..fn('game.textKey', (a) => AgentText.snapKey(a[0]! as AgentText))
    ..fn(
      'game.styleKey',
      (a) =>
          AgentStyle.snapKey(a[0]! as AgentStyle, a[1]! as int, a[2]! as int),
    )
    ..fn(
      'game.styleRemove',
      (a) => AgentStyle.snapRemove(a[0]! as AgentStyle, a[1]! as Controller),
    )
    ..fn(
      'game.styleFadeDone',
      (a) => AgentStyle.snapFadeDone(a[0]! as ChoreHandle, a[1]!),
    )
    ..fn(
      'game.subtitleDied',
      (a) => (a[0]! as SubtitleManager).snapDied(a[1]! as Subtitle),
    )
    ..fn(
      'game.physicsPeriodic',
      (a) => PhysicsMover.snapPeriodic(
        a[0]! as PhysicsMover,
        a[1]! as GameSession,
      ),
    )
    ..fn('game.ctrlWaitRelease', (a) => (a[0]! as ControllerWait).releaseFn)
    ..fn('game.ctrlWaitDetach', (a) => (a[0]! as ControllerWait).detachFn)
    ..fn('game.dlgWaitDetach', (a) => (a[0]! as DlgWait).detachFn)
    ..fn('game.dlgWaitFinished', (a) => (a[0]! as DlgWait).finishedFn)
    ..fn('objects.containerIter', (a) {
      final it = a[0]! as ContainerIterator;
      return snapFn<LuaCFunction>(it.step, 'objects.containerIter', [it]);
    });
}

/// The session's slice class (a private subclass of [SliceIndex]).
final Type _sessionSliceType = sessionSliceType();
