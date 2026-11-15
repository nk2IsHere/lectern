import 'dart:collection';
import 'dart:isolate';
import 'dart:typed_data';

import 'frame_plan.dart';

/// One frame's plan (and draws to make ready) as it crosses to another
/// isolate: integer, double, string and byte tapes ([PlanWriter] writes
/// them, [PlanReader] reads them in the same order). Plain typed data and
/// strings, so a SendPort copies it as a few blocks; the integer tape, the
/// largest, crosses as transferable bytes outside the Dart heap (one copy,
/// where a list and its send copy were two on the heap a frame).
final class PlanMessage {
  PlanMessage(
    this._ints,
    this.intCount,
    this.doubles,
    this.strings,
    this.bytes,
    this.dropped, [
    this.index = 0,
  ]);
  final TransferableTypedData _ints;

  /// The writer's count of messages at this one (PlanWriter.release).
  final int index;
  final int intCount;

  /// The integer tape, taken over on first read (on the reading isolate;
  /// a message is read once).
  late final Int64List ints = _ints.materialize().asInt64List(0, intCount);
  final Float64List doubles;

  /// The strings new to the reader's string table, in id order.
  final List<String> strings;

  /// The byte blocks new to the reader. They stay on the Dart heap: kept
  /// draws bind a block for many frames, and as transferable (external)
  /// bytes every block promoted waited for an old-space collection, which
  /// grew external memory to 240 MB and a 128 ms finalize (perf).
  final List<Uint8List> bytes;

  /// Ids freed after this message, in order (both sides reuse them alike).
  final Int32List dropped;
}

// What the integer tape holds before each value: no value, an object sent
// before (its id follows), or an object of one of the shared kinds.
const tagNull = 0, tagRef = 1;
const tagBytes = 2, tagSampler = 3, tagBlend = 4, tagStencil = 5;
const tagState = 6, tagMesh = 7, tagInline = 8, tagScreen = 9;
const tagFile = 10, tagTarget = 11, tagBufferTex = 12;
const tagConstant = 13, tagBufferTexRef = 14, tagBufferRef = 15;
const tagInlineBuffer = 16, tagImage = 17, tagTargetSpec = 18;
const tagRole = 19, tagAttachment = 20, tagRegisters = 21;
const tagRender = 22, tagDispatch = 23;

/// A draw by value, and a draw by value that both sides keep by id.
const tagDraw = 24, tagDrawKept = 25;

/// A dispatch by value that both sides keep by id.
const tagDispatchKept = 26;

/// A render pass by value that both sides keep by id.
const tagRenderKept = 27;

/// A block in the writer's [PlanBlockStore]: its address and length.
const tagNative = 28;

/// A kept render pass with some of its draws replaced: its id, then each
/// changed draw's place and the draw.
const tagRenderEdit = 29;

/// Memory outside the Dart heap that a writer puts frame roles' bytes in,
/// read in place by the reader on another isolate of the process: a role's
/// bytes are new most frames (palettes, moved agents' objects, the camera),
/// and as message bytes each was copied by the send (perf: the build
/// isolate's largest allocation). A block stays until both tables dropped
/// it and the reader's side ran every plan that could name it ([release]).
abstract interface class PlanBlockStore {
  /// A copy of [b]'s bytes: its address.
  int put(Uint8List b);

  /// The block at [address] is no longer named from message [message] on.
  void drop(int address, int message);

  /// No plan before message [message] is read any more: blocks dropped by
  /// then are freed.
  void release(int message);
}

/// How many messages an object may go unused before both sides drop it.
const planKeep = 30;

/// The same for a byte block, swept every message: a block no draw names
/// any more (a moving agent's BufferObject of a frame before) is dropped
/// before a collection can promote its copies on both sides (perf: they
/// were most of what each young collection promoted).
const planKeepBlocks = 4;

/// How many strings both sides' string tables hold before the writer
/// starts them again (a message says so first).
const planMaxStrings = 1 << 16;

/// The ids both sides give objects: a dropped id is reused, last dropped
/// first, so the reader's table follows the writer's without being told.
final class PlanIds {
  final _free = <int>[];
  int _next = 0;

  int take() => _free.isNotEmpty ? _free.removeLast() : _next++;
  void free(int id) => _free.add(id);
}

