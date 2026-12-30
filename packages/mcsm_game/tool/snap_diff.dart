// The snapshot differ (JIT only, dart:mirrors): walks two object graphs in
// step — every instance field, private ones too, every container element —
// and reports where they differ: values, types, and identity (an object of
// one graph standing for two of the other). A restored session compared
// with the session its snapshot was written from shows every piece of state
// the snapshot missed.
import 'dart:async';
import 'dart:collection';
import 'dart:mirrors';
import 'dart:typed_data';

import 'package:mcsm_game/src/api/bundle_entries.dart' show BundleEntries;
import 'package:mcsm_runtime/mcsm_runtime.dart' show PropSet, PropSetSnap;
import 'package:prismarine_snap/prismarine_snap.dart';

/// Fields left out of the comparison: `Class.field` (the declaring class),
/// or `Class.*` for a whole class. [byValue] lists the classes and the
/// `Class.field` values that are compared without identity, with their
/// elements. [unordered] lists the `Class.field` sets that are compared
/// without their order. [views] gives an object a value that is compared
/// besides its fields, such as what it holds outside the Dart heap.
class DiffRules {
  DiffRules(
    Iterable<String> ignore, {
    Iterable<String> byValue = const [],
    Iterable<String> unordered = const [],
    this.views = const [],
  }) : _ignore = ignore.toSet(),
       _byValue = byValue.toSet(),
       _unordered = unordered.toSet();
  final Set<String> _ignore, _byValue, _unordered;
  final List<(String, Object? Function(Object) view)> views;

  bool skips(String cls, String field) =>
      _ignore.contains('$cls.$field') || _ignore.contains('$cls.*');

  bool _valueField(String cls, String field) =>
      _byValue.contains('$cls.$field');

  bool _valueClass(Object x) => _byValue.contains('${x.runtimeType}');

  bool _unorderedField(String cls, String field) =>
      _unordered.contains('$cls.$field');
}

/// The rules of a snapshot's check, from [snapDiffIgnore], [snapDiffByValue]
/// and [snapDiffUnordered].
final snapDiffRules = DiffRules(
  snapDiffIgnore,
  byValue: snapDiffByValue,
  unordered: snapDiffUnordered,
  views: snapDiffViews,
);

class _Pair {
  _Pair(this.a, this.b, this.path, this.value);
  final Object a, b;
  final String path;
  final bool value;
}

