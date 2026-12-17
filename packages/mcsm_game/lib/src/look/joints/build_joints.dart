import 'dart:async';
import 'dart:io' show Platform;

import 'package:mcsm_runtime/mcsm_runtime.dart' show SkeletonData;
import 'package:prismarine_ecs/prismarine_ecs.dart';
import 'package:prismarine_jobs/prismarine_jobs.dart' show raiseThreadQos;

import '../../ecs/sim.g.dart';
import '../../ecs/sim_store_reader.dart';
import 'joint_binds.dart';
import 'joint_kernel.dart';
import 'joint_worlds.dart';

/// The worker isolates of the build's joint system, from
/// `MCSM_JOINT_WORKERS`. 0 by default, which poses on the build isolate.
final jointWorkers =
    int.tryParse(Platform.environment['MCSM_JOINT_WORKERS'] ?? '') ?? 0;

/// The build's posing over the sim's store as a reader holds it. Once per
/// bound slot [update] runs [JointWorlds] over the entities whose pose
/// changed, on a pool of [workers] isolates once one is ready. An entity has
/// rows once the frame source asks for them with [rowsOf], which binds it to
/// its skeleton and poses it on this isolate.
final class BuildJoints {
  // alloc-cold: once per frame source
  BuildJoints(this.binds, {this.workers = 0});

  final JointBinds binds;
  final int workers;
  final _k = JointKernel();

  int _capacity = 256, _records = 256 * 80, _used = 0;
  late AssetTable _table = JointRowViews.create(_capacity, _records);

  /// The rows, made again when full.
  late JointRowViews rows = JointRowViews(_table);

  /// Moves with each rows table made.
  int rowsGeneration = 0;

  /// The skeleton that each entity was bound over, null for none.
  final _skeletons = <SkeletonData?>[];

  SimStoreReader? _store;
  int _attaches = -1;
  SimTables? _t;
  Query? _changed;
  JointWorlds? _local;
  Schedule? _serial;
  WorkerPool? _pool;
  Schedule? _pooled;
  int _bindsGen = 0, _restarts = 0;

  /// The reader's frame of the last run and the frame that its binds were
  /// checked up to.
  int _ran = -1, _checked = 0;

  /// The start of a pool that is not ready yet, null without one.
  Future<void>? starting;

  /// Runs so far on a pool and on this isolate.
  int pooledRuns = 0, serialRuns = 0;

  final _retired = <AssetTable>[];

  /// The counts as a log line.
  String get census =>
      'joint rows: $workers workers, $pooledRuns runs on them, $serialRuns '
      'on the build isolate, $rowsGeneration remade row tables, '
      '${binds.generation} bind tables';

  /// Runs the joint system once per slot that [store]'s reader binds.
  void update(SimStoreReader store) {
    final r = store.reader;
    if (r == null || r.slot < 0) return;
    if (!identical(store, _store) || store.attaches != _attaches) {
      _attach(store);
    }
    if (r.frame == _ran) return;
    _ran = r.frame;
    _rebind(r.frame);
    if (binds.generation != _bindsGen) _newBinds();
    final pooled = _pooled;
    if (pooled != null) {
      pooled.run();
      pooledRuns++;
    } else {
      _serial!.run();
      serialRuns++;
    }
  }

  /// Returns true when entity [id]'s runs hold its pose of the bound slot
  /// over [skeleton], with its skin rows when [skin]. Binds and poses it on
  /// this isolate first where they do not. Returns false for an entity
  /// whose pose is not over a skeleton of the store.
  bool rowsOf(int id, SkeletonData skeleton, bool skin) {
    final t = _t;
    if (t == null) return false;
    final skel = t.pose.skeleton(id);
    if (skel < 0) return false;
    if (id >= rows.capacity) _remake(id + 1, _records);
    var v = rows;
    if (id < _skeletons.length &&
        identical(_skeletons[id], skeleton) &&
        v.bind[id] >= 0 &&
        v.skeleton[id] == skel) {
      if (!skin || v.skin[id] != 0) return true;
      v.skin[id] = 1;
      _poseHere(id);
      return true;
    }
    if (!_bind(id, skeleton, skel)) return false;
    v = rows;
    if (skin) v.skin[id] = 1;
    _poseHere(id);
    return true;
  }