/// Writes S2 frame plans for an [PlanReader] on another isolate. The
/// objects the frame runner keys its GPU objects and lookups on (byte
/// blocks, samplers, file and constant textures, inline register maps) are
/// sent once and then named by id, so the reader's plan shares them as the
/// builder's does. A byte block named again is compared with the copy
/// sent; one changed in place is sent again under a new id. A frame role
/// (FrameRole) is sent by name once, its bytes with each plan. A draw
/// sent in two messages in a row (the builder keeps a still batch's draw
/// from frame to frame) is kept on both sides and named by id after, so
/// its resources cross once. Everything else goes by value: the builder
/// makes most of it anew each frame.
class PlanWriter {
  /// Whether each message goes through a SendPort, whose send copies the
  /// blocks at once: the builder may then change them in place next frame
  /// without the writer copying them first (perf: a heap copy per block).
  final bool sentThroughPort;

  PlanWriter({this.sentThroughPort = false, this.store});

  /// Where frame roles' bytes go (null: in the message, copied).
  final PlanBlockStore? store;

  /// Per id, its block's address in [store] (0: none).
  final _native = <int>[];

  /// The reader's side ran every plan before message [message] it will run.
  void release(int message) => store?.release(message);

  final _ids = LinkedHashMap<Object, int>.identity();
  final _objects = <Object?>[];
  final _lastUse = <int>[];

  /// Per id of a byte block: a hash of the bytes sent and their length (a
  /// block changed in place is sent again); null for other objects.
  final _sent = <int?>[];
  final _sentLength = <int>[];

  /// Per id, the message in which its block was last sent or found the
  /// same as sent: a plan is whole when it is written, so a block named
  /// again in the same message (BufferCamera, BufferScene: once a draw) is
  /// compared once.
  final _checked = <int>[];
  final _table = PlanIds();
  int _message = 0;

  var _ints = Int64List(4096);
  int _ni = 0;
  var _doubles = Float64List(1024);
  int _nd = 0;
  var _strings = <String>[];

  /// Every string sent by its id: the reader keeps the same table, so a
  /// string crosses once and reads back as the same object each frame
  /// (the runner's pipeline and binding lookups compare by identity first).
  final _stringIds = <String, int>{};
  var _bytes = <Uint8List>[];
  var _dropped = <int>[];

  /// The draws and dispatches sent by value in the last message and in this
  /// one: one seen in both is kept.
  var _lastDraws = LinkedHashSet<Object>.identity();
  var _nowDraws = LinkedHashSet<Object>.identity();

  /// Each pass's rows as sent, by pass and row id, with the message they
  /// were last named in ([_rows]).
  final _sentRows = <String, Map<int, _SentRow>>{};

  /// [r]'s rows as a change to what the reader has: the rows whose draw is
  /// not the one sent under their id, then the ids gone since; the first
  /// time a pass's rows are sent, the reader starts its table afresh.
  void _rows(RenderPassPlan r) {
    final rows = r.rows;
    if (rows == null) {
      _int(0);
      return;
    }
    final fresh = !_sentRows.containsKey(r.name);
    final sent = _sentRows[r.name] ??= {};
    _int(fresh ? 2 : 1);
    final changed = <int>[];
    for (var i = 0; i < rows.ids.length; i++) {
      final id = rows.ids[i], plan = rows.plans[i];
      final had = sent[id];
      if (had == null) {
        changed.add(i);
        sent[id] = _SentRow(plan, _message);
        continue;
      }
      // In place (perf: a record per row a message).
      if (!identical(had.plan, plan)) changed.add(i);
      had
        ..plan = plan
        ..message = _message;
    }
    _int(changed.length);
    for (final i in changed) {
      _int(rows.ids[i]);
      _draw(rows.plans[i]);
    }
    final gone = [
      for (final key in sent.keys)
        if (sent[key]!.message != _message) key,
    ];
    _int(gone.length);
    for (final id in gone) {
      sent.remove(id);
      _int(id);
    }
    // A changed row's bounds go with it; the culling values every message.
    final bounds = rows.bounds;
    _int(bounds == null ? 0 : 1);
    if (bounds != null) {
      for (final i in changed) {
        for (var k = 0; k < 10; k++) {
          _double(bounds[i * 10 + k]);
        }
      }
    }
    final params = rows.params;
    _int(params?.length ?? -1);
    for (final v in params ?? Float32List(0)) {
      _double(v);
    }
  }

