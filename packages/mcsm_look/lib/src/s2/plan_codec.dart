import 'dart:collection';
import 'dart:typed_data';

import 'frame_plan.dart';

/// One frame's plan (and draws to make ready) as it crosses to another
/// isolate: integer, double, string and byte tapes ([S2PlanWriter] writes
/// them, [S2PlanReader] reads them in the same order). Plain typed data and
/// strings, so a SendPort copies it as a few blocks.
final class S2PlanMessage {
  const S2PlanMessage(
    this.ints,
    this.doubles,
    this.strings,
    this.bytes,
    this.dropped,
  );
  final Int64List ints;
  final Float64List doubles;

  /// The strings new to the reader's string table, in id order.
  final List<String> strings;
  final List<Uint8List> bytes;

  /// Ids freed after this message, in order (both sides reuse them alike).
  final Int32List dropped;
}

// What the integer tape holds before each value: no value, an object sent
// before (its id follows), or an object of one of the shared kinds.
const s2TagNull = 0, s2TagRef = 1;
const s2TagBytes = 2, s2TagSampler = 3, s2TagBlend = 4, s2TagStencil = 5;
const s2TagState = 6, s2TagMesh = 7, s2TagInline = 8, s2TagScreen = 9;
const s2TagFile = 10, s2TagTarget = 11, s2TagBufferTex = 12;
const s2TagConstant = 13, s2TagBufferTexRef = 14, s2TagBufferRef = 15;
const s2TagInlineBuffer = 16, s2TagImage = 17, s2TagTargetSpec = 18;
const s2TagRole = 19, s2TagAttachment = 20, s2TagRegisters = 21;
const s2TagRender = 22, s2TagDispatch = 23;

/// A draw by value, and a draw by value that both sides keep by id.
const s2TagDraw = 24, s2TagDrawKept = 25;

/// A dispatch by value that both sides keep by id.
const s2TagDispatchKept = 26;

/// How many messages an object may go unused before both sides drop it.
const s2PlanKeep = 30;

/// How many strings both sides' string tables hold before the writer
/// starts them again (a message says so first).
const s2PlanMaxStrings = 1 << 16;

/// The ids both sides give objects: a dropped id is reused, last dropped
/// first, so the reader's table follows the writer's without being told.
final class S2PlanIds {
  final _free = <int>[];
  int _next = 0;

  int take() => _free.isNotEmpty ? _free.removeLast() : _next++;
  void free(int id) => _free.add(id);
}

/// Writes S2 frame plans for an [S2PlanReader] on another isolate. The
/// objects the frame runner keys its GPU objects and lookups on (byte
/// blocks, samplers, file and constant textures, inline register maps) are
/// sent once and then named by id, so the reader's plan shares them as the
/// builder's does. A byte block named again is compared with the copy
/// sent; one changed in place is sent again under a new id. A frame role
/// (S2FrameRole) is sent by name once, its bytes with each plan. A draw
/// sent in two messages in a row (the builder keeps a still batch's draw
/// from frame to frame) is kept on both sides and named by id after, so
/// its resources cross once. Everything else goes by value: the builder
/// makes most of it anew each frame.
class S2PlanWriter {
  final _ids = HashMap<Object, int>.identity();
  final _objects = <Object?>[];
  final _lastUse = <int>[];
  final _sent = <Uint8List?>[];

  /// Per id, the message in which its block was last sent or found the
  /// same as sent: a plan is whole when it is written, so a block named
  /// again in the same message (BufferCamera, BufferScene: once a draw) is
  /// compared once.
  final _checked = <int>[];
  final _table = S2PlanIds();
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
  var _lastDraws = HashSet<Object>.identity();
  var _nowDraws = HashSet<Object>.identity();

  /// Each pass's rows as sent, by pass and row id, with the message they
  /// were last named in ([_rows]).
  final _sentRows = <String, Map<int, (S2DrawPlan, int)>>{};

