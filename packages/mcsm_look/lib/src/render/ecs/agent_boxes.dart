import 'dart:async' show unawaited;
import 'dart:typed_data';

import 'package:prismarine_ecs/prismarine_ecs.dart';

import '../builder/caster_box_math.dart';
import 'build.g.dart';

/// The palette spheres of an S1 agent's meshes that its posed box reads, made
/// once per mesh list and rig. Sphere e (centre x, y, z and radius) goes
/// through bone `bones[e]`, none for −1, whose inverse bind is the 16 floats
/// at 16 × bone of [binds]. [palette] lists the bones' joints. [union] is the
/// union of the meshes' stored boxes, the box of an agent without a posed
/// one. The posed box of the last joints is kept.
final class CasterSkin {
  // alloc-cold: an agent whose meshes or rig changed
  CasterSkin(
    this.palette,
    this.spheres,
    this.bones,
    this.binds, {
    required this.union,
    required this.hasUnion,
  }) : serial = ++_serials;

  final List<String> palette;
  final Float32List spheres;
  final Int32List bones;
  final Float32List binds;
  final Float32List union;
  final bool hasUnion;

  /// A number of each skin's own, which the agent's [BoxPose] holds.
  final int serial;
  static int _serials = 0;

  /// The posed box of [table] at [tableAt] in its version [tableVersion],
  /// whether a sphere gave it.
  final box = Float32List(6);
  bool posed = false;
  Float32List? table;
  int tableAt = 0, tableVersion = -1;

  /// Makes the posed box of the joints of [table] at [at] in their version
  /// [version], −1 for joints without a version, with the palette's joint
  /// indices [idx]. Returns whether a sphere gave it. The box of the last
  /// joints holds while their table, place and version are the same.
  bool posedFor(Float32List? table, int at, int version, Int32List? idx) {
    if (tableVersion >= 0 &&
        identical(table, this.table) &&
        at == tableAt &&
        version == tableVersion) {
      return posed;
    }
    posed = CasterBoxMath.posedBox(box, spheres, bones, binds, table, at, idx);
    this.table = table;
    tableAt = at;
    tableVersion = version;
    return posed;
  }
}

/// [BoxPose.joints] of an agent whose box is its meshes' boxes and of one
/// whose world places no box.
const unposedBox = -2.0, unplacedBox = -3.0;

/// The S1 agents of a builder's views whose caster boxes the shadows read, as
/// entities of a build store with their [BoxPose] and [CasterBox], and the
/// lit objects of the views' agents with their [SetBounds], [Lit] and
/// [LitHeld]. A view begins with [beginFrame], writes the poses of its agents
/// ([pose]), runs [run] and then reads the boxes. An agent's joint table and
/// caster skin are held by its entity beside the store.
final class AgentBoxes {
  // alloc-cold: a store is made once per builder
  AgentBoxes({this.capacity = 1024}) {
    _open();
  }

  /// The entities that the store holds. A store that is nearly full is made
  /// again at twice the size at the next [beginFrame], with no entities.
  int capacity;

  late FrameWriter _w;
  late BuildTables t;
  late Schedule _schedule;
  int _frame = 0;
  bool _writing = false;

  /// Moves with each store made. An entity holds within the store it was
  /// spawned in.
  int stores = 0;

  /// Each entity's caster skin, joint table, its first float and the
  /// palette's joint indices, as its last [pose] gave them.
  var skins = List<CasterSkin?>.filled(0, null);
  var tables = List<Float32List?>.filled(0, null);
  var indices = List<Int32List?>.filled(0, null);
  var ats = Int32List(0);

  // alloc-cold: a store is made once per builder and when it runs out
  void _open() {
    _w = FrameWriter.create(buildSchema, capacity: capacity);
    t = BuildTables(_w);
    _schedule = Schedule(_w, [PoseBounds(t, this)]);
    _frame = 0;
    _writing = false;
    stores++;
    skins = List<CasterSkin?>.filled(capacity, null);
    tables = List<Float32List?>.filled(capacity, null);
    indices = List<Int32List?>.filled(capacity, null);
    ats = Int32List(capacity);
  }

  /// Ends the open frame and starts the next, with room for at least
  /// [spawns] new entities. A store with less than a quarter of its room
  /// free, or less than that room, is made again at twice its size first,
  /// which [stores] tells.
  void beginFrame([int spawns = 0]) {
    if (_writing) _w.publish();
    _writing = false;
    while (_w.live * 4 > capacity * 3 || capacity - _w.live < spawns) {
      _grow();
    }
    _w.begin(++_frame);
    _writing = true;
  }