  /// [plan] (null: no camera showed) and [draws] as one message.
  PlanMessage write(FramePlan? plan, [List<DrawPlan> draws = const []]) {
    _message++;
    _ni = _nd = 0;
    _strings = [];
    _bytes = [];
    _dropped = [];
    final last = _lastDraws;
    _lastDraws = _nowDraws;
    _nowDraws = last..clear();
    if (_message % planKeep == 0) _sweep();
    _sweepBlocks();
    final restart = _stringIds.length >= planMaxStrings;
    if (restart) _stringIds.clear();
    _int(restart ? 1 : 0);
    if (plan == null) {
      _int(0);
    } else {
      _int(1);
      _plan(plan);
    }
    _int(draws.length);
    for (final d in draws) {
      _draw(d);
    }
    for (final id in _dropped) {
      _table.free(id);
    }
    return PlanMessage(
      TransferableTypedData.fromList([Int64List.sublistView(_ints, 0, _ni)]),
      _ni,
      _doubles.sublist(0, _nd),
      _strings,
      _bytes,
      Int32List.fromList(_dropped),
      _message,
    );
  }

  /// Objects in the table now (tests, profiles).
  int get tableSize => _ids.length;

  void _sweep() {
    final before = _message - planKeep;
    for (var id = 0; id < _objects.length; id++) {
      final o = _objects[id];
      if (o != null && _lastUse[id] <= before) _drop(id);
    }
  }

  /// Drops the byte blocks (the ids with a copy sent) unused in the last
  /// [planKeepBlocks] messages.
  void _sweepBlocks() {
    final before = _message - planKeepBlocks;
    final sent = _sent, lastUse = _lastUse;
    for (var id = 0; id < sent.length; id++) {
      if (sent[id] != null && lastUse[id] <= before) _drop(id);
    }
  }

  void _drop(int id) {
    if (_native[id] case final a when a != 0) {
      store!.drop(a, _message);
      _native[id] = 0;
    }
    _ids.remove(_objects[id]);
    _objects[id] = null;
    _sent[id] = null;
    _dropped.add(id);
  }

  void _int(int v) {
    if (_ni == _ints.length) {
      _ints = Int64List(_ni * 2)..setAll(0, _ints);
    }
    _ints[_ni++] = v;
  }

  void _double(double v) {
    if (_nd == _doubles.length) {
      _doubles = Float64List(_nd * 2)..setAll(0, _doubles);
    }
    _doubles[_nd++] = v;
  }

  void _string(String s) {
    var id = _stringIds[s];
    if (id == null) {
      _stringIds[s] = id = _stringIds.length;
      _strings.add(s);
    }
    _int(id);
  }

  void _stringOrNull(String? s) {
    if (s == null) {
      _int(-1);
    } else {
      _string(s);
    }
  }

  void _intOrNull(int? v) {
    _int(v == null ? 0 : 1);
    if (v != null) _int(v);
  }

  void _doubleList(List<double>? v) {
    if (v == null) {
      _int(-1);
      return;
    }
    _int(v.length);
    for (final d in v) {
      _double(d);
    }
  }

  void _stringList(List<String> v) {
    _int(v.length);
    for (final s in v) {
      _string(s);
    }
  }

  /// True (and the reference written) when [o] was sent and is kept.
  bool _known(Object o) {
    final id = _ids[o];
    if (id == null) return false;
    _int(tagRef);
    _int(id);
    _lastUse[id] = _message;
    return true;
  }

  /// Gives [o], just written (its tag, then its parts), its id: after its
  /// parts', as the reader makes it after reading them.
  int _keep(Object o, [int? hash, int length = 0]) {
    final id = _table.take();
    while (_objects.length <= id) {
      _objects.add(null);
      _lastUse.add(0);
      _sent.add(null);
      _sentLength.add(0);
      _checked.add(0);
      _native.add(0);
    }
    _objects[id] = o;
    _lastUse[id] = _message;
    _sent[id] = hash;
    _sentLength[id] = length;
    _native[id] = 0;
    _checked[id] = _message;
    _ids[o] = id;
    return id;
  }