/// The differences between [a] and [b], at most [max].
List<String> deepDiff(
  Object a,
  Object b, {
  DiffRules? rules,
  int max = 60,
  int? limitObjects,
}) {
  final out = <String>[];
  final firstPath = HashMap<Object, String>.identity();
  final map = HashMap<Object, Object>.identity();
  final back = HashMap<Object, Object>.identity();
  final queue = Queue<_Pair>();
  final skip = rules ?? DiffRules(const []);
  var visited = 0;

  void report(String m) {
    if (out.length < max) out.add(m);
  }

  bool prim(Object? x) =>
      x == null || x is num || x is bool || x is String || x is Type;

  void pair(Object? x, Object? y, String path, {bool value = false}) {
    if (out.length >= max) return;
    if (prim(x) || prim(y)) {
      if (x is double && y is double) {
        final bx = ByteData(8)..setFloat64(0, x);
        final by = ByteData(8)..setFloat64(0, y);
        if (bx.getInt64(0) != by.getInt64(0)) report('$path: $x vs $y');
        return;
      }
      if (x != y || x.runtimeType != y.runtimeType) {
        report('$path: ${_show(x)} vs ${_show(y)}');
      }
      return;
    }
    // Records have no identity (equal ones may or may not be one object).
    if (x is Record) {
      if (x.runtimeType != y.runtimeType) {
        report('$path: type ${x.runtimeType} vs ${y.runtimeType}');
        return;
      }
      queue.add(_Pair(x, y!, path, value));
      return;
    }
    if (x == null || y == null) return;
    if (value || skip._valueClass(x)) {
      if (x.runtimeType != y.runtimeType) {
        report('$path: type ${x.runtimeType} vs ${y.runtimeType}');
        return;
      }
      queue.add(_Pair(x, y, path, true));
      return;
    }
    final m = map[x];
    if (m != null) {
      if (!identical(m, y)) {
        report(
          '$path: identity (one object here, two there; first at '
          '${firstPath[x]})',
        );
      }
      return;
    }
    if (back.containsKey(y)) {
      report('$path: identity (two objects here, one there)');
      return;
    }
    map[x] = y;
    back[y] = x;
    if (x is Map || x is List) firstPath[x] = path;
    // A const map reads back as an unmodifiable map (no const can be made
    // at run time): the same for the game.
    final constRead =
        x is Map &&
        y is UnmodifiableMapView &&
        '${x.runtimeType}'.startsWith('_ConstMap');
    // A bundle's entries that a save wrapped read back as a plain map, which
    // the next save wraps again.
    final entriesRead =
        (x is BundleEntries) != (y is BundleEntries) && x is Map && y is Map;
    if (x.runtimeType != y.runtimeType && !constRead && !entriesRead) {
      report('$path: type ${x.runtimeType} vs ${y.runtimeType}');
      return;
    }
    queue.add(_Pair(x, y, path, false));
  }

  final weak = <(SnapWeakMap, SnapWeakMap, String)>[];
  pair(a, b, r'$');
  void drain() {
    while (queue.isNotEmpty && out.length < max) {
      final p = queue.removeFirst();
      visited++;
      if (limitObjects != null && visited > limitObjects) {
        report('(stopped after $limitObjects objects)');
        break;
      }
      final x = p.a, y = p.b, path = p.path, value = p.value;
      switch (x) {
        case final TypedData t:
          final u = t.buffer.asUint8List(t.offsetInBytes, t.lengthInBytes);
          final t2 = y as TypedData;
          final v = t2.buffer.asUint8List(t2.offsetInBytes, t2.lengthInBytes);
          if (u.length != v.length) {
            report('$path: ${u.length} bytes vs ${v.length}');
          } else {
            for (var i = 0; i < u.length; i++) {
              if (u[i] != v[i]) {
                report('$path: byte $i differs');
                break;
              }
            }
          }
        case final List l:
          final l2 = y as List;
          if (l.length != l2.length) {
            report('$path: length ${l.length} vs ${l2.length}');
          }
          final n = l.length < l2.length ? l.length : l2.length;
          for (var i = 0; i < n; i++) {
            pair(l[i], l2[i], '$path[$i]', value: value);
          }
        case final Map mm:
          final m2 = y as Map;
          if (mm.length != m2.length) {
            report('$path: ${mm.length} entries vs ${m2.length}');
          }
          final k1 = mm.keys.toList(), k2 = m2.keys.toList();
          final n = k1.length < k2.length ? k1.length : k2.length;
          for (var i = 0; i < n; i++) {
            final ks = _keyName(k1[i]);
            pair(k1[i], k2[i], '$path.key<$ks>', value: value);
            pair(mm[k1[i]], m2[k2[i]], '$path{$ks}', value: value);
          }
        case final Set s:
          final s1 = s.toList(), s2 = (y as Set).toList();
          if (s1.length != s2.length) {
            report('$path: ${s1.length} elements vs ${s2.length}');
          }
          final n = s1.length < s2.length ? s1.length : s2.length;
          for (var i = 0; i < n; i++) {
            pair(s1[i], s2[i], '$path<$i>', value: value);
          }
        case Expando _:
          break;
        case final Function f:
          final g = y as Function;
          final fx = _fnName(f), fy = _fnName(g);
          if (fx != fy) report('$path: closure $fx vs $fy');
          final rx = snapFnRecipe(f), ry = snapFnRecipe(g);
          if ((rx == null) != (ry == null)) {
            report('$path: recipe ${rx?.$1} vs ${ry?.$1}');
          } else if (rx != null && ry != null) {
            if (rx.$1 != ry.$1) report('$path: recipe ${rx.$1} vs ${ry.$1}');
            pair(rx.$2, ry.$2, '$path.recipe');
          }
        case Record _:
          final xs = _recordFields(x), ys = _recordFields(y);
          for (var i = 0; i < xs.length && i < ys.length; i++) {
            pair(xs[i], ys[i], '$path.\$${i + 1}', value: value);
          }
        case SnapWeakMap _:
          weak.add((x, y as SnapWeakMap, path));
        default:
          if (x is Stopwatch || x is Zone || x is Future) break;
          for (final (name, view) in skip.views) {
            final vx = view(x);
            if (vx != null) pair(vx, view(y), '$path.$name', value: value);
          }
          final im = reflect(x), im2 = reflect(y);
          ClassMirror? cm = im.type;
          while (cm != null && cm.reflectedType != Object) {
            final cls = MirrorSystem.getName(cm.simpleName);
            if (skip.skips(cls, '*')) break;
            for (final d in cm.declarations.values) {
              if (d is! VariableMirror || d.isStatic) continue;
              final name = MirrorSystem.getName(d.simpleName);
              if (skip.skips(cls, name)) continue;
              Object? vx, vy;
              String? ex, ey;
              try {
                vx = im.getField(d.simpleName).reflectee;
              } catch (e) {
                ex = '<${e.runtimeType}>';
              }
              try {
                vy = im2.getField(d.simpleName).reflectee;
              } catch (e) {
                ey = '<${e.runtimeType}>';
              }
              if (ex != null || ey != null) {
                if (ex != ey) {
                  report('$path.$name: ${ex ?? 'set'} vs ${ey ?? 'set'}');
                }
                continue;
              }
              if (skip._unorderedField(cls, name) &&
                  vx is Iterable &&
                  vy is Iterable) {
                final ux = [for (final e in vx) '$e']..sort();
                final uy = [for (final e in vy) '$e']..sort();
                if (ux.join('\n') != uy.join('\n')) {
                  report(
                    '$path.$name: ${ux.length} elements vs ${uy.length}, '
                    'in any order',
                  );
                }
                continue;
              }
              pair(
                vx,
                vy,
                '$path.$name',
                value: value || skip._valueField(cls, name),
              );
            }
            cm = cm.superclass;
          }
      }
    }
  }

  drain();
  // The weak tables: the live entries whose keys the walk reached (an
  // entry of an unreachable key is garbage the GC hasn't taken yet).
  for (final (x, y, path) in weak) {
    final ex = [
      for (final e in x.entries)
        if (map.containsKey(e.$1)) e,
    ];
    final ey = {for (final e in y.entries) e.$1: e.$2};
    for (final (k, v) in ex) {
      final k2 = map[k]!;
      if (!ey.containsKey(k2)) {
        report(
          '$path: entry of ${k.runtimeType} missing (key first at '
          '${firstPath[k]})',
        );
        continue;
      }
      pair(v, ey[k2], '$path[${k.runtimeType}]');
    }
    drain();
  }
  return out;
}