  /// Gives [id] the bind of [sk] under the store's skeleton [skel] and runs
  /// for its joints. Returns false when the store has no joint names for
  /// [skel].
  bool _bind(int id, SkeletonData sk, int skel) {
    final keys = _store!.skeletons.keysOf(skel);
    if (keys == null) return false;
    final b = binds.rowOf(sk, keys, keys);
    final n = sk.joints.length;
    if (rows.table.lengths(3)[id] < n) {
      if (_used + n > _records) {
        var records = _records * 2;
        while (n > records) {
          records *= 2;
        }
        _remake(_capacity, records);
      }
      rows.table
        ..place(3, id, n)
        ..place(4, id, n);
      _used += n;
    }
    final v = rows;
    v
      ..bind[id] = b
      ..skeleton[id] = skel;
    _grow(id);
    _skeletons[id] = sk;
    return true;
  }

  // alloc: a higher entity than any before
  void _grow(int id) {
    while (_skeletons.length <= id) {
      _skeletons.add(null);
    }
  }

  /// Poses [id] on this isolate.
  void _poseHere(int id) {
    final p = _t!.pose, v = rows;
    _k.pose(
      binds.views,
      v.bind[id],
      p.jointsData,
      p.jointsOffset(id),
      p.jointsLength(id),
      v.joints,
      v.jointsAt[id],
      v.skin[id] != 0 ? v.rows : null,
      v.rowsAt[id],
    );
  }

  /// Binds again each bound entity whose pose changed to another skeleton
  /// since frame [_checked], and unbinds one whose pose is no longer over
  /// one.
  void _rebind(int frame) {
    final q = _changed!, p = _t!.pose;
    for (var id = q.first(since: _checked); id >= 0; id = q.next()) {
      if (id >= _skeletons.length) continue;
      final sk = _skeletons[id];
      if (sk == null) continue;
      final v = rows, skel = p.skeleton(id);
      if (v.bind[id] >= 0 && v.skeleton[id] == skel) continue;
      if (skel < 0 || !_bind(id, sk, skel)) {
        rows.bind[id] = -1;
        _skeletons[id] = null;
      }
    }
    _checked = frame;
  }

  // alloc-cold: a store attached
  void _attach(SimStoreReader store) {
    _store = store;
    _attaches = store.attaches;
    final r = store.reader!;
    final t = _t = SimTables(r);
    _changed = Query(r, all: [t.pose], changed: t.pose);
    _unbindAll();
    _local = JointWorlds(t, binds.views, rows);
    _serial = Schedule(r, [_local!]);
    _bindsGen = binds.generation;
    _ran = -1;
    _checked = 0;
    _restart();
  }

  void _unbindAll() {
    rows.bind.fillRange(0, rows.capacity, -1);
    _skeletons.fillRange(0, _skeletons.length, null);
  }

  // alloc-cold: a rows table too small
  void _remake(int capacity, int records) {
    while (_capacity < capacity) {
      _capacity *= 2;
    }
    _records = records;
    _retired.add(_table);
    _table = JointRowViews.create(_capacity, _records);
    rows = JointRowViews(_table);
    _used = 0;
    rowsGeneration++;
    _skeletons.fillRange(0, _skeletons.length, null);
    _local?.rows = rows;
    _restart();
  }

  // alloc-cold: a binds table made again
  void _newBinds() {
    _bindsGen = binds.generation;
    _local?.binds = binds.views;
    _restart();
  }

  // alloc-cold: a pool's start
  void _restart() {
    final old = _pool;
    _pool = null;
    _pooled = null;
    final retired = [...binds.takeRetired(), ..._retired];
    _retired.clear();
    final store = _store;
    final r = store?.reader;
    final n = workers;
    final turn = ++_restarts;
    final context = (binds.describe(), rows.table.describe());
    final done = () async {
      await old?.close();
      for (final t in retired) {
        t.close();
      }
      if (n <= 0 || r == null) return;
      final pool = await WorkerPool.spawn(
        r,
        workers: n,
        setup: jointSystems,
        context: context,
        onThread: raiseThreadQos,
      );
      if (turn != _restarts || !identical(r, _store?.reader)) {
        await pool.close();
        return;
      }
      _pool = pool;
      final local = pool.systems.first as JointWorlds;
      local
        ..binds = binds.views
        ..rows = rows;
      _pooled = Schedule(r, pool.systems, pool: pool);
    }();
    final s = starting = done.whenComplete(() {
      if (identical(starting, done)) starting = null;
    });
    unawaited(s);
  }

  /// Closes the pool and frees the tables.
  Future<void> close() async {
    final pool = _pool;
    _pool = null;
    _pooled = null;
    _restarts++;
    await pool?.close();
    for (final t in _retired) {
      t.close();
    }
    _retired.clear();
    _table.close();
    binds.close();
  }
}