  void _block(Uint8List? b) {
    if (b == null) {
      _int(tagNull);
      return;
    }
    if (FrameRole.of(b) case final role?) {
      if (_known(b)) return;
      _int(tagRole);
      _string(role.name);
      _keep(b);
      return;
    }
    final id = _ids[b];
    if (id != null) {
      if (_checked[id] == _message ||
          (_sentLength[id] == b.length && _sent[id] == _hash(b))) {
        _int(tagRef);
        _int(id);
        _lastUse[id] = _message;
        _checked[id] = _message;
        return;
      }
      _drop(id);
    }
    _int(tagBytes);
    _int(_bytes.length);
    // The reader gets the bytes as they are now: a port's send copies
    // them, else a copy goes here.
    _bytes.add(sentThroughPort ? b : Uint8List.fromList(b));
    _keep(b, _hash(b), b.length);
  }

  void _plan(FramePlan p) {
    // The targets of the last plan again (most frames): −1, and the reader
    // gives its last map again (perf: a map and a spec per target a frame).
    if (_sameTargets(p.targets)) {
      _int(-1);
    } else {
      _int(p.targets.length);
      for (final key in p.targets.keys) {
        final value = p.targets[key]!;
        _string(key);
        _targetSpec(value);
      }
    }
    _lastTargets = p.targets;
    _int(p.buffers.length);
    for (final key in p.buffers.keys) {
      final value = p.buffers[key]!;
      _string(key);
      // By value: the runner uploads [BufferSpec.initial] each frame, so
      // its bytes go through the block check.
      _block(value.initial);
      _int(value.size);
    }
    _int(p.frameBlocks.length);
    for (final key in p.frameBlocks.keys) {
      _block(key);
      _roleBytes(key, p.frameBlocks[key]!);
    }
    _int(p.passes.length);
    for (var i = 0; i < p.passes.length; i++) {
      switch (p.passes[i]) {
        case final RenderPassPlan r:
          if (_passKept(i, r)) continue;
          _string(r.name);
          _int(r.colors.length);
          r.colors.forEach(_attachment);
          if (r.depth case final d?) {
            _attachment(d);
          } else {
            _int(tagNull);
          }
          _int(r.draws.length);
          r.draws.forEach(_draw);
          _rows(r);
          if (_passIds[i] == -2) _passIds[i] = _keep(r);
        case final DispatchPlan c:
          _dispatch(c);
      }
    }
  }

  /// The last plan's targets.
  Map<String, TargetSpec>? _lastTargets;

  bool _sameTargets(Map<String, TargetSpec> now) {
    final last = _lastTargets;
    if (last == null || last.length != now.length) return false;
    if (identical(last, now)) return true;
    for (final key in now.keys) {
      final a = last[key], b = now[key]!;
      if (a == null ||
          a.width != b.width ||
          a.height != b.height ||
          a.format != b.format ||
          a.layers != b.layers ||
          a.mips != b.mips ||
          a.samples != b.samples ||
          a.storage != b.storage ||
          a.volume != b.volume) {
        return false;
      }
    }
    return true;
  }

  /// Each role's bytes as last sent, by id.
  final _roleSent = HashMap<Uint8List, int>.identity();

  /// Role [role]'s bytes [b] this frame: the bytes last sent for the role
  /// again when [b] holds the same (the builder makes a role's bytes anew
  /// each frame, the same while the camera or agent holds still), so the
  /// reader's role keeps its bytes object; else [b] as a block.
  void _roleBytes(Uint8List role, Uint8List b) {
    if (store case final st? when b.isNotEmpty) {
      _roleNative(st, role, b);
      return;
    }
    if (!_ids.containsKey(b)) {
      final id = _roleSent[role];
      if (id != null &&
          id < _objects.length &&
          _objects[id] != null &&
          _sentLength[id] == b.length &&
          _sent[id] == _hash(b)) {
        _int(tagRef);
        _int(id);
        _lastUse[id] = _message;
        _checked[id] = _message;
        return;
      }
    }
    _block(b);
    if (_ids[b] case final id?) _roleSent[role] = id;
  }