/// The static and top-level variables of the libraries whose URIs start
/// with one of [prefixes], as `library.name` → value (a diff of two runs'
/// statics).
Map<String, Object?> staticsOf(List<String> prefixes) {
  final out = <String, Object?>{};
  for (final lib in currentMirrorSystem().libraries.values) {
    final uri = '${lib.uri}';
    if (!prefixes.any(uri.startsWith)) continue;
    void take(String owner, ObjectMirror m, DeclarationMirror d) {
      if (d is! VariableMirror || !d.isStatic || d.isConst) return;
      try {
        out['$uri:$owner${MirrorSystem.getName(d.simpleName)}'] = m
            .getField(d.simpleName)
            .reflectee;
      } catch (_) {}
    }

    for (final d in lib.declarations.values) {
      if (d is VariableMirror) take('', lib, d);
      if (d is ClassMirror) {
        for (final f in d.declarations.values) {
          take('${MirrorSystem.getName(d.simpleName)}.', d, f);
        }
      }
    }
  }
  return out;
}

String _fnName(Function f) {
  final m = reflect(f);
  if (m is ClosureMirror) {
    final fm = m.function;
    final loc = fm.location;
    return '${MirrorSystem.getName(fm.qualifiedName)}'
        '${loc == null ? '' : '@${loc.sourceUri.pathSegments.last}:${loc.line}'}';
  }
  return '$f';
}