  // alloc-cold: a store that ran out
  void _grow() {
    final old = _w;
    capacity *= 2;
    _open();
    unawaited(old.close());
  }

  /// Returns a new agent entity, or -1 when the store is full.
  int spawn() {
    if (_w.highWater == _w.layout.capacity && _w.live == _w.highWater) {
      return -1;
    }
    final id = _w.spawn();
    t
      ..boxPose.add(id)
      ..casterBox.add(id);
    return id;
  }

  /// Returns a new lit object entity, or -1 when the store is full.
  int spawnObject() {
    if (_w.highWater == _w.layout.capacity && _w.live == _w.highWater) {
      return -1;
    }
    final id = _w.spawn();
    t
      ..setBounds.add(id)
      ..lit.add(id)
      ..litHeld.add(id);
    return id;
  }

  /// Writes the pose of entity [id]: its world times its render scale
  /// [world], its caster [skin] and its joints, [joints] being their version
  /// or [unposedBox] or [unplacedBox].
  void pose(
    int id,
    Float32List world,
    CasterSkin skin,
    double joints,
    Float32List? table,
    int at,
    Int32List? idx,
  ) {
    t.boxPose
      ..writeWorld(id, world)
      ..setJoints(id, joints)
      ..setSkin(id, skin.serial);
    skins[id] = skin;
    tables[id] = table;
    indices[id] = idx;
    ats[id] = at;
  }

  /// Runs [PoseBounds] over the entities whose pose changed.
  void run() => _schedule.run();

  /// Returns true when entity [id]'s box has corners, which [readCorners]
  /// reads.
  bool hasCorners(int id) => t.casterBox.kinds(id) & 2 != 0;

  /// Reads entity [id]'s 24 corner floats into [out].
  void readCorners(int id, Float32List out) => t.casterBox.readCorners(id, out);

  /// Writes the box of [skin] for [joints] (as [pose] takes them) through
  /// [world] into [box] and its corners into [corners]. Returns the box's
  /// kinds: bit 0 for a posed box and bit 1 for corners.
  static int boxOf(
    CasterSkin skin,
    double joints,
    Float32List? table,
    int at,
    Int32List? idx,
    Float32List world,
    Float32List box,
    Float32List corners,
  ) {
    if (joints == unplacedBox) return 0;
    var kinds = 0;
    if (joints != unposedBox && skin.posedFor(table, at, joints.toInt(), idx)) {
      box.setAll(0, skin.box);
      kinds = 1;
    } else if (skin.hasUnion) {
      box.setAll(0, skin.union);
    } else {
      return 0;
    }
    CasterBoxMath.corners(corners, 0, box, world);
    return kinds | 2;
  }
}

/// Writes the [CasterBox] of each agent whose [BoxPose] changed since its run
/// before ([AgentBoxes.boxOf]). It runs on the store's isolate: the joint
/// tables and caster skins are Dart lists beside the store.
final class PoseBounds extends ChunkSystem {
  // alloc-cold: a system is made once per store
  PoseBounds(this.t, this.boxes)
    : super(
        'pose bounds',
        Query(
          t.boxPose.store,
          all: [t.boxPose, t.casterBox],
          changed: t.boxPose,
        ),
        writes: [t.casterBox],
      );

  final BuildTables t;
  final AgentBoxes boxes;
  final _world = Float32List(16);
  final _box = Float32List(6);
  final _corners = Float32List(24);

  @override
  void runChunk(int chunk, int from, int to, int since) {
    final p = t.boxPose..view(chunk);
    final out = t.casterBox..view(chunk);
    final w = _world, box = _box, corners = _corners;
    for (var row = from; row < to; row++) {
      if (p.versionAt(row) <= since) continue;
      final id = p.idAt(row);
      final skin = boxes.skins[id];
      if (skin == null) continue;
      for (var k = 0; k < 16; k++) {
        w[k] = p.worldAt(row, k);
      }
      final kinds = AgentBoxes.boxOf(
        skin,
        p.jointsAt(row),
        boxes.tables[id],
        boxes.ats[id],
        boxes.indices[id],
        w,
        box,
        corners,
      );
      out.setKindsAt(row, kinds);
      if (kinds & 2 == 0) continue;
      for (var k = 0; k < 6; k++) {
        out.setBoxAt(row, k, box[k]);
      }
      for (var k = 0; k < 24; k++) {
        out.setCornersAt(row, k, corners[k]);
      }
    }
  }
}