  /// [_roleBytes] into [st]: the same bytes as last sent for the role, or
  /// as this object's, by id; else a copy in [st] (the object's old one
  /// dropped when it changed in place).
  void _roleNative(PlanBlockStore st, Uint8List role, Uint8List b) {
    final h = _hash(b);
    final known = _ids[b];
    int? same;
    if (known != null) {
      if (_checked[known] == _message ||
          (_sentLength[known] == b.length && _sent[known] == h)) {
        same = known;
      } else {
        _drop(known);
      }
    } else if (_roleSent[role] case final id?
        when id < _objects.length &&
            _objects[id] != null &&
            _sentLength[id] == b.length &&
            _sent[id] == h) {
      same = id;
    }
    if (same != null) {
      _int(tagRef);
      _int(same);
      _lastUse[same] = _message;
      _checked[same] = _message;
      return;
    }
    final address = st.put(b);
    _int(tagNative);
    _int(address);
    _int(b.length);
    final id = _keep(b, h, b.length);
    _native[id] = address;
    _roleSent[role] = id;
  }

  /// Last message's render passes by position in the plan, and each one's
  /// id once kept (-1: not kept; -2: kept from this message on).
  final _passes = <RenderPassPlan?>[];
  final _passIds = <int>[];

  /// Writes [r]'s tag at [at] in the plan, or all of it when it is the pass
  /// sent there last time (the same name, attachments and draw objects,
  /// which the builder makes anew each frame): its id, the reader's pass
  /// being the same object as before. A pass seen the same twice in a row
  /// is kept on both sides from then on. Passes with rows go by value
  /// (their rows change apart from the pass).
  bool _passKept(int at, RenderPassPlan r) {
    while (_passes.length <= at) {
      _passes.add(null);
      _passIds.add(-1);
    }
    final last = _passes[at];
    _passes[at] = r;
    final same = last != null && r.rows == null && _samePass(last, r);
    if (!same) {
      // A kept pass with a few draws changed (a moved agent's): an edit,
      // the reader's pass the same object (perf: the main and G-buffer
      // passes went by value each frame for one or two draws).
      if (last != null && r.rows == null && _passEdit(at, last, r)) {
        return true;
      }
      _passIds[at] = -1;
      _int(tagRender);
      return false;
    }
    final id = _passIds[at];
    if (id >= 0 && identical(_objects[id], _keptPass[at])) {
      _int(tagRef);
      _int(id);
      _lastUse[id] = _message;
      // Its draws stay in both tables while it is named: a pass that
      // changes later still names them by id.
      for (final d in r.draws) {
        if (_ids[d] case final k?) _lastUse[k] = _message;
      }
      return true;
    }
    _passIds[at] = -2;
    while (_keptPass.length <= at) {
      _keptPass.add(null);
    }
    _keptPass[at] = r;
    _int(tagRenderKept);
    return false;
  }

  /// Writes the edit of the kept pass at [at] from [last] to [r] when only
  /// a few of its draws changed (the reader's pass holds [last]'s draws).
  bool _passEdit(int at, RenderPassPlan last, RenderPassPlan r) {
    final id = _passIds[at];
    if (id < 0 || !identical(_objects[id], _keptPass[at])) return false;
    if (!_sameShape(last, r)) return false;
    final a = last.draws, b = r.draws;
    var n = 0;
    for (var i = 0; i < b.length; i++) {
      if (!identical(a[i], b[i])) n++;
    }
    if (n == 0 || n * 4 > b.length) return false;
    _int(tagRenderEdit);
    _int(id);
    _int(n);
    for (var i = 0; i < b.length; i++) {
      if (identical(a[i], b[i])) continue;
      _int(i);
      _draw(b[i]);
    }
    _lastUse[id] = _message;
    for (final d in b) {
      if (_ids[d] case final k?) _lastUse[k] = _message;
    }
    return true;
  }

  /// The pass object each kept id was given for, by position.
  final _keptPass = <RenderPassPlan?>[];

  static bool _samePass(RenderPassPlan a, RenderPassPlan b) {
    if (!_sameShape(a, b)) return false;
    for (var i = 0; i < a.draws.length; i++) {
      if (!identical(a.draws[i], b.draws[i])) return false;
    }
    return true;
  }

  /// The same name, attachments and draw count.
  static bool _sameShape(RenderPassPlan a, RenderPassPlan b) {
    if (a.name != b.name ||
        a.colors.length != b.colors.length ||
        a.draws.length != b.draws.length ||
        !_sameAttachment(a.depth, b.depth)) {
      return false;
    }
    for (var i = 0; i < a.colors.length; i++) {
      if (!_sameAttachment(a.colors[i], b.colors[i])) return false;
    }
    return true;
  }