List<Object?> _recordFields(Object r) {
  // Positional fields of a record, through its string form's shape: read
  // them with mirrors (records answer getField by `$1`, `$2`, ...).
  final im = reflect(r);
  final out = <Object?>[];
  for (var i = 1; i < 16; i++) {
    try {
      out.add(im.getField(Symbol('\$$i')).reflectee);
    } catch (_) {
      break;
    }
  }
  for (final n in ['live', 'sceneAgent', 'value', 'camera', 'x', 'y']) {
    try {
      out.add(im.getField(Symbol(n)).reflectee);
    } catch (_) {}
  }
  return out;
}

String _keyName(Object? k) {
  final s = k is String ? k : '$k';
  return s.length > 40 ? '${s.substring(0, 40)}…' : s;
}

String _show(Object? v) {
  final s = v is String ? '"$v"' : '$v';
  return s.length > 80 ? '${s.substring(0, 80)}…' : s;
}

const snapDiffIgnore = [
  // Wiring a fresh session makes (closures, hooks) and replication toward a
  // replica, which starts fresh.
  'GameSession.onCursorSet', 'GameSession.onGameSaved',
  'GameSession.onPost', 'GameSession.onTick',
  'GameSession.onHostChange', 'GameSession.onFrameTime',
  'GameSession.onPhase', 'GameSession.onPoseRelease',
  'GameSession.onJobStats', 'GameSession.log', 'GameSession.time',
  'GameSession.onNewLua', 'GameSession.keyCallbackRunner',
  'GameSession._creationRank_',
  // Caches of the slice's files and memos (recomputed the same).
  'GameSession._wboxFiles', 'GameSession._fonts', 'GameSession._textureSizes',
  'GameSession._choreLayers', 'GameSession._choreCameraMemo',
  'GameSession._lookedAt', 'GameSession.agentMap', 'GameSession.preloader',
  'GameSession.apiBound',
  // The loads ahead of coming scenes: when they run, not game state.
  'GameSession.upcoming', 'GameSession.scheduler', 'GameSession.scriptNames',
  'GameSession.aheadOpensAt', 'GameSession._aheadLater',
  'GameSession._aheadOpened', 'GameSession._readAhead',
  'GameSession._opening',
  'SliceIndex.*', 'DialogLibrary.*', 'SliceLuaHost.*', 'UserStore.*',
  'PropSet._visit', 'PropSet._keysMemo', 'PropSet._keysAt',
  'PropSet._keysVisit', 'PropSet._queued', 'PropSet._sent', 'PropSet._all',
  'PropSet._struct', 'PropSet._dirtyList', 'PropSet._dirtyN',
  // A count of changes that a save compares within one session.
  'PropSet.edits',
  // The own keys' records are compared by [snapDiffViews]. Their places in
  // the store differ and a restored set has no removed records.
  'PropSet._rows', 'PropSet._e', 'PropSet._rec', 'PropSet._inf',
  'PropSet._wrd', 'PropSet._idx', 'PropSet._mask', 'PropSet._gen',
  'PropSet._used', 'PropSet._cap', 'PropSet._fnd', 'PropSet._own',
  'PropSet._fx', 'PropSet._fmask', 'PropertyStore._rows',
  'PropertyStore._load',
  'PropertyStore._tracking', 'PropertyStore._dirty', 'PropertyStore._byId',
  'PropertyStore._out', 'PropertyStore._in',
  'PropertyStore._keyMarks', 'PropertyStore._cbKeys',
  'PropertyStore._cbRecords', 'PropertyStore._cbFns',
  'PropertyStore._gatherDirty', 'PropertyStore._gather_',
  'PropertyStore.onReplicated', 'Footsteps2._nodesValue',
  'ChoreEngine._slots', 'ChoreEngine._valueSlots', 'ChoreEngine._currentGen',
  '_AgentSlot.keptA', '_AgentSlot.keptB', '_AgentSlot.current',
  '_AgentSlot.currentAt', '_AgentSlot.epoch', '_AgentSlot.reads',
  '_AgentSlot.skeleton', '_AgentSlot.meshJoints', '_AgentSlot.skeletonMade',
  '_AgentSlot.meshJointsMade', 'AgentState._ownProps',
  'AgentState._ownTransient',
  'AgentState._ownMover', 'AgentState._ownMoverAdditive',
  'AgentState._ownRelative', 'AgentState._ownTransientMover',
  'AgentState._ownTransientAdditive',
  'Runtime._xByExact', 'Runtime._xEpoch', 'Runtime._orderKeys',
  'Runtime._orderRanks', 'Runtime._orderPerm', 'Runtime._applyKeys',
  'Runtime._applyValues', 'Runtime._applyRanks', 'Runtime.chorePlayed',
  'Runtime.onTouch', 'Runtime.liveVersion', 'Runtime._nodes',
  'Runtime.scheduler', 'Runtime._rOf', 'Runtime._sOf',
  'AgentWorld._sentAnchors', 'AgentWorld._byLower', 'AgentWorld._byExact',
  'AgentWorld._sentPoseCount', 'AgentWorld._sentAbsoluteCount',
  'AgentWorld._sentLocationCount', 'AgentWorld._sentSerial',
  '_WorldAgent.sentPose', '_WorldAgent.sentAbsolute',
  '_WorldAgent.sentLocation', '_WorldAgent.locationSent',
  '_WorldAgent.sentPoseAt', '_WorldAgent.sentAbsoluteAt',
  '_WorldAgent.sentLocationAt',
  'AgentWorld._anchorStamp', 'AgentWorld._anchorGen',
  'AgentWorld._anchorScratch', 'AgentWorld._parents', 'AgentWorld._posers',
  'AgentWorld._worldPosers', 'AgentWorld._localQ', 'AgentWorld._localT',
  'AgentWorld._jointScratch', 'AgentWorld._locationVersion',
  'GameAgent._posView', 'GameAgent._rotView', 'GameAgent._pos',
  'GameAgent._rot', 'GameAgent._anchor',
  'GameAgent._world', 'GameAgent._worldAt', 'GameAgent._worldValued',
  'GameAgent._node', 'GameAgent._nodeAt',
  'GameAgent._nodeFrame', 'WalkAnimator._world',
  'AgentWorld._sceneLocations',
  'AgentWorld.agentExists', 'AgentWorld.timeScaleOf', 'AgentWorld.nodes',
  'ChoreEngine._hosts',
  'ChoreEngine._heldPool', 'DrawnAgents._other', 'DrawnAgents._lower',
  'ChoreEngine._heldLists', 'LookAtAxes.remapOf', 'LookAtAxes.remapped',
  'LookAtAxes.solvedFrame', 'LookAtAxes.solved',
  'ChoreEngine._groupMasks',
  'ChoreEngine._clips',
  'ChoreEngine._propClips', 'ChoreEngine._transientKeysOf',
  'ChoreEngine._arena', 'ChoreEngine._mixPool',
  'ChoreEngine._posesOrNull', 'ChoreEngine._poseOps', 'ChoreEngine._pending',
  'ChoreEngine._earlyNames', 'ChoreEngine._forgotten',
  'ChoreEngine._readCurrents', 'PoseEntity.id', 'PoseEntity.store',
  'PoseSlots.row', '_Current.pending', '_Current._snapLocal',
  '_Current._snapAbsolute', '_Current._snapWorld', '_Current._snapSlots',
  'ChoreEngine._layers',
  'ChoreEngine._layersUsed',
  'ChoreEngine._evals',
  'ChoreEngine._perAgent',
  'ChoreEngine._valuesMap',
  'ChoreEngine._valueKeys',
  'ChoreEngine._valueNames',
  'ChoreEngine._valueStates',
  'ChoreEngine._valuesGen',
  'ChoreEngine._posesMap',
  'ChoreEngine._posesGen',
  'SessionDisplay._screen',
  'SessionDisplay._screenFor',
  'SessionDisplay._screenAspect',
  'SessionDisplay._screenForce',
  'ChoreEngine._clipsScratch',
  'AgentState._made',
  'ChoreEngine._events',
  'ChoreEngine._attachments',
  'ChoreEngine.lookAtInput', 'ChoreEngine.locationOf',
  'ChoreEngine.nodeLocalOf', 'ChoreEngine.ruleTest',
  'ChoreEngine.bottomScene', 'ChoreEngine.pathWorld', 'ChoreEngine._seen',
  'ChoreEngine._ended', 'ChoreEngine._indexOrders', 'ChoreEngine._poseWork',
  'ChoreInst._loader', 'ChoreInst._sceneAgent', 'ChoreInst._knownMissing',
  'ChoreInst._ruleTest',
  // The chore engine's lookups by agent and by clip resource, made again
  // when the slice's agent epoch or snapshot reads change, and its key
  // search hints, which give the same keys from any start.
  'ChoreEngine._keySkeletonList', 'ChoreEngine._keySkeletonEpoch',
  'ChoreEngine._keySkeletonReads', 'ChoreEngine._keySkeletonGen',
  // The value records of a frame and their entities, the clocks' bindings
  // and the sound clocks' walk order, and the poses pass's routing. The
  // engine makes them again from the playing chores at its first values and
  // poses passes after a restore, which binds the roots again in their
  // order.
  'ChoreEngine._valueOps', 'ChoreEngine._valuePending',
  'ChoreEngine._readProps', 'ChoreEngine._readTransient',
  '_AgentSlot.values', '_AgentSlot.valueId', '_AgentSlot.valueStore',
  'ChoreEngine._bindingOf', 'ChoreEngine._soundOrder',
  'ChoreEngine._soundQuery', 'ChoreEngine._soundTables',
  'ChoreEngine._soundKeys', 'ChoreEngine._soundScratch', 'ChoreEngine._sounds',
  'ChoreEngine._letGo', 'ChoreEngine._letGoOrder',
  'ChoreEngine._route', 'ChoreEngine.routeCheck',
  'ChoreEngine.routeMismatches', 'ChoreEngine.firstRouteMismatch',
  'ChoreEngine.routeKept', 'ChoreEngine.routeWalked',
  'ChoreEngine.routeByVersion', 'ChoreEngine.routeByDynamic',
  'ChoreEngine.routeByPatch', 'ChoreEngine.routeByBinding',
  'ChoreEngine.routeByTree', 'ChoreEngine.routeByEmpty',
  'ChoreAgentInst.lookups', 'ResourceBinding.posePlan',
  'ResourceBinding.mask', 'ResourceBinding.maskSkeleton',
  'ResourceBinding.maskMade',
  'ResourceBinding.clip', 'ResourceBinding.clipStem', 'ResourceBinding.clipAt',
  // The keys that a nested chore holds, from the chore's data alone.
  'ResourceBinding.nestedKeys',
  // The world's walks' frame values, tear-offs and the Movers' kept states,
  // and the runtime's callbacks of the world's scan and its last stamp,
  // which a restore makes again.
  '_WorldAgent.keptMover', 'AgentWorld._frameDt', 'AgentWorld._frameStates',
  'AgentWorld._anyLeft', 'AgentWorld._scanProps', 'AgentWorld._rescannedNow',
  'AgentWorld._moveState', 'AgentWorld._noteLeft', 'AgentWorld._scanState',
  'AgentWorld._keepRescanned', 'Runtime._lastStamp', 'Runtime._propertyRead',
  'Runtime._scanStampFn', 'Runtime._locationWrittenFn',
  // A manifest entry's JSON is the slice's data, decoded lazily: a copied
  // scene's entries share sub-lists with the original's depending on which
  // was decoded first. Values the game holds from it are named by origin.
  'SliceAgent._json',
  'ProblemSet.onAdd', 'EventLog._listeners', 'EventLog.forward',
  'IdleManager._play', 'CameraDirector._rt', 'PropertyView._onChange',
  'PropertyView._driven', 'TextureOverrides._version',
  'PropertyView._changes', 'ChoreHandle._scheduler', 'ChoreHandle._done',
  'GameAgent.selectableSet', 'GameAgent.selectableVersion',
  'GameAgent.godKind', 'GameAgent.godAt', 'GameSession._godGen',
  'GameAgent.anchorKey',
  '_Emitter.keyName', '_Emitter.keyPlay', '_Emitter.keyLooping',
  '_Emitter.keyVolume', '_Emitter.keysSet', '_Emitter.keysEntry',
  '_Emitter.keysVersion', '_Emitter.keysEpoch', '_Emitter.keysReads',
  '_Emitter.reg', '_Emitter.live', '_Emitter.liveSerial',
  '_Emitter.liveScene', '_Emitter.liveAt', '_Emitter.liveReads',
  '_Channel.paramsSkip', '_Channel.paramsExact', '_Channel.paramNames',
  'GameSession._godClocks', 'GameSession._godKey1', 'GameSession._godKey2',
  'GameAgent.selectableBoxKept', 'GameAgent.placedBox',
  'GameScene.choreCameraOf', 'GameScene.nodeOf', 'GameScene._init',
  'SceneManager.onLiveChanged', 'SceneManager.hooks', 'SceneManager._sceneKeys',
  // Lists by id beside the maps a snapshot holds, for lookups only.
  'SceneManager._byKey', 'SceneManager._byKeyStale', 'ByEntry._at',
  'ByEntry._stale',
  'LuaContext.api', 'LuaObjects.onBadValue', 'LuaObjects.copyObject',
  'LuaObjects.properties', 'LuaObjects.resourceLoads',
  'LuaObjects.embeddedSet', 'LuaObjects._langText',
  'ScriptManager.frameNumber', 'ScriptManager.flushCounter',
  'ScriptManager._log', 'LuaVm.host', 'LuaVm.compiler', 'LuaVm.profile',
  'DlgManager.onChoicesRegistered', 'DlgManager.onChoiceTaken',
  'DlgManager.onLogicRan', 'DlgManager.onScriptRan',
  'DlgManager.onNodeEventBegin', 'DlgManager.onNodeEventEnd',
  'DlgManager.random',
  'RuleEngine._warn', 'SubtitleManager._dialogInstance',
  'SubtitleManager.call', 'InputMappers._log', 'InputMappers._files',
  'EventLogger.onStored', 'StyleSystem._guides', 'StyleSystem._walkCopy',
  'DlgManager._copy',
  'LuaChunk.fromHost', 'LuaProto.constHash', 'GameSession.luaStates',
  'LuaContext.bootObjects', 'LuaObjects.containerMetaObjects',
  'LuaContext.generation',
  // Lazily decoded or sampled slice data (the same values).
  'Curve._times', 'Curve._values', 'Curve._tangents', 'Curve._sorted',
  'Curve._hint', 'ChoreData._agentNames', 'PropSet.snapOrigin',
  'PropSet.snapDirty', 'PropSet.snapChildrenBase',
  // The event log holds its tail (compared line by line on its own).
  'EventLog.lines', 'EventLog.base', 'EventLog.baseKept',
  // Chore data (its key values reach agent states and sets as they are;
  // they are never changed in place).
  'ChoreData.*', 'ResourceData.*', 'Control.*', 'AgentData.*',
  // The cut that ends the shown scene and the let-go clock time the loads
  // ahead and the release of clips, not what the game does.
  'SceneEndCut._cut', 'SceneEndCut.file', 'SceneEndCut._loadsOnEnd',
  'GameSession._loosenedAt',
  // Made at their first use after a restore from the slice and the
  // restored state: the material runtime's caches (its sets are the
  // store's), the language list, the engine's hooks into the session's
  // render step and S2's god mode functions.
  'GameSession._materialRuntime', 'Localization.languages',
  'ChoreEngine.mixesFirst', 'ChoreEngine.attachedParent',
  'ChoreEngine.onParentPosed', 'GameSession._godFn2', 'GameSession._godOff2',
  // The render step's view test: everything but the agents in view and
  // mixed is made again from those and the agents as they are.
  'DrawnAgents._source', 'DrawnAgents._skeletons',
  'DrawnAgents._skeletonsStale', 'DrawnAgents._otherSkeletons',
  'DrawnAgents._bounds', 'DrawnAgents._byName', 'DrawnAgents._unions',
  'DrawnAgents._unionOf',
  // The poses pass's scratch, and the engine's clip lookups by the slice's
  // closes.
  'ChoreEngine._depth', 'ChoreEngine._parents', 'ChoreEngine._posedEarly',
  'ChoreEngine._posedByLower', 'ChoreEngine._held', 'ChoreEngine._clipsAt',
  '_Current.heldPosed', '_Current.heldAbsolute', '_Current.heldStatePosed',
  '_Current.heldStateAbsolute',
  // Read only while a chore is built. A chore that moves no agent is marked
  // again after a restore while it plays (StyleSystem.markMoverless).
  'ChoreInst._nestedMasterCuts', 'ChoreInst._dropsMovers',
  'ChoreInst._staysPut',
  // A released set answers the same values. The flag only keeps it out of
  // its parents' child lists.
  'PropSet._released',
  // The UI model's changes toward its replica, which starts whole.
  'UiModel._replacedChanged', 'UiModel._dirty', 'UiModel._reset',
  'UiScreen._changed', 'UiScreen._removed', 'UiScreen._queued',
  'UiItem._keys', 'UiItem._whole', 'UiItem._queued', 'UiItem._name',
  // A trigger's update sets it before its tests read it.
  'Trigger._on',
  // The steps left in this tick. The next one starts with all of them.
  'LuaMeter.left',
];

/// The classes and fields whose values are never changed in place, which
/// are compared without identity.
const snapDiffByValue = [
  'Quat',
  'CorrPoint',
  'BlendGraphInst._w',
  'BlendGraphInst._prevW',
];

/// The sets that only answer membership. A snapshot writes them sorted.
const snapDiffUnordered = ['DrawnAgents.inView', 'DrawnAgents.mixed'];

/// A property set's own keys in their order with their values, and its
/// flags and versions, which are rows of the property store's own store.
final snapDiffViews = <(String, Object? Function(Object))>[
  (
    'ownKeys',
    (x) => x is PropSet ? {for (final k in x.ownKeys) k: x.own(k)} : null,
  ),
  ('row', (x) => x is PropSet ? x.rowState : null),
];