  /// [r]'s rows as a change to what the reader has: the rows whose draw is
  /// not the one sent under their id, then the ids gone since; the first
  /// time a pass's rows are sent, the reader starts its table afresh.
  void _rows(S2RenderPassPlan r) {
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
      if (had == null || !identical(had.$1, plan)) changed.add(i);
      sent[id] = (plan, _message);
    }
    _int(changed.length);
    for (final i in changed) {
      _int(rows.ids[i]);
      _draw(rows.plans[i]);
    }
    final gone = [
      for (final MapEntry(:key, :value) in sent.entries)
        if (value.$2 != _message) key,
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
  S2PlanMessage write(S2FramePlan? plan, [List<S2DrawPlan> draws = const []]) {
    _message++;
    _ni = _nd = 0;
    _strings = [];
    _bytes = [];
    _dropped = [];
    final last = _lastDraws;
    _lastDraws = _nowDraws;
    _nowDraws = last..clear();
    if (_message % s2PlanKeep == 0) _sweep();
    final restart = _stringIds.length >= s2PlanMaxStrings;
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
    return S2PlanMessage(
      _ints.sublist(0, _ni),
      _doubles.sublist(0, _nd),
      _strings,
      _bytes,
      Int32List.fromList(_dropped),
    );
  }

  /// Objects in the table now (tests, profiles).
  int get tableSize => _ids.length;

  void _sweep() {
    final before = _message - s2PlanKeep;
    for (var id = 0; id < _objects.length; id++) {
      final o = _objects[id];
      if (o != null && _lastUse[id] <= before) _drop(id);
    }
  }

  void _drop(int id) {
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
    _int(s2TagRef);
    _int(id);
    _lastUse[id] = _message;
    return true;
  }

  /// Gives [o], just written (its tag, then its parts), its id: after its
  /// parts', as the reader makes it after reading them.
  void _keep(Object o, [Uint8List? copy]) {
    final id = _table.take();
    while (_objects.length <= id) {
      _objects.add(null);
      _lastUse.add(0);
      _sent.add(null);
      _checked.add(0);
    }
    _objects[id] = o;
    _lastUse[id] = _message;
    _sent[id] = copy;
    _checked[id] = _message;
    _ids[o] = id;
  }

  void _block(Uint8List? b) {
    if (b == null) {
      _int(s2TagNull);
      return;
    }
    if (S2FrameRole.of(b) case final role?) {
      if (_known(b)) return;
      _int(s2TagRole);
      _string(role.name);
      _keep(b);
      return;
    }
    final id = _ids[b];
    if (id != null) {
      if (_checked[id] == _message || _same(_sent[id]!, b)) {
        _int(s2TagRef);
        _int(id);
        _lastUse[id] = _message;
        _checked[id] = _message;
        return;
      }
      _drop(id);
    }
    _int(s2TagBytes);
    _int(_bytes.length);
    // The copy goes, not the builder's block: the reader gets the bytes as
    // they were now, even in one isolate.
    final copy = Uint8List.fromList(b);
    _bytes.add(copy);
    _keep(b, copy);
  }

  void _plan(S2FramePlan p) {
    _int(p.targets.length);
    for (final MapEntry(:key, :value) in p.targets.entries) {
      _string(key);
      _targetSpec(value);
    }
    _int(p.buffers.length);
    for (final MapEntry(:key, :value) in p.buffers.entries) {
      _string(key);
      // By value: the runner uploads [S2BufferSpec.initial] each frame, so
      // its bytes go through the block check.
      _block(value.initial);
      _int(value.size);
    }
    _int(p.frameBlocks.length);
    for (final MapEntry(:key, :value) in p.frameBlocks.entries) {
      _block(key);
      _block(value);
    }
    _int(p.passes.length);
    for (final pass in p.passes) {
      switch (pass) {
        case final S2RenderPassPlan r:
          _int(s2TagRender);
          _string(r.name);
          _int(r.colors.length);
          r.colors.forEach(_attachment);
          if (r.depth case final d?) {
            _attachment(d);
          } else {
            _int(s2TagNull);
          }
          _int(r.draws.length);
          r.draws.forEach(_draw);
          _rows(r);
        case final S2DispatchPlan c:
          _dispatch(c);
      }
    }
  }

  /// A dispatch as a draw goes: one sent in the last message and this one
  /// (the builder keeps a still caster's cull and a still mesh's skinning)
  /// is kept on both sides and named by id after.
  void _dispatch(S2DispatchPlan c) {
    if (_known(c)) return;
    final again = _lastDraws.contains(c);
    _nowDraws.add(c);
    _int(again ? s2TagDispatchKept : s2TagDispatch);
    _string(c.name);
    _string(c.shader);
    _int(c.groups.length);
    c.groups.forEach(_int);
    _resources(c.resources);
    _bufferRefOrNull(c.indirect);
    if (again) _keep(c);
  }

  void _targetSpec(S2TargetSpec s) {
    _int(s2TagTargetSpec);
    _int(s.width);
    _int(s.height);
    _string(s.format);
    _int(s.layers);
    _int(s.mips);
    _int(s.samples);
    _int((s.storage ? 1 : 0) | (s.volume ? 2 : 0));
  }

  void _attachment(S2Attachment a) {
    _int(s2TagAttachment);
    _string(a.target);
    _int(a.mip);
    _int(a.layer);
    _int(a.srgb ? 1 : 0);
    _doubleList(a.clear);
    _int(a.clearDepth == null ? 0 : 1);
    if (a.clearDepth case final d?) _double(d);
    _intOrNull(a.clearStencil);
  }

  void _draw(S2DrawPlan d) {
    if (_known(d)) return;
    final again = _lastDraws.contains(d);
    _nowDraws.add(d);
    _int(again ? s2TagDrawKept : s2TagDraw);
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

  void _resources(S2Resources r) {
    _int(r.blocks.length);
    for (final MapEntry(:key, :value) in r.blocks.entries) {
      _string(key);
      _block(value);
    }
    _int(r.textures.length);
    for (final MapEntry(:key, :value) in r.textures.entries) {
      _string(key);
      _texture(value);
    }
    _int(r.samplers.length);
    for (final MapEntry(:key, :value) in r.samplers.entries) {
      _int(key);
      _sampler(value);
    }
    _int(r.storage.length);
    for (final MapEntry(:key, :value) in r.storage.entries) {
      _string(key);
      _storage(value);
    }
  }

  void _texture(S2TextureRef t) {
    switch (t) {
      case S2FileTexture(:final stem, :final srgb):
        if (_known(t)) return;
        _int(s2TagFile);
        _string(stem);
        _int(srgb ? 1 : 0);
        _keep(t);
      case final S2TargetTexture x:
        _int(s2TagTarget);
        _string(x.target);
        _int(x.mip);
        _int(x.mips);
        _int(x.layer);
        _int(x.layers);
        _int(x.srgb ? 1 : 0);
      case S2BufferTexture(:final bytes, :final format):
        _int(s2TagBufferTex);
        _block(bytes);
        _string(format);
      case S2ConstantTexture(
        :final format,
        :final texel,
        :final type,
        :final width,
        :final height,
      ):
        if (_known(t)) return;
        _int(s2TagConstant);
        _block(texel);
        _string(format);
        _string(type);
        _int(width ?? 0);
        _int(height ?? 0);
        _keep(t);
      case S2BufferTextureRef(:final ref):
        _int(s2TagBufferTexRef);
        _bufferRef(ref);
    }
  }

  void _storage(S2StorageRef s) {
    switch (s) {
      case final S2BufferRef r:
        _bufferRef(r);
      case S2InlineBuffer(:final bytes, :final format):
        _int(s2TagInlineBuffer);
        _block(bytes);
        _stringOrNull(format);
      case S2ImageRef(:final target, :final mip, :final layer):
        _int(s2TagImage);
        _string(target);
        _int(mip);
        _int(layer);
    }
  }

  void _bufferRefOrNull(S2BufferRef? r) {
    if (r == null) {
      _int(s2TagNull);
    } else {
      _bufferRef(r);
    }
  }

  void _bufferRef(S2BufferRef r) {
    _int(s2TagBufferRef);
    _string(r.buffer);
    _int(r.offset);
    _intOrNull(r.size);
    _stringOrNull(r.format);
  }

  void _sampler(S2SamplerState s) {
    if (_known(s)) return;
    _int(s2TagSampler);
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

  void _state(S2DrawState s) {
    _int(s2TagState);
    _int(s.blends.length);
    s.blends.forEach(_blend);
    if (s.stencil case final st?) {
      _stencil(st);
    } else {
      _int(s2TagNull);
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

  void _blend(S2Blend b) {
    _int(s2TagBlend);
    _int(b.enabled ? 1 : 0);
    _stringList(b.color);
    _stringList(b.alpha);
    _int(b.writeMask);
  }

  void _stencil(S2Stencil s) {
    _int(s2TagStencil);
    _string(s.func);
    _string(s.passOp);
    _int(s.readMask);
    _int(s.writeMask);
  }

  void _geometry(S2Geometry g) {
    switch (g) {
      case final S2MeshGeometry m:
        _int(s2TagMesh);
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
      case final S2InlineGeometry i:
        _int(s2TagInline);
        _block(i.bytes);
        _block(i.indices);
        _registers(i.registers);
        _int(i.stride);
        _int(i.vertexCount);
        _int(i.instances);
      case S2ScreenGeometry(:final vertexCount, :final instances):
        _int(s2TagScreen);
        _int(vertexCount);
        _int(instances);
    }
  }

  void _registers(Map<int, (String, int)> r) {
    if (_known(r)) return;
    _int(s2TagRegisters);
    _int(r.length);
    for (final MapEntry(:key, value: (format, offset)) in r.entries) {
      _int(key);
      _string(format);
      _int(offset);
    }
    _keep(r);
  }
}

/// Whether [a] and [b] hold the same bytes (eight at a time where both
/// views allow it).
bool _same(Uint8List a, Uint8List b) {
  final n = a.length;
  if (n != b.length) return false;
  var i = 0;
  if (a.offsetInBytes % 8 == 0 && b.offsetInBytes % 8 == 0) {
    final words = n ~/ 8;
    final wa = Int64List.view(a.buffer, a.offsetInBytes, words);
    final wb = Int64List.view(b.buffer, b.offsetInBytes, words);
    for (var k = 0; k < words; k++) {
      if (wa[k] != wb[k]) return false;
    }
    i = words * 8;
  }
  for (; i < n; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