  static bool _sameAttachment(Attachment? a, Attachment? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return false;
    if (a.target != b.target ||
        a.mip != b.mip ||
        a.layer != b.layer ||
        a.srgb != b.srgb ||
        a.clearDepth != b.clearDepth ||
        a.clearStencil != b.clearStencil) {
      return false;
    }
    final x = a.clear, y = b.clear;
    if (x == null || y == null) return x == null && y == null;
    if (x.length != y.length) return false;
    for (var i = 0; i < x.length; i++) {
      if (x[i] != y[i]) return false;
    }
    return true;
  }

  /// A dispatch as a draw goes: one sent in the last message and this one
  /// (the builder keeps a still caster's cull and a still mesh's skinning)
  /// is kept on both sides and named by id after.
  void _dispatch(DispatchPlan c) {
    if (_known(c)) return;
    final again = _lastDraws.contains(c);
    _nowDraws.add(c);
    _int(again ? tagDispatchKept : tagDispatch);
    _string(c.name);
    _string(c.shader);
    _int(c.groups.length);
    c.groups.forEach(_int);
    _resources(c.resources);
    _bufferRefOrNull(c.indirect);
    if (again) _keep(c);
  }

  void _targetSpec(TargetSpec s) {
    _int(tagTargetSpec);
    _int(s.width);
    _int(s.height);
    _string(s.format);
    _int(s.layers);
    _int(s.mips);
    _int(s.samples);
    _int((s.storage ? 1 : 0) | (s.volume ? 2 : 0));
  }

  void _attachment(Attachment a) {
    _int(tagAttachment);
    _string(a.target);
    _int(a.mip);
    _int(a.layer);
    _int(a.srgb ? 1 : 0);
    _doubleList(a.clear);
    _int(a.clearDepth == null ? 0 : 1);
    if (a.clearDepth case final d?) _double(d);
    _intOrNull(a.clearStencil);
  }

  void _draw(DrawPlan d) {
    if (_known(d)) return;
    final again = _lastDraws.contains(d);
    _nowDraws.add(d);
    _int(again ? tagDrawKept : tagDraw);
    _string(d.vertex);
    _stringOrNull(d.pixel);
    _geometry(d.geometry);
    _state(d.state);
    _doubleList(d.viewport);
    _resources(d.vertexResources);
    _resources(d.pixelResources);
    _string(d.label);
    _int(d.stencilRef);
    if (again) _keep(d);
  }

  void _resources(StageResources r) {
    _int(r.blocks.length);
    for (final key in r.blocks.keys) {
      final value = r.blocks[key]!;
      _string(key);
      _block(value);
    }
    _int(r.textures.length);
    for (final key in r.textures.keys) {
      final value = r.textures[key]!;
      _string(key);
      _texture(value);
    }
    _int(r.samplers.length);
    for (final key in r.samplers.keys) {
      final value = r.samplers[key]!;
      _int(key);
      _sampler(value);
    }
    _int(r.storage.length);
    for (final key in r.storage.keys) {
      final value = r.storage[key]!;
      _string(key);
      _storage(value);
    }
  }

  void _texture(TextureRef t) {
    switch (t) {
      case FileTexture(:final stem, :final srgb):
        if (_known(t)) return;
        _int(tagFile);
        _string(stem);
        _int(srgb ? 1 : 0);
        _keep(t);
      case final TargetTexture x:
        _int(tagTarget);
        _string(x.target);
        _int(x.mip);
        _int(x.mips);
        _int(x.layer);
        _int(x.layers);
        _int(x.srgb ? 1 : 0);
      case BufferTexture(:final bytes, :final format):
        _int(tagBufferTex);
        _block(bytes);
        _string(format);
      case ConstantTexture(
        :final format,
        :final texel,
        :final type,
        :final width,
        :final height,
      ):
        if (_known(t)) return;
        _int(tagConstant);
        _block(texel);
        _string(format);
        _string(type);
        _int(width ?? 0);
        _int(height ?? 0);
        _keep(t);
      case BufferTextureRef(:final ref):
        _int(tagBufferTexRef);
        _bufferRef(ref);
    }
  }

