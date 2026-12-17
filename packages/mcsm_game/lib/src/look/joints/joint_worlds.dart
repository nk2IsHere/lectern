import 'dart:typed_data';

import 'package:prismarine_ecs/prismarine_ecs.dart';

import '../../ecs/sim.g.dart';
import 'joint_binds.dart';
import 'joint_kernel.dart';

/// The fields of the rows' asset table.
const _fields = [
  FieldDef('bind', FieldType.i32),
  FieldDef('skeleton', FieldType.i32),
  FieldDef('skin', FieldType.u32),
  FieldDef('joints', FieldType.f32, count: 16, pool: true),
  FieldDef('rows', FieldType.f32, count: 12, pool: true),
];

/// The columns of the build's joint rows on one isolate, one row per entity
/// of the sim's store. Each row has the row of its bind or -1 for none, the
/// store's skeleton id that the bind was made for, 1 when it wants skin
/// rows, and its runs of joints, 16 floats a joint, and of skin rows, 12 a
/// joint.
final class JointRowViews {
  // alloc-cold: once per table and isolate
  JointRowViews(this.table)
    : bind = table.i32(0),
      skeleton = table.i32(1),
      skin = table.u32(2),
      joints = table.f32(3),
      jointsAt = table.offsets(3),
      rows = table.f32(4),
      rowsAt = table.offsets(4),
      rowsLength = table.lengths(4);

  final AssetTable table;
  final Int32List bind, skeleton;
  final Uint32List skin;
  final Float32List joints, rows;
  final Uint32List jointsAt, rowsAt, rowsLength;

  int get capacity => table.rows;

  // alloc-cold: a table made
  static AssetTable create(int rows, int joints) {
    final t = AssetTable.create(
      'joint rows',
      rows: rows,
      fields: _fields,
      pools: {'joints': joints, 'rows': joints},
    );
    t.i32(0).fillRange(0, rows, -1);
    return t;
  }
}

/// Poses each entity of the sim's store whose `Pose` changed since its last
/// run and that has a bind for its pose's skeleton, into its runs of the
/// joint rows. It reads only its own rows and writes nothing in the store.
final class JointWorlds extends ChunkSystem {
  // alloc-cold: once per store and isolate
  JointWorlds(this.t, this.binds, this.rows)
    : super(
        'joint worlds',
        Query(t.pose.store, all: [t.pose], changed: t.pose),
        parallelRows: 8,
      );

  final SimTables t;

  /// The tables, set again when they are made again.
  JointBindViews binds;
  JointRowViews rows;

  final _k = JointKernel();

  @override
  void runChunk(int chunk, int from, int to, int since) {
    final p = t.pose..view(chunk);
    final v = rows, b = binds;
    for (var r = from; r < to; r++) {
      if (p.versionAt(r) <= since) continue;
      final id = p.idAt(r);
      if (id >= v.capacity) continue;
      final bind = v.bind[id];
      if (bind < 0 || v.skeleton[id] != p.skeletonAt(r)) continue;
      _k.pose(
        b,
        bind,
        p.jointsData,
        p.jointsOffsetAt(r),
        p.jointsLengthAt(r),
        v.joints,
        v.jointsAt[id],
        v.skin[id] != 0 ? v.rows : null,
        v.rowsAt[id],
      );
    }
  }
}

/// The systems of a pool of joint workers over the sim store's reader.
/// [context] holds the descriptors of the binds and the rows.
List<ChunkSystem> jointSystems(FrameStore store, Object? context) {
  final (binds, rows) = context! as (AssetDescriptor, AssetDescriptor);
  return [
    JointWorlds(
      SimTables(store),
      JointBindViews(AssetTable.attach(binds)),
      JointRowViews(AssetTable.attach(rows)),
    ),
  ];
}