  void _storage(StorageRef s) {
    switch (s) {
      case final BufferRef r:
        _bufferRef(r);
      case InlineBuffer(:final bytes, :final format):
        _int(tagInlineBuffer);
        _block(bytes);
        _stringOrNull(format);
      case ImageRef(:final target, :final mip, :final layer):
        _int(tagImage);
        _string(target);
        _int(mip);
        _int(layer);
    }
  }

  void _bufferRefOrNull(BufferRef? r) {
    if (r == null) {
      _int(tagNull);
    } else {
      _bufferRef(r);
    }
  }

  void _bufferRef(BufferRef r) {
    _int(tagBufferRef);
    _string(r.buffer);
    _int(r.offset);
    _intOrNull(r.size);
    _stringOrNull(r.format);
  }

  void _sampler(SamplerState s) {
    if (_known(s)) return;
    _int(tagSampler);
    _int((s.minLinear ? 1 : 0) | (s.magLinear ? 2 : 0) | (s.mipLinear ? 4 : 0));
    _stringList(s.address);
    _int(s.anisotropy);
    _stringOrNull(s.compare);
    _double(s.minLod);
    _double(s.maxLod);
    _double(s.lodBias);
    _string(s.border);
    _keep(s);
  }

  void _state(DrawState s) {
    _int(tagState);
    _int(s.blends.length);
    s.blends.forEach(_blend);
    if (s.stencil case final st?) {
      _stencil(st);
    } else {
      _int(tagNull);
    }
    _string(s.cull);
    _int(
      (s.frontCounterClockwise ? 1 : 0) |
          (s.depthTest ? 2 : 0) |
          (s.depthWrite ? 4 : 0),
    );
    _string(s.depthFunc);
    _double(s.depthBias);
    _double(s.slopeScaledDepthBias);
    _double(s.depthBiasClamp);
    _string(s.topology);
  }

  void _blend(Blend b) {
    _int(tagBlend);
    _int(b.enabled ? 1 : 0);
    _stringList(b.color);
    _stringList(b.alpha);
    _int(b.writeMask);
  }

  void _stencil(Stencil s) {
    _int(tagStencil);
    _string(s.func);
    _string(s.passOp);
    _int(s.readMask);
    _int(s.writeMask);
  }

  void _geometry(DrawGeometry g) {
    switch (g) {
      case final DrawMeshGeometry m:
        _int(tagMesh);
        _string(m.mesh);
        _int(m.ibuffer);
        _int(m.firstIndex);
        _int(m.indexCount);
        _int(m.instances);
        _bufferRefOrNull(m.indirect);
        _int(m.streams.length);
        for (final MapEntry(:key, value: (ref, stride, format))
            in m.streams.entries) {
          _int(key);
          _bufferRef(ref);
          _int(stride);
          _string(format);
        }
      case final InlineGeometry i:
        _int(tagInline);
        _block(i.bytes);
        _block(i.indices);
        _registers(i.registers);
        _int(i.stride);
        _int(i.vertexCount);
        _int(i.instances);
      case ScreenGeometry(:final vertexCount, :final instances):
        _int(tagScreen);
        _int(vertexCount);
        _int(instances);
    }
  }

  void _registers(Map<int, (String, int)> r) {
    if (_known(r)) return;
    _int(tagRegisters);
    _int(r.length);
    for (final MapEntry(:key, value: (format, offset)) in r.entries) {
      _int(key);
      _string(format);
      _int(offset);
    }
    _keep(r);
  }
}

/// [b]'s bytes hashed (FNV-1a over 64-bit words, then the tail bytes): a
/// block's change in place is told by its hash and length, where a copy of
/// every block sent was kept on the heap. Each step is a bijection of the
/// hash, so one changed word always changes it; several changes cancel
/// only by a 64-bit collision.
int _hash(Uint8List b) {
  var h = 0xcbf29ce484222325;
  final n = b.length;
  var i = 0;
  if (b.offsetInBytes % 8 == 0) {
    final words = n ~/ 8;
    final w = Int64List.view(b.buffer, b.offsetInBytes, words);
    for (var k = 0; k < words; k++) {
      h = (h ^ w[k]) * 0x100000001b3;
    }
    i = words * 8;
  }
  for (; i < n; i++) {
    h = (h ^ b[i]) * 0x100000001b3;
  }
  return h;
}

/// A pass's row as last sent: its draw and the message that named it.
final class _SentRow {
  _SentRow(this.plan, this.message);
  DrawPlan plan;
  int message;
}
